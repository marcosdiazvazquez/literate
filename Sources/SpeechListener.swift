import AVFoundation
import Speech

enum SpeechListener {
    typealias Reporter = @MainActor @Sendable (Event) -> Void

    enum Event {
        case downloading
        case listening
        case utterance(String)
    }

    enum Failure: LocalizedError {
        case permission, unavailable, noInput, interrupted

        var errorDescription: String? {
            switch self {
            case .permission:
                "Allow Literate to use the microphone in System Settings, then try again."
            case .unavailable:
                "On-device English speech recognition is unavailable. Check your connection and try again."
            case .noInput:
                "Choose a microphone in System Settings → Sound → Input, then try again."
            case .interrupted:
                "The microphone stream stopped. Check the input in System Settings → Sound."
            }
        }
    }

    // Capture setup and the blocking start/stop calls run off the main actor.
    static func listen(gate: PlaybackGate, report: Reporter) async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw Failure.permission }
        try Task.checkCancellation()

        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US"))
        else { throw Failure.unavailable }

        let transcriber = SpeechTranscriber(locale: locale, preset: .transcription)
        let modules: [any SpeechModule] = [transcriber]
        if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
            try Task.checkCancellation()
            await report(.downloading)
            try await request.downloadAndInstall()
        }
        try Task.checkCancellation()

        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: modules)
        else { throw Failure.unavailable }
        let analyzer = SpeechAnalyzer(modules: modules)
        try await analyzer.prepareToAnalyze(in: format)
        try Task.checkCancellation()

        let engine = AVAudioEngine()
        let mic = engine.inputNode
        let source = mic.outputFormat(forBus: 0)
        guard source.sampleRate > 0, source.channelCount > 0 else { throw Failure.noInput }

        // Keep conversion off the audio callback and limit buffered audio if
        // the analyzer stalls. Let the input device use its native format.
        let (buffers, sink) = AsyncStream.makeStream(
            of: AVReadOnlyAudioPCMBuffer.self, bufferingPolicy: .bufferingNewest(16)
        )
        try mic.installAudioTap(onBus: 0, bufferSize: AVAudioFrameCount(source.sampleRate / 10),
                                format: nil) { buffer, _ in
            if !gate.blocked { sink.yield(buffer) }
        }
        let changed = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { _ in
            sink.finish()
        }
        defer {
            NotificationCenter.default.removeObserver(changed)
            engine.stop()
            mic.removeTap(onBus: 0)
            sink.finish()
        }

        engine.prepare()
        try Task.checkCancellation()
        try engine.start()
        guard engine.isRunning else { throw Failure.noInput }
        try await analyzer.start(inputSequence: MicrophoneInput(buffers: buffers, format: format))
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            await report(.listening)
            for try await result in transcriber.results where result.isFinal {
                try Task.checkCancellation()
                await report(.utterance(String(result.text.characters)))
            }
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
        throw Failure.interrupted
    }
}

// The analyzer pulls audio in order. Give each recording its own converter
// and a continuous timeline starting at zero, independent of device timestamps.
struct MicrophoneInput: AsyncSequence, Sendable {
    let buffers: AsyncStream<AVReadOnlyAudioPCMBuffer>
    let format: AVAudioFormat

    func makeAsyncIterator() -> Iterator {
        Iterator(source: buffers.makeAsyncIterator(), converter: AnalyzerInputConverter(analyzerFormat: format))
    }

    struct Iterator: AsyncIteratorProtocol {
        var source: AsyncStream<AVReadOnlyAudioPCMBuffer>.Iterator
        let converter: AnalyzerInputConverter
        var pending = ArraySlice<AnalyzerInput>()

        mutating func next() async throws -> AnalyzerInput? {
            while pending.isEmpty {
                guard let buffer = await source.next() else {
                    try Task.checkCancellation()
                    throw SpeechListener.Failure.interrupted
                }
                pending = try converter.convert(AVAudioPCMBuffer(copying: buffer), at: nil)[...]
            }
            return pending.popFirst()
        }
    }
}
