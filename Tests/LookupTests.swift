import Foundation

@main
struct LookupTests {
    @MainActor
    static func main() async throws {
        let examples: [(String, Bool, String?)] = [
            (" Ephemeral! ", false, "ephemeral"),
            ("\n“Serendipity.”", false, "serendipity"),
            ("Define:   ‘Obstreperous’?", false, "obstreperous"),
            ("DEFINE naïve.", true, "naïve"),
            ("define define", true, "define"),
            ("Don’t", false, "don't"),
            ("Well‑read.", false, "well-read"),
            ("serendipity", true, nil),
            ("define", false, nil),
            ("Can you define sublime?", false, nil),
            ("Define this word", true, nil),
            ("A whole sentence.", false, nil),
            ("uh", false, nil),
            ("", false, nil),
            ("…", false, nil),
            ("39", false, nil),
            ("../other", false, nil),
            ("define foo?x=y", true, nil),
        ]
        for (text, requireDefine, expected) in examples {
            let result = Lookup.spoken(text, requireDefine: requireDefine)
            precondition(result?.word == expected, "Unexpected lookup for \(text)")
        }

        for text in ["", "word word", "-start", "end-", "x--y", "a/b", "%2e", "#fragment",
                     "https://example.org", String(repeating: "a", count: 81)] {
            precondition(Lookup(text) == nil, "Unexpectedly accepted \(text)")
        }
        precondition(Lookup("  ÉLAN ")?.url.absoluteString ==
                     "https://www.merriam-webster.com/dictionary/%C3%A9lan")

        let now = ContinuousClock.now
        var voice = VoiceLookups()
        func hear(_ text: String, _ seconds: Int) -> Lookup? {
            voice.accept(text, requireDefine: false, now: now + .seconds(seconds))
        }
        precondition(hear("I said nothing", 0) == nil)
        precondition(hear("Ephemeral.", 1)?.url.absoluteString ==
                     "https://www.merriam-webster.com/dictionary/ephemeral")
        precondition(hear("define EPHEMERAL", 2) == nil)
        precondition(hear("ephemeral", 7)?.word == "ephemeral")
        precondition(hear("petrichor", 9)?.word == "petrichor")
        print("Passed transcript, typed input, dictionary URL and duplicate checks.")

        if let browser = Lookup.firefox {
            precondition(Bundle(url: browser)?.bundleIdentifier == "org.mozilla.firefox")
            print("Found Firefox at \(browser.path).")
        } else {
            print("Firefox unavailable. Skipped browser discovery check.")
        }
        try await testListening()
        try await testPlayback()
        try await testVoices()
    }
}
