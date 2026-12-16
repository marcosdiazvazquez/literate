import AppKit
import AVFoundation
import Combine
import Synchronization

// Checked on the audio callback before audio can reach the recognizer.
// Keep the microphone session alive, and discard the room echo at the end.
final class PlaybackGate: Sendable {
    private let resumeAt = Mutex<ContinuousClock.Instant?>(.now)

    var blocked: Bool {
        resumeAt.withLock { deadline in
            guard let deadline else { return true }
            return .now < deadline
        }
    }

    func begin() { resumeAt.withLock { $0 = nil } }
    func suppressBriefly() { resumeAt.withLock { $0 = .now + .milliseconds(450) } }
}

@MainActor
final class Playback: ObservableObject {
    let gate = PlaybackGate()
    @Published private(set) var active = false
    @Published private(set) var notice: String?
    @Published var voiceID: String {
        didSet {
            stop()
            notice = nil
            preferences?.set(voiceID, forKey: "voiceID")
        }
    }
    @Published private(set) var localVoices: [ReadingVoice]
    @Published private(set) var comparing: ReadingVoice?
    var selectedVoice: ReadingVoice? {
        localVoices.first { $0.id == voiceID } ?? localVoices.first
    }

    @Published var pingEnabled: Bool {
        didSet { preferences?.set(pingEnabled, forKey: "pingOnLookup") }
    }
    @Published var enabled: Bool {
        didSet {
            preferences?.set(enabled, forKey: "readAloud")
            if !enabled { stop() }
        }
    }

    private let preferences: UserDefaults?
    private let ping: @MainActor () -> Void
    private let meaning: @Sendable (Lookup) async -> String?
    private let voices: () -> [ReadingVoice]
    private let speak: @MainActor (String, ReadingVoice?) async throws -> Void
    private var current: Task<Void, Never>?
    private var last: (lookup: Lookup, text: String)?

    init(preferences: UserDefaults? = .standard,
         ping: @escaping @MainActor () -> Void = Playback.playPing,
         meaning: @escaping @Sendable (Lookup) async -> String? = SpokenDefinition.find,
         voices: @escaping () -> [ReadingVoice] = ReadingVoice.installed,
         speak: @escaping @MainActor (String, ReadingVoice?) async throws -> Void = SystemVoice.say) {
        self.preferences = preferences
        self.ping = ping
        self.pingEnabled = preferences?.object(forKey: "pingOnLookup") as? Bool ?? true
        self.enabled = preferences?.object(forKey: "readAloud") as? Bool ?? true
        self.voices = voices
        let installed = voices().sorted(by: ReadingVoice.preferred)
        self.localVoices = installed
        let saved = preferences?.string(forKey: "voiceID") ?? ""
        self.voiceID = installed.contains { $0.id == saved } ? saved : ""
        self.meaning = meaning
        self.speak = speak
        if saved != voiceID { preferences?.removeObject(forKey: "voiceID") }
    }

    func refreshVoices() {
        let installed = voices().sorted(by: ReadingVoice.preferred)
        guard installed != localVoices else { return }
        localVoices = installed
        if !voiceID.isEmpty && !installed.contains(where: { $0.id == voiceID }) {
            voiceID = ""
        }
    }

    private static let sound = NSSound(named: "Ping")

    private static func playPing() {
        guard let sound else { return NSSound.beep() }
        sound.stop()
        sound.volume = 0.65
        sound.play()
    }

    func play(_ lookup: Lookup, acknowledge: Bool = false) {
        stop()
        notice = nil
        if last?.lookup != lookup { last = nil }
        let shouldPing = acknowledge && pingEnabled
        if shouldPing {
            gate.suppressBriefly()
            ping()
        }
        // The audible part of the macOS Ping fades after about 300 ms.
        // Fetch the definition immediately, delaying only the spoken word.
        let speakAfter = ContinuousClock.now + .milliseconds(300)
        guard enabled else { return }
        refreshVoices()
        active = true
        current = Task {
            let text: String
            if let last {
                text = last.text
            } else {
                let definition = await meaning(lookup)
                guard !Task.isCancelled else { return }
                if let definition {
                    text = "\(lookup.word). \(definition)."
                    last = (lookup, text)
                } else {
                    text = "\(lookup.word). I couldn't find a short definition."
                    notice = "No short definition found. Check the full entry in Firefox."
                }
            }
            if shouldPing {
                try? await Task.sleep(until: speakAfter, clock: .continuous)
            }
            await narrate(text)
        }
    }

    func preview(compare: Bool = false) {
        stop()
        refreshVoices()
        notice = nil
        active = true
        current = Task {
            await narrate("Luminous. Giving off a soft, steady light.", compare: compare)
        }
    }

    private func narrate(_ text: String, compare: Bool = false) async {
        guard !Task.isCancelled else { return }
        gate.begin()
        defer {
            if !Task.isCancelled {
                gate.suppressBriefly()
                active = false
                comparing = nil
                current = nil
            }
        }
        do {
            if compare {
                for voice in localVoices {
                    try Task.checkCancellation()
                    comparing = voice
                    try await speak("\(voice.name). \(text)", voice)
                }
            } else {
                try await speak(text, selectedVoice)
            }
        } catch {
            guard !Task.isCancelled else { return }
            notice = "Speech playback failed. Try another voice in Read & Speak."
        }
    }

    func stop() {
        current?.cancel()
        comparing = nil
        current = nil
        if gate.blocked { gate.suppressBriefly() }
        active = false
    }
}

private final class SystemVoice: NSObject, AVSpeechSynthesizerDelegate {
    private enum Failure: Error { case interrupted }
    private let completion = AsyncStream.makeStream(of: Bool.self)

    @MainActor
    static func say(_ text: String, using selected: ReadingVoice?) async throws {
        let voice = SystemVoice()
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = voice
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = selected.flatMap { AVSpeechSynthesisVoice(identifier: $0.id) }
            ?? AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        let timeout = Task {
            try await Task.sleep(for: .seconds(40))
            voice.completion.continuation.yield(false)
        }
        defer {
            timeout.cancel()
            synthesizer.stopSpeaking(at: .immediate)
            voice.completion.continuation.finish()
        }
        synthesizer.speak(utterance)
        for await success in voice.completion.stream {
            guard success else { throw Failure.interrupted }
            return
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        completion.continuation.yield(true)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        completion.continuation.yield(false)
    }
}
