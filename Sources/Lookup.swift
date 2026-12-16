import AppKit

struct Lookup: Equatable {
    let word: String

    // Only a single dictionary entry can leave the app. Don't search for
    // sentences or treat a transcript as an arbitrary URL.
    init?(_ text: String) {
        let word = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‑", with: "-")
            .replacingOccurrences(of: "‐", with: "-")
            .lowercased()
        guard !word.isEmpty, word.count <= 80,
              word.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "-" || $0 == "'" })
                .allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isLetter) })
        else { return nil }
        self.word = word
    }

    static func spoken(_ transcript: String, requireDefine: Bool) -> Lookup? {
        let punctuation = CharacterSet(charactersIn: ".,!?:;“”\"‘’'()…")
        let tokens = transcript.split(whereSeparator: \.isWhitespace)
            .map { $0.trimmingCharacters(in: punctuation).lowercased() }

        if tokens.count == 2, tokens[0] == "define" {
            return Lookup(tokens[1])
        }
        guard !requireDefine, tokens.count == 1,
              !["define", "um", "uh", "hmm", "mmm"].contains(tokens[0])
        else { return nil }
        return Lookup(tokens[0])
    }

    var url: URL {
        URL(string: "https://www.merriam-webster.com/dictionary/")!
            .appending(component: word)
    }

    @MainActor
    static var firefox: URL? {
        let identifier = "org.mozilla.firefox"
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) {
            return app
        }
        let app = URL(filePath: "/Applications/Firefox.app")
        return Bundle(url: app)?.bundleIdentifier == identifier ? app : nil
    }

    @MainActor
    func openInFirefox() async throws {
        guard let firefox = Self.firefox else {
            throw CocoaError(.fileNoSuchFile, userInfo: [
                NSLocalizedDescriptionKey: "Couldn’t find Firefox. Install it in Applications and try again."
            ])
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        try await NSWorkspace.shared.open([url], withApplicationAt: firefox, configuration: configuration)
    }
}

struct VoiceLookups {
    private var last: (lookup: Lookup, time: ContinuousClock.Instant)?

    mutating func accept(_ transcript: String, requireDefine: Bool,
                         now: ContinuousClock.Instant = .now) -> Lookup? {
        guard let lookup = Lookup.spoken(transcript, requireDefine: requireDefine) else { return nil }
        if let last, last.lookup == lookup, now - last.time < .seconds(6) { return nil }
        last = (lookup, now)
        return lookup
    }
}
