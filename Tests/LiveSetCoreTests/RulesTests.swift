import Foundation
import Testing
@testable import LiveSetCore

@Suite struct TokenTests {
    @Test(arguments: [
        ("Keys 2", ["keys", "2"]),
        ("ELECTRIC_3", ["electric", "3"]),
        ("01. Wake_Synth Bass2_02", ["01", "wake", "synth", "bass", "2", "02"]),
        ("Drums (Live)", ["drums", "live"]),
        ("E.DRUMS", ["e", "drums"]),
        ("Batería", ["bateria"]),
        ("Be entroned PAD's", ["be", "entroned", "pad", "s"]),
        ("808", ["808"]),
    ])
    func splitsIntoWords(input: String, expected: [String]) {
        #expect(StemName.tokens(input) == expected)
    }

    @Test func keyDropsNumberOnlyWords() {
        #expect(StemName.key("Keys 2") == "keys")
        #expect(StemName.key("Wake_Synth 1_02") == "wake synth")
        #expect(StemName.key("808") == "808")
    }
}

@Suite struct PatternTests {
    @Test func matchesWordsAnywhereInOrder() throws {
        let p = try Pattern("synth bass*")
        #expect(p.matches(StemName.tokens("Wake_Synth Bass_02")))
        #expect(p.matches(StemName.tokens("SYNTH_BASS")))
        #expect(!p.matches(StemName.tokens("Bass Synth")))
    }

    @Test func exactWordDoesNotMatchLongerWord() throws {
        let p = try Pattern("ag")
        #expect(p.matches(StemName.tokens("AG 2")))
        #expect(p.matches(StemName.tokens("Short - Ag Group")))
        #expect(!p.matches(StemName.tokens("Agua")))
    }
}

@Suite struct DefaultRulesTests {
    let rules = try! RulesFile.decode(Data(DefaultRules.json.utf8))

    func outcome(_ name: String) -> Outcome? {
        rules.classify(Stem(url: URL(fileURLWithPath: "/lib/Song/\(name).wav"), relativePath: "Song/\(name).wav")).outcome
    }

    @Test(arguments: [
        ("Guide", Outcome.send("Guide")), ("Guia", .send("Guide")),
        ("Click Track", .send("Click")), ("CLICK", .send("Click")),
        ("Drums (Live)", .send("Drums")), ("Perc 2", .send("Drums")), ("Loop", .send("Drums")), ("Synth Loop", .send("Drums")),
        ("Bass", .send("Bass")), ("SYNTH_BASS", .send("Bass")), ("Synth Bass 2", .send("Bass")),
        ("AG 2", .send("Guitars")), ("ACOUSTIC", .send("Guitars")), ("ELECTRIC_4", .send("Guitars")), ("Lap Steel", .send("Guitars")),
        ("Vox FX", .off), ("Vox Chop", .off), ("VOCES EFECTO", .off), ("BGVS FX", .off), ("E1", .send("Guitars")), ("E Piano", .send("Keys")), ("Guitarra 2", .send("Guitars")), ("Ag Group", .send("Guitars")), ("EG 6", .send("Guitars")),
        // names with song prefixes, numbering and other languages
        ("Wake_Synth Bass_02", .send("Bass")), ("MTS Drums-1", .send("Drums")), ("01. guide", .send("Guide")),
        ("Short - Keys 1", .send("Keys")), ("Washed - Piano (Multitrack by Chael)", .send("Keys")), ("Oceans GTRS 1_01", .send("Guitars")),
        ("Bateria", .send("Drums")), ("Bajo", .send("Bass")), ("Teclado 1", .send("Keys")), ("Violao", .send("Guitars")),
        ("Be entroned Orgão", .send("Keys")), ("Coro 1", .off), ("Wake_BV 1_02", .off), ("CUES", .send("Guide")),
        ("Cuerdas", .send("Keys")), ("SntBass", .send("Bass")), ("Dulcimer", .send("Guitars")), ("FX", .send("Keys")), ("Wake_Noise FX_02", .send("Keys")), ("Washed - Add Reverb (Multitrack by Chael)", .send("Keys")), ("Synth FX", .send("Keys")), ("Electric Piano", .send("Keys")),
        ("Keys 5", .send("Keys")), ("PIANO 1", .send("Keys")), ("Rhodes", .send("Keys")), ("SYNTH_2", .send("Keys")), ("Synth FX", .send("Keys")),
        ("Choir", .off), ("BGVS 2", .off), ("Alto", .off), ("Oohs", .off),
    ])
    func routesKnownNames(name: String, expected: Outcome) {
        #expect(outcome(name) == expected)
    }

    @Test func leavesUnknownNamesUnmatched() {
        #expect(outcome("SOPRO 2") == nil)
        #expect(outcome("Agua") == nil)   // "ag" is exact, not a prefix
        #expect(outcome("Mystery Stem") == nil)
    }

    @Test func overrideBeatsRules() throws {
        var rules = self.rules
        rules.overrides["Song/Keys 1.wav"] = .skip
        let stem = Stem(url: URL(fileURLWithPath: "/lib/Song/Keys 1.wav"), relativePath: "Song/Keys 1.wav")
        #expect(rules.classify(stem) == .override(.skip))
    }

    @Test func roundTripsThroughEncoding() throws {
        #expect(try RulesFile.decode(rules.encoded()) == rules)
    }
}

