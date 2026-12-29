import Foundation

/// A readable title, subtitle, key and tempo, read from folder names like
/// `Come Holy Spirit-Hello Maker-Bbm (78bpm)` or `Goodness of God - Bethel - 63 - Ab`.
public struct SongInfo: Sendable, Hashable {
    public let title: String
    /// Artist, album or version, joined with " · ". Empty when the name has nothing else.
    public let subtitle: String
    public let key: String?
    public let bpm: Int?

    public init(title: String, subtitle: String, key: String?, bpm: Int?) {
        self.title = title
        self.subtitle = subtitle
        self.key = key
        self.bpm = bpm
    }

    public static func parse(_ set: StemSet) -> SongInfo {
        let info = parse(set.song)
        guard set.hasSiblings, !set.subpath.isEmpty else { return info }
        let version = set.subpath.replacingOccurrences(of: "/", with: " · ")
        return SongInfo(title: info.title, subtitle: [info.subtitle, version].filter { !$0.isEmpty }.joined(separator: " · "),
                        key: info.key, bpm: info.bpm)
    }

    public static func parse(_ name: String) -> SongInfo {
        var text = name

        // Tempo: "125.00bpm", "70 bpm", "72.00BPM".
        var bpm: Int?
        if let r = text.range(of: #"(\d{2,3}(?:[.,]\d+)?)\s*bpm"#, options: [.regularExpression, .caseInsensitive]) {
            let number = text[r].prefix { $0.isNumber || $0 == "." || $0 == "," }.replacingOccurrences(of: ",", with: ".")
            bpm = Double(number).map { Int($0.rounded()) }.flatMap { $0 >= 40 ? $0 : nil }
            text.removeSubrange(r)
        }
        // Time signatures like "4:4" or "6/8", and underscores used as spaces.
        text = text.replacingOccurrences(of: #"\b\d{1,2}[:/]\d{1,2}\b"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "_", with: " ")

        // Split on dashes and brackets; keep a dash inside a word only when it's a time signature like 6-8.
        let separators = CharacterSet(charactersIn: "-–—()[]")
        var segments = text.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var key: String?
        segments = segments.filter { segment in
            if key == nil, isKey(segment) { key = normalizeKey(segment); return false }
            if isNoise(segment) { return false }
            return true
        }

        // "What a Beautiful Name D": a major key as the last word ("Who You Say I Am" stays whole).
        if key == nil, let last = segments.last {
            let words = last.split(separator: " ")
            if words.count >= 3, let w = words.last, isKey(String(w)), !w.hasSuffix("m") {
                key = normalizeKey(String(w))
                segments[segments.count - 1] = words.dropLast().joined(separator: " ")
            }
        }

        // Drop repeats ("Can't Help But Praise (Live)-Can't Help But Praise").
        var seen = Set<String>()
        segments = segments.filter { seen.insert(simplified($0)).inserted }

        let title = segments.first ?? name
        let subtitle = segments.dropFirst().joined(separator: " · ")
        return SongInfo(title: title, subtitle: subtitle, key: key, bpm: bpm)
    }

    static func isKey(_ s: String) -> Bool {
        s.range(of: #"^[A-G](#|b|♯|♭)?m?$"#, options: .regularExpression) != nil
    }

    static func normalizeKey(_ s: String) -> String {
        s.replacingOccurrences(of: "♯", with: "#").replacingOccurrences(of: "♭", with: "b")
    }

    /// Multitrack-vendor tags, tempos without "bpm", time signatures and leftovers.
    static func isNoise(_ s: String) -> Bool {
        let lower = s.lowercased()
        if ["mt", "multitrack", "multitracks", "live", "esp", "pt", "en"].contains(lower) { return true }
        if s.allSatisfy({ $0.isNumber || $0 == "." || $0 == ":" || $0 == "/" || $0 == " " }) { return true }
        return false
    }

    static func simplified(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "(live)", with: "").trimmingCharacters(in: .whitespaces)
    }
}
