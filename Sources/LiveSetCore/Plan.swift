import Foundation

/// A stem with its decision made: routed to a return or switched off. Skipped stems are not part of a plan.
public struct PlannedStem: Sendable, Hashable {
    public let stem: Stem
    public let outcome: Outcome
    /// False when the show's lineup switches this stem off (a live player covers it). Its sends stay set,
    /// so switching the track back on in Live restores the routing.
    public var active: Bool = true

    /// Whether the track plays: routed and not switched off by the lineup.
    public var isOn: Bool { active && outcome != .off }
}

public struct PlannedSong: Sendable, Hashable {
    public let name: String
    public let stems: [PlannedStem]
}

public enum Planner {
    /// Classifies every stem. `resolve` is asked about stems that match no rule; returning nil leaves them
    /// unresolved, which makes the plan fail with the full list.
    /// Tracks are ordered like the reference set: by return (Guide, Click, Drums, …), switched-off tracks last.
    /// `switchOff` patterns (from `--off` or a lineup) deactivate matching stems without changing their routing.
    public static func plan(_ stemSets: [StemSet], rules: RulesFile, switchOff: [Pattern] = [],
                            resolve: (Stem) throws -> Outcome?) throws -> [PlannedSong] {
        var unresolved: [Stem] = []
        var songs: [PlannedSong] = []
        for set in stemSets {
            var planned: [PlannedStem] = []
            for stem in set.stems {
                var outcome = rules.classify(stem).outcome
                if outcome == nil {
                    switch rules.unmatched {
                    case .off: outcome = .off
                    case .skip: outcome = .skip
                    case .ask: outcome = try resolve(stem)
                    }
                }
                guard let outcome else { unresolved.append(stem); continue }
                if outcome != .skip {
                    let words = StemName.tokens(stem.name)
                    let off = switchOff.contains { $0.matches(words) }
                    planned.append(PlannedStem(stem: stem, outcome: outcome, active: !off))
                }
            }
            planned.sort { a, b in
                let (ra, rb) = (rank(a.outcome, rules), rank(b.outcome, rules))
                return ra != rb ? ra < rb : a.stem.name.localizedStandardCompare(b.stem.name) == .orderedAscending
            }
            songs.append(PlannedSong(name: set.displayName, stems: planned))
        }
        if !unresolved.isEmpty { throw BuildError.unresolved(unresolved) }
        return songs
    }

    static func rank(_ outcome: Outcome, _ rules: RulesFile) -> Int {
        switch outcome {
        case .send(let name): return rules.returns.firstIndex(of: name) ?? rules.returns.count
        case .off: return rules.returns.count + 1
        case .skip: return rules.returns.count + 2
        }
    }
}