@Suite struct ValidationTests {
    @Test func acceptsCommentsAndTrailingCommas() throws {
        let json = """
        { // comment
          "version": 1, "returns": ["Keys"],
          "rules": [ { "match": ["piano*"], "send": "Keys", }, ],
        }
        """
        #expect(try RulesFile.decode(Data(json.utf8)).rules.count == 1)
    }

    @Test func reportsEveryProblemWithItsLocation() {
        let json = """
        { "version": 1, "returns": ["Keys", "Keys"],
          "rules": [
            { "match": ["piano"], "send": "Keyz" },
            { "match": ["a*b"], "action": "mute" },
            { "match": [], "send": "Keys", "action": "off" }
          ] }
        """
        #expect(throws: RulesError.many([
            "returns: \"Keys\" is listed twice",
            "rules[0].send: unknown return \"Keyz\" (returns are: Keys, Keys)",
            "rules[1].match[0]: pattern \"a*b\": '*' is only allowed at the end",
            "rules[1].action: \"mute\" is not valid (use \"off\" or \"skip\")",
            "rules[2].match: list at least one name",
            "rules[2]: use either \"send\" or \"action\", not both",
        ])) { try RulesFile.decode(Data(json.utf8)) }
    }

    @Test func reportsSyntaxErrors() {
        #expect(throws: RulesError.self) { try RulesFile.decode(Data("{ \"version\": ".utf8)) }
    }
}

@Suite struct LibraryScanTests {
    @Test func findsStemSetsAndSkipsIgnoredFolders() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = [
            "Song A/Guide.wav", "Song A/Click.mp3", "Song A/notes.pdf",
            "Song B/MultiTracks/Bass.wav", "Song B/MultiTracks Short/Bass.wav",
            "Song C/Project/Samples/Processed/Consolidate/Render.wav", "Song C/Project/Samples/Imported/Keys 1.wav",
            "Software/Authorize.auz",
        ]
        for f in files {
            let url = root.appendingPathComponent(f)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url)
        }
        let scan = try Library.scan(root, settings: .default)
        #expect(scan.stemSets.map(\.displayName) == ["Song A", "Song B / MultiTracks", "Song B / MultiTracks Short", "Song C"])
        #expect(scan.stemSets[0].stems.map(\.name) == ["Click", "Guide"])
        #expect(scan.stemSets[3].stems.map(\.relativePath) == ["Song C/Project/Samples/Imported/Keys 1.wav"])
        #expect(scan.foldersWithoutAudio == ["Software"])
    }
}

@Suite struct LineupTests {
    let rules = try! RulesFile.decode(Data(DefaultRules.json.utf8))

    @Test func defaultRulesHaveLineups() {
        #expect(rules.lineups["live drums and keys"]?.map(\.description) == ["drum*", "piano*", "organ*"])
    }

    @Test func switchOffKeepsRoutingButDeactivates() throws {
        let stems = ["Drums (Live)", "Perc", "Piano", "Keys 1", "BGVS"].map {
            Stem(url: URL(fileURLWithPath: "/lib/Song/\($0).wav"), relativePath: "Song/\($0).wav")
        }
        let set = StemSet(song: "Song", subpath: "", url: URL(fileURLWithPath: "/lib/Song"), stems: stems, hasSiblings: false)
        let plan = try Planner.plan([set], rules: rules, switchOff: [try Pattern("drum*"), try Pattern("piano*")]) { _ in nil }
        let byName = Dictionary(uniqueKeysWithValues: plan[0].stems.map { ($0.stem.name, $0) })
        #expect(byName["Drums (Live)"]?.outcome == .send("Drums"))
        #expect(byName["Drums (Live)"]?.isOn == false)
        #expect(byName["Perc"]?.isOn == true)       // drum* doesn't touch percussion
        #expect(byName["Piano"]?.isOn == false)
        #expect(byName["Keys 1"]?.isOn == true)
        #expect(byName["BGVS"]?.isOn == false)      // vocals are off anyway
    }

    @Test func rejectsBadLineupPatterns() {
        let json = #"{ "version": 1, "returns": ["Keys"], "rules": [], "lineups": { "x": ["a*b"], "y": [] } }"#
        #expect(throws: RulesError.many([
            "lineups[\"x\"][0]: pattern \"a*b\": '*' is only allowed at the end",
            "lineups[\"y\"]: list at least one pattern",
        ])) { try RulesFile.decode(Data(json.utf8)) }
    }
}

@Suite struct SongInfoTests {
    @Test func readsTitleKeyAndTempo() {
        let a = SongInfo.parse("Come Holy Spirit-Hello Maker-Bbm (78bpm)")
        #expect(a.title == "Come Holy Spirit" && a.subtitle == "Hello Maker" && a.key == "Bbm" && a.bpm == 78)
        let b = SongInfo.parse("Worthy - Elevation Worship (D) 67.50 bpm")
        #expect(b.title == "Worthy" && b.key == "D" && b.bpm == 68)
        let c = SongInfo.parse("Reckless Love - Gb - 83bpm - 6-8 - Bethel Music")
        #expect(c.subtitle == "Bethel Music" && c.key == "Gb")
    }

    @Test func leavesPlainNamesAlone() {
        #expect(SongInfo.parse("Who You Say I Am") == SongInfo(title: "Who You Say I Am", subtitle: "", key: nil, bpm: nil))
        #expect(SongInfo.parse("What a Beautiful Name D").key == "D")
        #expect(SongInfo.parse("Mesias (Live)-Mesias (Live)-Gb-72-2.00bpm").bpm == nil)
        #expect(SongInfo.parse("Freedom - Jesus Culture - MT").subtitle == "Jesus Culture")
    }
}
