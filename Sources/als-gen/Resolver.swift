import AVFoundation
import Foundation
import LiveSetCore

/// Asks about stems that match no rule, plays them on request, and saves answers to rules.json.
final class Resolver {
    private(set) var rules: RulesFile
    let rulesURL: URL
    private var player: AVAudioPlayer?
    private(set) var answered = 0

    struct Quit: Error {}

    init(rules: RulesFile, rulesURL: URL) {
        self.rules = rules
        self.rulesURL = rulesURL
    }

    /// Returns the outcome for a stem, asking when nothing decides it yet. Earlier answers apply to later stems.
    func outcome(for stem: Stem) throws -> Outcome {
        if let known = rules.classify(stem).outcome { return known }
        defer { stopPlayback() }

        let choices = rules.returns.map(Outcome.send) + [.off, .skip]
        print("\n\(stem.relativePath)  (no matching rule)")
        print("  [p] play from 30%   [s] stop   [f] show in Finder   [q] quit")
        print("  " + choices.enumerated().map { "\($0.offset + 1) \($0.element)" }.joined(separator: "   "))
        let outcome: Outcome = try loop { input in
            switch input {
            case "p": play(stem.url); return nil
            case "s": stopPlayback(); return nil
            case "f": reveal(stem.url); return nil
            case "q": throw Quit()
            default:
                if let n = Int(input), (1...choices.count).contains(n) { return choices[n - 1] }
                print("  type a number from 1 to \(choices.count), or p / s / f / q"); return nil
            }
        }

        let key = StemName.key(stem.name)
        print("  Remember \"\(outcome)\" as:  [r] rule for \"\(key)\" (every song)   [e] rule with another pattern   [o] this file only   [n] just this time")
        _ = try loop { input -> Bool? in
            switch input {
            case "r", "": try addRule(key, outcome); return true
            case "e":
                print("  pattern (words that must appear in the name, * at the end for a prefix): ", terminator: "")
                guard let text = readLine()?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
                do { try addRule(text, outcome) } catch { print("  \(error)"); return nil }
                return true
            case "o":
                rules.overrides[stem.relativePath] = outcome
                try save(); return true
            case "n": return true
            default: print("  type r, e, o or n"); return nil
            }
        }
        answered += 1
        return outcome
    }

    private func addRule(_ pattern: String, _ outcome: Outcome) throws {
        let p = try Pattern(pattern)
        rules.rules.append(Rule(patterns: [p], outcome: outcome, note: "Added from a prompt"))
        try save()
        print("  saved rule \"\(p)\" → \(outcome)")
    }

    private func save() throws { try rules.save(to: rulesURL) }

    /// Reads lines until `handle` returns a value. End of input counts as quitting.
    private func loop<T>(_ handle: (String) throws -> T?) throws -> T {
        while true {
            print("  > ", terminator: "")
            guard let line = readLine() else { throw Quit() }
            if let result = try handle(line.trimmingCharacters(in: .whitespaces).lowercased()) { return result }
        }
    }

    private func play(_ url: URL) {
        stopPlayback()
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.currentTime = p.duration * 0.3
            p.play()
            player = p
        } catch {
            print("  cannot play: \(error.localizedDescription)")
        }
    }

    private func stopPlayback() {
        player?.stop()
        player = nil
    }

    private func reveal(_ url: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-R", url.path]
        try? p.run()
    }
}
