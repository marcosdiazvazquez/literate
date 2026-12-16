import AppKit
import Combine

@MainActor
final class Reader: NSObject, NSApplicationDelegate, ObservableObject {
    enum State: Equatable {
        case preparing, downloading, listening, reconnecting, paused
        case failed(String, needsPermission: Bool)

        var title: String {
            switch self {
            case .preparing: "Starting microphone…"
            case .downloading: "Downloading English speech model…"
            case .listening: "Listening"
            case .reconnecting: "Reconnecting…"
            case .paused: "Microphone off"
            case .failed: "Listening stopped"
            }
        }

        var symbol: String {
            switch self {
            case .listening: "book.fill"
            case .paused: "book.closed"
            case .failed: "exclamationmark.triangle"
            default: "book"
            }
        }

        var action: String {
            switch self {
            case .paused: "Resume"
            case .failed: "Retry"
            default: "Pause"
            }
        }
    }

    @Published private(set) var state = State.preparing
    @Published private(set) var retryMessage: String?
    @Published private(set) var lastWord: String?
    @Published private(set) var browserError: String?
    @Published var spelling = ""
    @Published var requireDefine = UserDefaults.standard.bool(forKey: "requireDefine") {
        didSet { UserDefaults.standard.set(requireDefine, forKey: "requireDefine") }
    }

    let playback: Playback
    private let listen: @Sendable (SpeechListener.Reporter) async throws -> Void
    private let showDefinition: (Lookup) async throws -> Void
    private let retryDelay: Duration
    private var listener: Task<Void, Never>?
    private var lookups = VoiceLookups()

    override convenience init() {
        let playback = Playback()
        let gate = playback.gate
        self.init(playback: playback, listen: { try await SpeechListener.listen(gate: gate, report: $0) },
                  showDefinition: { try await $0.openInFirefox() })
    }

    init(playback: Playback,
         listen: @escaping @Sendable (SpeechListener.Reporter) async throws -> Void,
         retryDelay: Duration = .seconds(2),
         showDefinition: @escaping (Lookup) async throws -> Void) {
        self.playback = playback
        self.listen = listen
        self.retryDelay = retryDelay
        self.showDefinition = showDefinition
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        playback.stop()
        listener?.cancel()
    }

    func toggleListening() {
        if let listener {
            playback.stop()
            listener.cancel()
            self.listener = nil
            state = .paused
        } else {
            start()
        }
    }

    private func start() {
        state = .preparing
        retryMessage = nil
        listener = Task {
            var retries = 0
            while !Task.isCancelled {
                var started: ContinuousClock.Instant?
                do {
                    try await listen { [self] event in
                        guard !Task.isCancelled else { return }
                        switch event {
                        case .downloading: state = .downloading
                        case .listening:
                            started = .now
                            state = .listening
                            retryMessage = nil
                        case .utterance(let text):
                            guard !playback.gate.blocked else { return }
                            if let lookup = lookups.accept(text, requireDefine: requireDefine) {
                                open(lookup)
                            }
                        }
                    }
                    throw SpeechListener.Failure.interrupted
                } catch {
                    guard !Task.isCancelled else { return }
                    let denied = error as? SpeechListener.Failure == .permission
                    let message = Self.describe(error)
                    // A stream that starts and immediately fails must not
                    // renew its own retry allowance.
                    if let started, started.duration(to: .now) >= .seconds(30) { retries = 0 }
                    if (started != nil || retries > 0) && retries < 3 && !denied {
                        retries += 1
                        retryMessage = "\(message)\nRetry \(retries) of 3."
                        state = .reconnecting
                        try? await Task.sleep(for: retryDelay)
                        continue
                    }
                    state = .failed(message, needsPermission: denied)
                    listener = nil
                    return
                }
            }
        }
    }

    private static func describe(_ error: Error) -> String {
        if let failure = error as? SpeechListener.Failure { return failure.localizedDescription }
        let detail = error as NSError
        return "\(detail.localizedDescription) (\(detail.domain) \(detail.code))"
    }

    func open(_ lookup: Lookup) {
        lastWord = lookup.word
        browserError = nil
        playback.play(lookup, acknowledge: true)
        Task {
            do {
                try await showDefinition(lookup)
            } catch {
                if lastWord == lookup.word { browserError = error.localizedDescription }
            }
        }
    }
}
