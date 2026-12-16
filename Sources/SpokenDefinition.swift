import CoreServices
import Foundation

enum SpokenDefinition {
    static func find(_ lookup: Lookup) async -> String? {
        let range = CFRange(location: 0, length: lookup.word.utf16.count)
        if let entry = DCSCopyTextDefinition(nil, lookup.word as CFString, range)?.takeRetainedValue(),
           let meaning = firstMeaning(entry as String) {
            return meaning
        }

        // A dictionary may be disabled or lack the word. Try the same
        // Merriam-Webster page we already opened, without browser cookies.
        guard !Task.isCancelled else { return nil }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let request = URLRequest(url: lookup.url, timeoutInterval: 4)
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              response.url?.host == lookup.url.host else { return nil }
        return webMeaning(String(decoding: data, as: UTF8.self))
    }

    // Dictionary Services returns plain text with a headword, pronunciation,
    // grammatical labels, numbered senses, usage examples and etymology.
    static func firstMeaning(_ entry: String) -> String? {
        var text = entry.replacingOccurrences(of: #"\|[^|]*\|"#, with: " ", options: .regularExpression)
        let partOfSpeech = #"\s(?:proper noun|noun|verb|adjective|adverb|preposition|pronoun|conjunction|determiner|exclamation|interjection|abbreviation|plural noun|prefix|suffix|article|contraction|phrase)\b"#
        guard let label = text.range(of: partOfSpeech, options: [.regularExpression, .caseInsensitive])
        else { return nil }
        text = String(text[label.upperBound...])
        text = text.replacingOccurrences(
            of: #"^(?:\s|\d[.)]?\s|\[[^\]]*\]|[•▶])+"#, with: "", options: .regularExpression
        )
        return shorten(text)
    }

    static func webMeaning(_ html: String) -> String? {
        let pattern = #"<meta\b[^>]*\bcontent=(["'])The meaning of [^<>]+? is ([^<>]+?)\1(?=\s|/?>)"#
        guard let match = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
            .firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 2), in: html) else { return nil }
        let text = String(html[range])
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
        return shorten(text)
    }

    private static func shorten(_ definition: String) -> String? {
        var text = definition.trimmingCharacters(in: .whitespacesAndNewlines)
        let end = #"[:•▶\n]|\.(?:\s|$)|\s\d+[.)]?\s|\s(?:ORIGIN|DERIVATIVES|PHRASES)\b"#
        if let boundary = text.range(of: end, options: .regularExpression) {
            text = String(text[..<boundary.lowerBound])
        }
        let words = text.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return nil }
        let result = words.prefix(42).joined(separator: " ")
        return result.count <= 350 ? result : nil
    }
}
