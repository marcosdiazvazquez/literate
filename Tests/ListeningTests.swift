import AVFoundation
import Speech

// Drive the actual audio conversion path at common microphone sample rates.
private func testAudioConversion() async throws {
    let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000,
                               channels: 1, interleaved: false)!
    for rate: Double in [16000, 44100, 48000] {
        let source = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
        let frames = AVAudioFrameCount(rate / 10)
        let block = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: frames)!
        block.frameLength = frames
        for index in 0..<Int(frames) {
            block.floatChannelData![0][index] = Float(sin(2 * .pi * 440 * Double(index) / rate) / 4)
        }
        let (buffers, sink) = AsyncStream.makeStream(of: AVReadOnlyAudioPCMBuffer.self)
        let tone = AVReadOnlyAudioPCMBuffer(copying: block)
        for _ in 0..<100 { sink.yield(tone) }
        sink.finish()

        var seconds = 0.0
        do {
            for try await input in MicrophoneInput(buffers: buffers, format: format) {
                precondition(input.bufferFormat == format)
                precondition(input.bufferDuration.seconds > 0)
                if let start = input.bufferStartTime {
                    precondition(abs(start.seconds - seconds) < 1 / format.sampleRate)
                }
                seconds += input.bufferDuration.seconds
            }
            preconditionFailure("Disconnected audio input must signal an interruption.")
        } catch SpeechListener.Failure.interrupted {
            precondition(abs(seconds - 10) < 0.05)
        }
    }
    print("Passed microphone conversion, timing and disconnect checks at 16, 44.1 and 48 kHz.")
}

// Exercise the real controller without capturing audio or opening browser tabs.
@MainActor
private final class ScriptedSession {
    var attempts = 0
    var words: [String] = []
    var cancelled = false

    func listen(_ report: SpeechListener.Reporter) async throws {
        attempts += 1
        switch attempts {
        case 1:
            report(.listening)
            report(.utterance("Ignore this sentence."))
            report(.utterance("Define ephemeral."))
            report(.utterance("Define ephemeral!"))
            throw SpeechListener.Failure.interrupted
        case 2:
            report(.listening)
            report(.utterance("Define zephyr."))
            do {
                try await Task.sleep(for: .seconds(10))
            } catch {
                cancelled = true
                report(.utterance("Define late."))
                throw error
            }
        case 3:
            throw SpeechListener.Failure.permission
        default:
            report(.listening)
            try await Task.sleep(for: .seconds(10))
        }
    }
}

@MainActor
func testListening() async throws {
    try await testAudioConversion()
    func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            precondition(ContinuousClock.now < deadline, "Timed out waiting for a state change")
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    let session = ScriptedSession()
    var pings = 0
    let muted = Playback(preferences: nil, ping: { pings += 1 })
    muted.enabled = false
    let reader = Reader(
        playback: muted,
        listen: { try await session.listen($0) },
        showDefinition: { session.words.append($0.word) }
    )
    reader.applicationDidFinishLaunching(Notification(name: Notification.Name("launch")))
    try await waitUntil { reader.state == .reconnecting }
    try await waitUntil { reader.state == .listening && session.words.count == 2 }
    reader.toggleListening()
    try await waitUntil { session.cancelled }
    precondition(reader.state == .paused)
    reader.toggleListening()
    try await waitUntil {
        if case .failed(_, needsPermission: true) = reader.state { return true }
        return false
    }
    reader.toggleListening()
    try await waitUntil { reader.state == .listening }
    precondition(session.words == ["ephemeral", "zephyr"])
    precondition(pings == 2, "Ignored speech, duplicates and retries must not ping.")
    reader.toggleListening()
    print("Passed launch, interrupted input, pause, resume, permission failure and retry checks.")

    // Reproduce the reported loop: every attempt reaches Listening, then fails.
    let failures = ScriptedSession()
    let broken = Reader(playback: muted, listen: { report in
        await MainActor.run { failures.attempts += 1 }
        await report(.listening)
        throw NSError(domain: "TestAudio", code: 42)
    }, retryDelay: .milliseconds(15), showDefinition: { _ in preconditionFailure() })
    broken.applicationDidFinishLaunching(Notification(name: Notification.Name("launch")))
    try await waitUntil {
        if case .failed(let message, _) = broken.state { return message.contains("TestAudio 42") }
        return false
    }
    precondition(failures.attempts == 4 && broken.state.action == "Retry")
    print("Repeated immediate disconnects stopped after three retries and preserved the error.")
}
