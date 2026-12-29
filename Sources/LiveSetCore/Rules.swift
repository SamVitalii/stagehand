import Foundation

/// What happens to a stem in the generated set.
public enum Outcome: Sendable, Hashable, CustomStringConvertible {
    /// Track is active and sends at 0 dB to the named return.
    case send(String)
    /// Track is in the set but switched off (Track Activator off).
    case off
    /// Track is not added to the set.
    case skip

    public var description: String {
        switch self {
        case .send(let name): return name
        case .off: return "off"
        case .skip: return "skip"
        }
    }
}

/// What to do with a stem that matches no rule and no override.
public enum UnmatchedPolicy: String, Sendable, Codable {
    case ask, off, skip
}

/// One name pattern: one or more words that must appear together, in order, anywhere in the stem name.
/// A trailing `*` lets the last word match as a prefix: `drum*` matches `Drums`, `Drum Loop` and `Wake_Drums_02`.
public struct Pattern: Sendable, Hashable, CustomStringConvertible {
    public let words: [String]
    public let isPrefix: Bool

    public init(_ raw: String) throws {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        let isPrefix = trimmed.hasSuffix("*")
        let body = isPrefix ? String(trimmed.dropLast()) : trimmed
        guard !body.contains("*") else {
            throw RulesError.invalid("pattern \"\(raw)\": '*' is only allowed at the end")
        }
        let words = StemName.tokens(body)
        guard !words.isEmpty else {
            throw RulesError.invalid("pattern \"\(raw)\" has no letters or digits")
        }
        self.words = words
        self.isPrefix = isPrefix
    }

    public func matches(_ nameWords: [String]) -> Bool {
        guard nameWords.count >= words.count else { return false }
        for start in 0...(nameWords.count - words.count) {
            let matched = words.indices.allSatisfy { j in
                let word = nameWords[start + j]
                return (isPrefix && j == words.count - 1) ? word.hasPrefix(words[j]) : word == words[j]
            }
            if matched { return true }
        }
        return false
    }

    public var description: String { words.joined(separator: " ") + (isPrefix ? "*" : "") }
}

public struct Rule: Sendable, Hashable {
    public var patterns: [Pattern]
    public var outcome: Outcome
    /// Free-text note. Use this instead of comments: the tool keeps notes when it rewrites the file.
    public var note: String?

    public init(patterns: [Pattern], outcome: Outcome, note: String? = nil) {
        self.patterns = patterns
        self.outcome = outcome
        self.note = note
    }
}

/// Folders the library scan ignores, matched by folder name or by a path ending (`Samples/Processed`).
public struct ScanSettings: Sendable, Hashable {
    public var ignore: [String]
    public var audioExtensions: [String]

    public static let `default` = ScanSettings(
        ignore: ["Backup", "Ableton Project Info", "Samples/Processed", "Samples/Recorded", "Freeze"],
        audioExtensions: ["wav", "mp3", "aif", "aiff", "m4a", "flac"]
    )
}

/// The team's `rules.json`: how stem names map to returns.
public struct RulesFile: Sendable, Hashable {
    public static let currentVersion = 1

    public var returns: [String]
    public var rules: [Rule]
    /// Per-file decisions, keyed by path relative to the library root.
    public var overrides: [String: Outcome]
    public var unmatched: UnmatchedPolicy
    public var scan: ScanSettings
    /// Named sets of stem patterns to switch off for a show, such as `"live drums": ["drum*"]`.
    public var lineups: [String: [Pattern]]

    public init(returns: [String], rules: [Rule], overrides: [String: Outcome] = [:],
                unmatched: UnmatchedPolicy = .ask, scan: ScanSettings = .default, lineups: [String: [Pattern]] = [:]) {
        self.returns = returns
        self.rules = rules
        self.overrides = overrides
        self.unmatched = unmatched
        self.scan = scan
        self.lineups = lineups
    }
}

public enum RulesError: Error, CustomStringConvertible, Equatable {
    case syntax(String)
    case invalid(String)
    case many([String])

    public var description: String {
        switch self {
        case .syntax(let m): return "rules.json is not valid JSON: \(m)"
        case .invalid(let m): return "rules.json: \(m)"
        case .many(let ms): return "rules.json has \(ms.count) problem(s):\n" + ms.map { "  - \($0)" }.joined(separator: "\n")
        }
    }
}

// MARK: - Reading and writing

extension RulesFile {
    public static func load(from url: URL) throws -> RulesFile {
        try decode(Data(contentsOf: url))
    }

    /// Decodes and validates. Comments and trailing commas are accepted (JSON5).
    public static func decode(_ data: Data) throws -> RulesFile {
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        let raw: RawRulesFile
        do {
            raw = try decoder.decode(RawRulesFile.self, from: data)
        } catch let DecodingError.dataCorrupted(ctx) {
            let underlying = (ctx.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String
            throw RulesError.syntax(underlying ?? ctx.debugDescription)
        } catch let DecodingError.keyNotFound(key, ctx) {
            throw RulesError.invalid("\(path(ctx.codingPath + [key])): missing")
        } catch let DecodingError.typeMismatch(_, ctx) {
            throw RulesError.invalid("\(path(ctx.codingPath)): \(ctx.debugDescription)")
        } catch let DecodingError.valueNotFound(_, ctx) {
            throw RulesError.invalid("\(path(ctx.codingPath)): \(ctx.debugDescription)")
        }
        return try raw.validated()
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(RawRulesFile(self))
    }

    public func save(to url: URL) throws {
        try encoded().write(to: url, options: .atomic)
    }

    static func path(_ keys: [CodingKey]) -> String {
        keys.reduce(into: "") { acc, key in
            if let i = key.intValue { acc += "[\(i)]" } else { acc += acc.isEmpty ? key.stringValue : ".\(key.stringValue)" }
        }
    }
}

/// The on-disk shape. Kept separate so validation can report every problem with its location.
struct RawRulesFile: Codable {
    struct RawOutcome: Codable {
        var send: String?
        var action: String?
        var note: String?
    }
    struct RawRule: Codable {
        var match: [String]
        var send: String?
        var action: String?
        var note: String?
    }
    struct RawScan: Codable {
        var ignore: [String]?
        var audioExtensions: [String]?
    }

