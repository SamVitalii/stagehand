import Foundation

public enum StemName {
    /// Splits a name into lowercase words without accents. Punctuation counts as a space,
    /// and letters and digits are split apart, so `01. Wake_Synth Bass2` becomes `01 wake synth bass 2`.
    public static func tokens(_ name: String) -> [String] {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
        var words: [String] = []
        var current = ""
        var currentIsDigit = false
        for ch in folded {
            let isAlnum = ch.isLetter || ch.isNumber
            let isDigit = ch.isNumber
            if !isAlnum || (!current.isEmpty && isDigit != currentIsDigit) {
                if !current.isEmpty { words.append(current) }
                current = ""
            }
            if isAlnum {
                current.append(ch)
                currentIsDigit = isDigit
            }
        }
        if !current.isEmpty { words.append(current) }
        return words
    }

    /// The words of a name without number-only words: `Keys 2` and `Keys 1` both become `keys`.
    /// Used to group names in reports and to suggest patterns.
    public static func key(_ name: String) -> String {
        let words = tokens(name).filter { !$0.allSatisfy(\.isNumber) }
        return words.isEmpty ? tokens(name).joined(separator: " ") : words.joined(separator: " ")
    }
}

/// How a stem was classified.
public enum Classification: Sendable, Hashable {
    case override(Outcome)
    case rule(Outcome, ruleIndex: Int)
    case unmatched

    public var outcome: Outcome? {
        switch self {
        case .override(let o), .rule(let o, _): return o
        case .unmatched: return nil
        }
    }
}

extension RulesFile {
    /// Overrides win over rules; among rules the first match wins.
    public func classify(_ stem: Stem) -> Classification {
        if let o = overrides[stem.relativePath] { return .override(o) }
        let words = StemName.tokens(stem.name)
        for (i, rule) in rules.enumerated() where rule.patterns.contains(where: { $0.matches(words) }) {
            return .rule(rule.outcome, ruleIndex: i)
        }
        return .unmatched
    }
}
