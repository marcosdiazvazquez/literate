import Foundation

@MainActor
private final class PlaybackTrial {
    var spoken: [String] = []
    var tabs: [String] = []
    var sentEcho = false

    func microphone(_ report: SpeechListener.Reporter) async throws {
        report(.listening)
        report(.utterance("Define ephemeral."))
        while spoken.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        report(.utterance("Define echo."))
        sentEcho = true
        try await Task.sleep(for: .seconds(10))
    }
}

@MainActor
func testPlayback() async throws {
    func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition() {
            precondition(ContinuousClock.now < deadline, "Timed out waiting for playback")
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    let entry = "ephemeral | əˈfem(ə)rəl | adjective lasting only a short while: an ephemeral glow."
    precondition(SpokenDefinition.firstMeaning(entry) == "lasting only a short while")
    precondition(SpokenDefinition.firstMeaning("bank\nnoun\n1 the edge of a river. 2 a slope") ==
                 "the edge of a river")
    precondition(SpokenDefinition.firstMeaning("glide verb [no object] move smoothly • fly slowly") ==
                 "move smoothly")
    precondition(SpokenDefinition.firstMeaning("") == nil)
    precondition(SpokenDefinition.firstMeaning("verb | vərb | noun a word that describes an action") ==
                 "a word that describes an action")
    let web = #"<meta name="description" content="The meaning of TEST is a trial. How to use test in a sentence.">"#
    precondition(SpokenDefinition.webMeaning(web) == "a trial")
    precondition(SpokenDefinition.webMeaning(#"<meta content="The meaning of BRIEF is short." name="description">"#) == "short")
    precondition(SpokenDefinition.webMeaning("<title>Page not found</title>") == nil)

    let trial = PlaybackTrial()
    var pings = 0
    let playback = Playback(preferences: nil, ping: { pings += 1 }, meaning: { lookup in
        lookup.word == "ephemeral" ? SpokenDefinition.firstMeaning(entry) : nil
    }, speak: { text, _ in
        trial.spoken.append(text)
        try await Task.sleep(for: .milliseconds(100))
    })
    let reader = Reader(playback: playback, listen: { try await trial.microphone($0) },
                        showDefinition: { trial.tabs.append($0.word) })
    reader.applicationDidFinishLaunching(Notification(name: Notification.Name("launch")))
    try await waitUntil { !trial.tabs.isEmpty }
    precondition(playback.pingEnabled && pings == 1 && trial.spoken.isEmpty && playback.gate.blocked)
    try await waitUntil { trial.sentEcho && !trial.tabs.isEmpty }
    precondition(playback.enabled && playback.gate.blocked && playback.active)
    try await waitUntil { !playback.active }
    precondition(playback.gate.blocked)
    try await waitUntil { !playback.gate.blocked }
    precondition(trial.spoken == ["ephemeral. lasting only a short while."])
    let word = Lookup("ephemeral")!
    playback.play(word)
    try await waitUntil { trial.spoken.count == 2 }
    precondition(trial.tabs == ["ephemeral"] && trial.spoken[0] == trial.spoken[1])
    precondition(pings == 1, "Replay should not ping.")
    playback.enabled = false
    precondition(!playback.active)
    reader.open(word)
    try await waitUntil { trial.tabs.count == 2 }
    precondition(trial.spoken.count == 2 && !playback.active)
    precondition(pings == 2, "Typed lookups should ping with the voice off.")

    playback.pingEnabled = false
    playback.enabled = true
    reader.open(Lookup("unknown")!)
    try await waitUntil { !playback.active }
    precondition(trial.spoken.last?.hasPrefix("unknown.") == true && playback.notice != nil)
    precondition(pings == 2, "The ping can be turned off independently.")
    reader.toggleListening()
    print("Passed lookup ping, definition extraction, word-first playback, echo protection, replay, mute and missing entries.")
}