    var version: Int
    var returns: [String]
    var rules: [RawRule]
    var overrides: [String: RawOutcome]?
    var unmatched: UnmatchedPolicy?
    var scan: RawScan?
    var lineups: [String: [String]]?

    init(_ file: RulesFile) {
        version = RulesFile.currentVersion
        returns = file.returns
        rules = file.rules.map { rule in
            let (send, action) = Self.split(rule.outcome)
            return RawRule(match: rule.patterns.map(\.description), send: send, action: action, note: rule.note)
        }
        overrides = file.overrides.mapValues { outcome in
            let (send, action) = Self.split(outcome)
            return RawOutcome(send: send, action: action)
        }
        unmatched = file.unmatched
        scan = RawScan(ignore: file.scan.ignore, audioExtensions: file.scan.audioExtensions)
        lineups = file.lineups.isEmpty ? nil : file.lineups.mapValues { $0.map(\.description) }
    }

    static func split(_ outcome: Outcome) -> (String?, String?) {
        switch outcome {
        case .send(let name): return (name, nil)
        case .off: return (nil, "off")
        case .skip: return (nil, "skip")
        }
    }

    func validated() throws -> RulesFile {
        var problems: [String] = []
        if version != RulesFile.currentVersion {
            problems.append("version: \(version) is not supported (expected \(RulesFile.currentVersion))")
        }
        if returns.isEmpty { problems.append("returns: list at least one return") }
        let duplicates = Dictionary(grouping: returns, by: { $0 }).filter { $1.count > 1 }.keys
        for name in duplicates.sorted() { problems.append("returns: \"\(name)\" is listed twice") }

        func outcome(send: String?, action: String?, at where_: String) -> Outcome? {
            switch (send, action) {
            case (let name?, nil):
                guard returns.contains(name) else {
                    problems.append("\(where_).send: unknown return \"\(name)\" (returns are: \(returns.joined(separator: ", ")))")
                    return nil
                }
                return .send(name)
            case (nil, "off"?): return .off
            case (nil, "skip"?): return .skip
            case (nil, let other?):
                problems.append("\(where_).action: \"\(other)\" is not valid (use \"off\" or \"skip\")")
                return nil
            case (nil, nil):
                problems.append("\(where_): needs \"send\" or \"action\"")
                return nil
            case (_?, _?):
                problems.append("\(where_): use either \"send\" or \"action\", not both")
                return nil
            }
        }

        var rules: [Rule] = []
        for (i, raw) in self.rules.enumerated() {
            let where_ = "rules[\(i)]"
            if raw.match.isEmpty { problems.append("\(where_).match: list at least one name") }
            var patterns: [Pattern] = []
            for (j, text) in raw.match.enumerated() {
                do { patterns.append(try Pattern(text)) } catch let RulesError.invalid(m) {
                    problems.append("\(where_).match[\(j)]: \(m)")
                } catch { problems.append("\(where_).match[\(j)]: \(error)") }
            }
            if let o = outcome(send: raw.send, action: raw.action, at: where_) {
                rules.append(Rule(patterns: patterns, outcome: o, note: raw.note))
            }
        }

        var overrides: [String: Outcome] = [:]
        for (key, raw) in (self.overrides ?? [:]).sorted(by: { $0.key < $1.key }) {
            if let o = outcome(send: raw.send, action: raw.action, at: "overrides[\"\(key)\"]") { overrides[key] = o }
        }

        var lineups: [String: [Pattern]] = [:]
        for (name, texts) in (self.lineups ?? [:]).sorted(by: { $0.key < $1.key }) {
            if texts.isEmpty { problems.append("lineups[\"\(name)\"]: list at least one pattern") }
            var patterns: [Pattern] = []
            for (j, text) in texts.enumerated() {
                do { patterns.append(try Pattern(text)) } catch let RulesError.invalid(m) {
                    problems.append("lineups[\"\(name)\"][\(j)]: \(m)")
                } catch { problems.append("lineups[\"\(name)\"][\(j)]: \(error)") }
            }
            lineups[name] = patterns
        }

        if !problems.isEmpty { throw RulesError.many(problems) }
        let defaults = ScanSettings.default
        return RulesFile(
            returns: returns, rules: rules, overrides: overrides,
            unmatched: unmatched ?? .ask,
            scan: ScanSettings(ignore: scan?.ignore ?? defaults.ignore,
                               audioExtensions: (scan?.audioExtensions ?? defaults.audioExtensions).map { $0.lowercased() }),
            lineups: lineups
        )
    }
}

// MARK: - Changing rules

extension RulesFile {
    /// Appends a rule for one pattern. Appending is enough for a name no rule matched yet.
    public mutating func addRule(pattern: String, outcome: Outcome, note: String? = "Added from a prompt") throws {
        rules.append(Rule(patterns: [try Pattern(pattern)], outcome: outcome, note: note))
    }

    /// Stems in these stem sets that no rule or override decides.
    public func unmatchedStems(in sets: [StemSet]) -> [Stem] {
        sets.flatMap(\.stems).filter { classify($0) == .unmatched }
    }
}
