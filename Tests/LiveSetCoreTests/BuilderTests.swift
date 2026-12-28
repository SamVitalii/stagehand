import Foundation
import Testing
@testable import LiveSetCore

@Suite struct GzipTests {
    @Test func roundTrips() throws {
        let text = Data(String(repeating: "<Value Value=\"1\" />\n", count: 5000).utf8)
        let packed = try Gzip.compress(text)
        #expect(Gzip.isGzip(packed))
        #expect(packed.count < text.count / 10)
        #expect(try Gzip.decompress(packed) == text)
    }

    @Test func rejectsDamagedData() throws {
        var packed = try Gzip.compress(Data("hello".utf8))
        packed[packed.count - 6] ^= 0xff  // corrupt the stored checksum
        #expect(throws: Gzip.Error.self) { try Gzip.decompress(packed) }
        #expect(throws: Gzip.Error.self) { try Gzip.decompress(Data("not gzip at all".utf8)) }
    }

    @Test func knownChecksum() {
        #expect(CRC32.checksum(Data("123456789".utf8)) == 0xCBF4_3926)
    }
}

@Suite struct PathTests {
    @Test func relativePaths() {
        let base = URL(fileURLWithPath: "/Volumes/K/Ableton Projects/Set Project")
        #expect(relativePath(from: base, to: URL(fileURLWithPath: "/Volumes/K/Worship Playbacks/Song/Bass.wav"))
                == "../../Worship Playbacks/Song/Bass.wav")
        #expect(relativePath(from: base, to: URL(fileURLWithPath: "/Volumes/K/Ableton Projects/Set Project/Samples/a.wav"))
                == "Samples/a.wav")
    }
}

@Suite struct AllocatorTests {
    @Test func renumbersSharedIdsAndTheirReferences() throws {
        let track = try XMLElement(xmlString: """
        <AudioTrack Id="5"><Volume><AutomationTarget Id="100"/><ModulationTarget Id="101"/></Volume>
        <Env><PointeeId Value="100"/></Env><ClipSlot Id="0"/><FreezeSequencer><VolumeModulationTarget Id="102"/></FreezeSequencer></AudioTrack>
        """)
        var ids = PointeeAllocator(next: 500)
        ids.renumber(track)
        let all = track.descendants()
        #expect(all.first { $0.name == "AutomationTarget" }?.attr("Id") == "500")
        #expect(all.first { $0.name == "ModulationTarget" }?.attr("Id") == "501")
        #expect(all.first { $0.name == "VolumeModulationTarget" }?.attr("Id") == "502")
        #expect(all.first { $0.name == "PointeeId" }?.attr("Value") == "500")
        #expect(all.first { $0.name == "ClipSlot" }?.attr("Id") == "0")  // local indices stay
        #expect(track.attr("Id") == "5")  // track Ids are handled separately
        #expect(ids.next == 503)
    }
}

/// Runs against the real library when it's mounted; skipped elsewhere.
@Suite(.enabled(if: FileManager.default.fileExists(atPath: ReferenceSet.template.path)))
struct ReferenceSetTests {
    @Test func rebuildsTheReferenceSongs() throws {
        let rules = try RulesFile.decode(Data(DefaultRules.json.utf8))
        let scan = try Library.scan(ReferenceSet.library, settings: rules.scan)
        let names = ["In The River - JC", "Goodness of God - Bethel - 63 - Ab"]
        let sets = names.map { n in scan.stemSets.first { $0.displayName == n }! }
        let songs = try Planner.plan(sets, rules: rules) { _ in .off }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("ref-test/Set.als")
        let (als, report) = try SetBuilder(template: ReferenceSet.template).build(songs, rules: rules, outputURL: out)

        #expect(report.songs.map(\.name) == names)
        #expect(report.trackCount == sets.reduce(0) { $0 + $1.stems.count })

        let doc = try XMLDocument(data: try Gzip.decompress(als))
        let liveSet = doc.rootElement()!.child("LiveSet")!
        #expect(SetValidator.check(liveSet, sceneCount: 2, expectedLocators: 2).isEmpty)

        // Goodness of God's click goes to the Click return (the reference set had it on Guide).
        let tracks = liveSet.child("Tracks")!.childElements
        let returns = tracks.filter { $0.name == "ReturnTrack" }.map { $0.value("Name/EffectiveName")! }
        let click = tracks.first { $0.value("Name/EffectiveName") == "Click Track" && $0.value("TrackGroupId") != nil
            && $0.descendants().contains { $0.name == "Path" && ($0.attr("Value") ?? "").contains("Goodness") } }!
        let sends = click.at("DeviceChain/Mixer/Sends")!.childElements.map { Double($0.value("Send/Manual")!)! }
        #expect(returns[sends.firstIndex(of: 1)!] == "B-Click")

        // Vocals are switched off.
        let bgvs = tracks.first { $0.value("Name/EffectiveName") == "BGVS" }!
        #expect(bgvs.value("DeviceChain/Mixer/Speaker/Manual") == "false")
    }
}

enum ReferenceSet {
    static let library = URL(fileURLWithPath: "/Volumes/KINGSTON/Worship Playbacks")
    static let template = TeamFolder(library: library).template
}
