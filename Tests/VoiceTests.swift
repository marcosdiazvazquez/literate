import AVFoundation

@MainActor
func testVoices() async throws {
    let suite = "LiterateTests." + UUID().uuidString
    let settings = UserDefaults(suiteName: suite)!
    defer { settings.removePersistentDomain(forName: suite) }
    settings.set("old-unavailable-id", forKey: "voiceID")

    let samantha = ReadingVoice(id: "sam", name: "Samantha", language: "en-US", quality: .default)
    let moira = ReadingVoice(id: "moira", name: "Moira", language: "en-IE", quality: .default)
    let ava = ReadingVoice(id: "ava", name: "Ava", language: "en-US", quality: .premium)
    let zoe = ReadingVoice(id: "zoe", name: "Zoe", language: "en-US", quality: .premium)
    let serena = ReadingVoice(id: "serena", name: "Serena", language: "en-GB", quality: .enhanced)
    var voices = [samantha, moira]
    var samples: [(String, ReadingVoice?)] = []
    var hold = false
    func makePlayback() -> Playback {
        Playback(preferences: settings, ping: { preconditionFailure("Unexpected ping") },
                 meaning: { _ in "a soft, steady light" }, voices: { voices },
                 speak: { text, voice in
                     samples.append((text, voice))
                     if hold { try await Task.sleep(for: .seconds(30)) }
                 })
    }
    func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition() {
            precondition(ContinuousClock.now < deadline, "Voice playback timed out")
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    let playback = makePlayback()
    precondition(playback.voiceID.isEmpty && playback.selectedVoice == moira)
    precondition(settings.string(forKey: "voiceID") == nil)
    playback.preview(compare: true)
    try await waitUntil { !playback.active }
    precondition(samples.map { $0.1 } == [moira, samantha])
    precondition(samples[0].0.hasPrefix("Moira.") && playback.comparing == nil)

    voices.append(serena)
    playback.refreshVoices()
    precondition(playback.selectedVoice == serena)
    voices += [zoe, ava]
    playback.play(Lookup("glow")!)
    try await waitUntil { !playback.active }
    precondition(samples.last?.1 == ava && samples.last?.0 == "glow. a soft, steady light.")
    precondition(playback.localVoices == [ava, zoe, serena, moira, samantha])

    // Comparison must pause recognition and stop immediately when a voice is chosen.
    hold = true
    playback.preview(compare: true)
    try await waitUntil { playback.comparing == ava }
    precondition(playback.gate.blocked)
    playback.voiceID = ava.id
    precondition(playback.comparing == nil && !playback.active)
    hold = false
    playback.voiceID = zoe.id
    let reopened = makePlayback()
    reopened.preview()
    try await waitUntil { !reopened.active }
    precondition(samples.last?.1 == zoe && samples.count == 5)
    voices.removeAll { $0 == zoe }
    reopened.refreshVoices()
    precondition(reopened.voiceID.isEmpty && reopened.selectedVoice == ava)
    voices = []
    reopened.refreshVoices()
    precondition(reopened.selectedVoice == nil)

    let installed = ReadingVoice.installed().sorted(by: ReadingVoice.preferred)
    print("Installed reading voices:", installed.map(\.title).joined(separator: ", "))
    print("Passed voice ranking, comparison, cancellation, persistence, download and removal checks.")
}
