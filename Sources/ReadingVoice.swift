import AVFoundation

struct ReadingVoice: Identifiable, Equatable {
    let id: String
    let name: String
    let language: String
    let quality: AVSpeechSynthesisVoiceQuality

    var title: String {
        let region = String(language.suffix(2))
        let level = quality == .premium ? " · Premium" : quality == .enhanced ? " · Enhanced" : ""
        return "\(name) (\(region))\(level)"
    }

    static func installed() -> [Self] {
        AVSpeechSynthesisVoice.speechVoices().compactMap { voice in
            guard voice.language.hasPrefix("en-"), voice.gender == .female,
                  !voice.voiceTraits.contains(.isNoveltyVoice),
                  !voice.voiceTraits.contains(.isPersonalVoice) else { return nil }
            let name = voice.name.components(separatedBy: " (").first ?? voice.name
            return Self(id: voice.identifier, name: name, language: voice.language, quality: voice.quality)
        }
    }

    // Prefer higher fidelity over accent. Break ties predictably when the
    // system returns the voices in a different order after a download.
    static func preferred(_ lhs: Self, _ rhs: Self) -> Bool {
        if lhs.quality != rhs.quality { return lhs.quality.rawValue > rhs.quality.rawValue }
        return (lhs.preference, lhs.name, lhs.id) < (rhs.preference, rhs.name, rhs.id)
    }

    private var preference: Int {
        if quality == .default && name == "Moira" { return 0 }
        if language == "en-US" {
            switch name {
            case "Ava": return 1
            case "Zoe": return 2
            default: return 3
            }
        }
        return 4
    }
}
