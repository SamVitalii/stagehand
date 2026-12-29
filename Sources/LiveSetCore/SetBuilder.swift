import Foundation

/// Writes a performance set by copying parts of a template `.als`.
///
/// From the template it keeps everything that is not a song: return tracks, Main track, tempo, other tracks.
/// It uses the first song group and one of its audio tracks as patterns, removes the template's songs,
/// then adds one group per planned song with one audio track per stem: a Session clip in the song's scene
/// and an Arrangement clip, songs one after another with a gap.
public struct SetBuilder {
    public struct Options: Sendable {
        /// Empty bars between songs in the Arrangement.
        public var gapBars = 8
        /// Live color index for switched-off tracks: 55 is Live's mid grey, like Off in the app.
        public var offColor = 55
        public init() {}
    }

    public struct Report: Sendable {
        public let songs: [(name: String, tracks: Int, startBar: Int)]
        public let trackCount: Int
    }

    let templateXML: Data
    let options: Options

    public init(template url: URL, options: Options = Options()) throws {
        let raw = try Data(contentsOf: url)
        templateXML = Gzip.isGzip(raw) ? try Gzip.decompress(raw) : raw
        self.options = options
    }

    /// Builds the set and returns the gzip-compressed `.als` bytes. Nothing is written to disk.
    /// `outputURL` is only used to compute the relative sample paths Live stores next to the absolute ones.
    public func build(_ songs: [PlannedSong], rules: RulesFile, outputURL: URL,
                      audioInfo: (URL) throws -> AudioInfo = AudioInfo.read) throws -> (als: Data, report: Report) {
        let doc = try XMLDocument(data: templateXML, options: [.nodePreserveWhitespace, .nodePreserveEmptyElements])
        guard let liveSet = doc.rootElement()?.child("LiveSet") else { throw BuildError.template("no <LiveSet> element") }
        let tracksNode = try liveSet.require("Tracks")
        let allTracks = tracksNode.childElements

        // Return tracks: map each rules.json return to the template's return track by name.
        let returnTracks = allTracks.filter { $0.name == "ReturnTrack" }
        let returnIndex = try mapReturns(rules.returns, returnTracks)
        let returnColors = returnTracks.map { $0.value("Color") ?? "0" }

        // Patterns taken from the template.
        guard let protoAudio = allTracks.first(where: { $0.name == "AudioTrack" && sessionClip($0) != nil && arrangementClip($0) != nil }) else {
            throw BuildError.template("needs at least one audio track with both a Session clip and an Arrangement clip")
        }
        let protoGroupId = protoAudio.value("TrackGroupId") ?? "-1"
        guard let protoGroup = allTracks.first(where: { $0.name == "GroupTrack" && $0.attr("Id") == protoGroupId }) else {
            throw BuildError.template("the pattern audio track \"\(protoAudio.value("Name/EffectiveName") ?? "?")\" must be inside a song group")
        }
        let containerId = protoGroup.value("TrackGroupId") ?? "-1"
        let sendCount = protoAudio.at("DeviceChain/Mixer/Sends")?.childElements.count ?? 0
        guard sendCount == returnTracks.count else {
            throw BuildError.template("audio tracks have \(sendCount) sends but there are \(returnTracks.count) return tracks")
        }
        let audioPattern = protoAudio.deepCopy()
        let groupPattern = protoGroup.deepCopy()
        let sessionClipPattern = sessionClip(protoAudio)!.deepCopy()
        let arrangementClipPattern = arrangementClip(protoAudio)!.deepCopy()
        guard let scenesNode = liveSet.child("Scenes"), let scenePattern = scenesNode.childElements.first?.deepCopy() else {
            throw BuildError.template("no scenes")
        }
        let groupColors = songGroups(in: allTracks, containerId: containerId).compactMap { $0.value("Color") }
        let tempo = Double(liveSet.value("MainTrack/DeviceChain/Mixer/Tempo/Manual")
                           ?? liveSet.value("MasterTrack/DeviceChain/Mixer/Tempo/Manual") ?? "120") ?? 120

        var nextTrackId = (allTracks.compactMap { Int($0.attr("Id") ?? "") }.max() ?? 0) + 1
        var ids = PointeeAllocator(next: Int(liveSet.value("NextPointeeId") ?? "") ?? 1)

        // Remove the template's songs (song groups and everything inside them).
        let removed = Set(songGroups(in: allTracks, containerId: containerId).flatMap { descendants(of: $0, in: allTracks) + [$0] }.map(ObjectIdentifier.init))
        for (i, node) in (tracksNode.children ?? []).enumerated().reversed() {
            if let e = node as? XMLElement, removed.contains(ObjectIdentifier(e)) {
                tracksNode.removeChild(at: i)
                // drop the whitespace before it too, so the output stays tidy
                if i > 0, let prev = tracksNode.child(at: i - 1), prev.kind == .text { tracksNode.removeChild(at: i - 1) }
            }
        }

        // Scenes: one per song, keys 1–9 then 0 for the first ten.
        let sceneCount = max(songs.count, 1)
        scenesNode.removeAllChildElements()
        for i in 0..<sceneCount {
            let scene = scenePattern.deepCopy()
            scene.setAttr("Id", String(i))
            try scene.setValue("Name", i < songs.count ? songs[i].name : "")
            if let keyIndex = scene.child("KeyMidi")?.index { scene.removeChild(at: keyIndex) }
            if i < min(songs.count, 10) {
                let key = try XMLElement(xmlString: """
                <KeyMidi><PersistentKeyString Value="\(i == 9 ? 0 : i + 1)" /><IsNote Value="false" /><Channel Value="-1" /><NoteOrController Value="-1" /><LowerRangeNote Value="-1" /><UpperRangeNote Value="-1" /><ControllerMapMode Value="0" /></KeyMidi>
                """)
                scene.insertChild(key, at: 0)
            }
            scenesNode.addChild(scene)
        }

        // Every track that stays must have one clip slot per scene.
        let emptySlot = makeEmptySlot(from: audioPattern)
        for track in tracksNode.childElements { try resizeSlots(track, count: sceneCount, emptySlot: emptySlot) }

        // Insert after the container group (and anything already inside it), or before the return tracks.
        var insertAt = insertionIndex(tracksNode, containerId: containerId)
        func insert(_ track: XMLElement) {
            tracksNode.insertChild(XMLNode.text(withStringValue: "\n\t\t\t") as! XMLNode, at: insertAt)
            tracksNode.insertChild(track, at: insertAt + 1)
            insertAt += 2
        }

        let locators = try liveSet.require("Locators/Locators")
        locators.removeAllChildElements()
        var reportSongs: [(String, Int, Int)] = []
        var position = 0.0  // beats
        var trackCount = 0

        for (songIndex, song) in songs.enumerated() {
            let group = groupPattern.deepCopy()
            let groupId = nextTrackId; nextTrackId += 1
            group.setAttr("Id", String(groupId))
            ids.renumber(group)
            try setName(group, song.name)
            try group.setValue("Color", groupColors.isEmpty ? "0" : groupColors[songIndex % groupColors.count])
            try group.setValue("TrackGroupId", containerId)
            clearAutomation(group)
            try resizeSlots(group, count: sceneCount, emptySlot: emptySlot)
            insert(group)

            var songLength = 0.0
            for planned in song.stems {
                let info = try audioInfo(planned.stem.url)
                let track = audioPattern.deepCopy()
                track.setAttr("Id", String(nextTrackId)); nextTrackId += 1
                ids.renumber(track)
                try setName(track, planned.stem.name)
                try track.setValue("Name/MemorizedFirstClipName", planned.stem.name)
                try track.setValue("TrackGroupId", String(groupId))
                clearAutomation(track)

                let color: String
                let sends = try track.require("DeviceChain/Mixer/Sends").childElements
                var target: Int? = nil
                switch planned.outcome {
                case .send(let name): target = returnIndex[name]; color = returnColors[target!]
                default: color = String(options.offColor)
                }
                for (k, holder) in sends.enumerated() {
                    try holder.setValue("Send/Manual", k == target ? "1" : "0.0003162277571")
                }
                try track.setValue("DeviceChain/Mixer/Speaker/Manual", planned.isOn ? "true" : "false")
                try track.setValue("DeviceChain/Mixer/Volume/Manual", "1")
                try track.setValue("Color", color)

                // Session clip in this song's scene.
                try resizeSlots(track, count: sceneCount, emptySlot: emptySlot, clearClips: true)
                let session = sessionClipPattern.deepCopy()
                let sessionSpan = try updateClip(session, stem: planned.stem, info: info, color: color, start: 0, tempo: tempo, outputURL: outputURL)
                session.setAttr("Time", "0")
                let slots = try track.require("DeviceChain/MainSequencer/ClipSlotList").childElements
                try slots[songIndex].require("ClipSlot/Value").addChild(session)
                _ = sessionSpan

                // Arrangement clip at the song's position.
                let events = try track.require("DeviceChain/MainSequencer/Sample/ArrangerAutomation/Events")
                events.removeAllChildElements()
                let arrangement = arrangementClipPattern.deepCopy()
                let span = try updateClip(arrangement, stem: planned.stem, info: info, color: color, start: position, tempo: tempo, outputURL: outputURL)
                events.addChild(arrangement)
                track.at("DeviceChain/FreezeSequencer/Sample/ArrangerAutomation/Events")?.removeAllChildElements()
                songLength = max(songLength, span)

                insert(track)
                trackCount += 1
            }

            let locator = try XMLElement(xmlString: """
            <Locator Id="\(songIndex)"><LomId Value="0" /><Time Value="\(liveNumber(position))" /><Name Value="" /><Annotation Value="" /><IsSongStart Value="false" /></Locator>
            """)
            try locator.setValue("Name", song.name)  // set separately so names are XML-escaped
            locators.addChild(locator)
            reportSongs.append((song.name, song.stems.count, Int(position / 4) + 1))

            let end = position + songLength
            position = (end / 4).rounded(.up) * 4 + Double(options.gapBars * 4)
        }

        try liveSet.setValue("NextPointeeId", String(ids.next))
        if liveSet.child("HighlightedTrackIndex") != nil { try liveSet.setValue("HighlightedTrackIndex", "0") }

        let problems = SetValidator.check(liveSet, sceneCount: sceneCount, expectedLocators: songs.count)
        if !problems.isEmpty { throw BuildError.invalid(problems) }

        // Write the declaration the way Live does; XMLDocument would add standalone="yes".
        let body = doc.rootElement()!.xmlString(options: [.nodePreserveWhitespace, .nodeCompactEmptyElement])
        let xml = Data(("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" + body).utf8)
        return (try Gzip.compress(xml),
                Report(songs: reportSongs.map { (name: $0.0, tracks: $0.1, startBar: $0.2) }, trackCount: trackCount))
    }

    // MARK: - Clips

    /// Points a copied clip at a new file and sets its length. Returns the clip's length in song beats.
    ///
    /// Warped clips keep their loop in beats, converted with the clip's own warp markers;
    /// unwarped clips keep it in seconds and take `seconds × tempo / 60` beats on the timeline.
    func updateClip(_ clip: XMLElement, stem: Stem, info: AudioInfo, color: String,
                    start: Double, tempo: Double, outputURL: URL) throws -> Double {
        let warped = clip.value("IsWarped") == "true"
        let beatsPerSecond = warpRatio(clip) ?? tempo / 60
        let loopLength = warped ? info.seconds * beatsPerSecond : info.seconds
        let span = warped ? loopLength : info.seconds * tempo / 60

        clip.setAttr("Time", liveNumber(start))
        try clip.setValue("CurrentStart", liveNumber(start))
        try clip.setValue("CurrentEnd", liveNumber(start + span))
        try clip.setValue("Loop/LoopStart", "0")
        try clip.setValue("Loop/LoopEnd", liveNumber(loopLength))
        try clip.setValue("Loop/StartRelative", "0")
        try clip.setValue("Loop/OutMarker", liveNumber(loopLength))
        try clip.setValue("Loop/HiddenLoopStart", "0")
        try clip.setValue("Loop/HiddenLoopEnd", liveNumber(loopLength))
        try clip.setValue("Name", stem.name)
        try clip.setValue("Color", color)
        clip.at("Envelopes/Envelopes")?.removeAllChildElements()

        let sample = try clip.require("SampleRef")
        let relative = relativePath(from: outputURL.deletingLastPathComponent(), to: stem.url)
        var fileRefs = [try sample.require("FileRef")]
        if let original = sample.at("SourceContext/SourceContext/OriginalFileRef/FileRef") { fileRefs.append(original) }
        for ref in fileRefs {
            try ref.setValue("Path", stem.url.path)
            try ref.setValue("RelativePath", relative)
            try ref.setValue("OriginalFileSize", String(info.fileSize))
            try ref.setValue("OriginalCrc", "0")
        }
        if sample.at("SourceContext/SourceContext/BrowserContentPath") != nil {
            try sample.setValue("SourceContext/SourceContext/BrowserContentPath", "")
        }
        try sample.setValue("LastModDate", String(info.modificationDate))
        try sample.setValue("DefaultDuration", String(info.frames))
        try sample.setValue("DefaultSampleRate", liveNumber(info.sampleRate))
        return span
    }

    /// Beats per second implied by the clip's warp markers (the template's clips use two markers at 120 BPM).
    func warpRatio(_ clip: XMLElement) -> Double? {
        guard let last = clip.at("WarpMarkers")?.childElements.last,
              let sec = Double(last.attr("SecTime") ?? ""), let beat = Double(last.attr("BeatTime") ?? ""), sec > 0 else { return nil }
        return beat / sec
    }

    // MARK: - Tracks

    func sessionClip(_ track: XMLElement) -> XMLElement? {
        track.at("DeviceChain/MainSequencer/ClipSlotList")?.childElements.lazy.compactMap { $0.at("ClipSlot/Value/AudioClip") }.first
    }

    func arrangementClip(_ track: XMLElement) -> XMLElement? {
        track.at("DeviceChain/MainSequencer/Sample/ArrangerAutomation/Events/AudioClip")
    }

    /// Groups directly inside the container (or at top level) that contain audio: the template's songs.
    func songGroups(in tracks: [XMLElement], containerId: String) -> [XMLElement] {
        tracks.filter { t in
            t.name == "GroupTrack" && t.value("TrackGroupId") == containerId
                && descendants(of: t, in: tracks).contains { $0.name == "AudioTrack" }
        }
    }

    func descendants(of group: XMLElement, in tracks: [XMLElement]) -> [XMLElement] {
        guard let id = group.attr("Id") else { return [] }
        let children = tracks.filter { $0.value("TrackGroupId") == id }
        return children + children.filter { $0.name == "GroupTrack" }.flatMap { descendants(of: $0, in: tracks) }
    }

    func insertionIndex(_ tracksNode: XMLElement, containerId: String) -> Int {
        let nodes = tracksNode.children ?? []
        let elements = tracksNode.childElements
        if containerId != "-1", let container = elements.first(where: { $0.attr("Id") == containerId }) {
            let inside = Set((descendants(of: container, in: elements) + [container]).map(ObjectIdentifier.init))
            if let last = nodes.lastIndex(where: { ($0 as? XMLElement).map { inside.contains(ObjectIdentifier($0)) } ?? false }) {
                return last + 1
            }
        }
        return nodes.firstIndex { ($0 as? XMLElement)?.name == "ReturnTrack" } ?? nodes.count
    }

    func setName(_ track: XMLElement, _ name: String) throws {
        try track.setValue("Name/EffectiveName", name)
        try track.setValue("Name/UserName", name)
    }

    func clearAutomation(_ track: XMLElement) {
        track.at("AutomationEnvelopes/Envelopes")?.removeAllChildElements()
    }

    func makeEmptySlot(from track: XMLElement) -> XMLElement {
        let slot = track.at("DeviceChain/MainSequencer/ClipSlotList")!.childElements.first!.deepCopy()
        slot.at("ClipSlot/Value")?.removeAllChildElements()
        return slot
    }

    /// Gives a track exactly `count` slots (Session and freeze slots for audio/MIDI tracks, group slots for groups).
    func resizeSlots(_ track: XMLElement, count: Int, emptySlot: XMLElement, clearClips: Bool = false) throws {
        switch track.name {
        case "AudioTrack", "MidiTrack":
            for path in ["DeviceChain/MainSequencer/ClipSlotList", "DeviceChain/FreezeSequencer/ClipSlotList"] {
                guard let list = track.at(path) else { continue }
                if clearClips { list.removeAllChildElements() }
                resize(list, count: count) { emptySlot.deepCopy() }
            }
        case "GroupTrack":
            guard let list = track.at("Slots") else { return }
            resize(list, count: count) { try! XMLElement(xmlString: #"<GroupTrackSlot Id="0"><LomId Value="0" /></GroupTrackSlot>"#) }
        default:
            return
        }
    }

    func resize(_ list: XMLElement, count: Int, make: () -> XMLElement) {
        var items = list.childElements
        while items.count > count { items.removeLast().detach() }
        while items.count < count { let e = make(); list.addChild(e); items.append(e) }
        for (i, e) in items.enumerated() { e.setAttr("Id", String(i)) }
    }

    func mapReturns(_ names: [String], _ returnTracks: [XMLElement]) throws -> [String: Int] {
        let trackNames = returnTracks.map { $0.value("Name/EffectiveName") ?? "" }
        var map: [String: Int] = [:]
        for name in names {
            let exact = trackNames.indices.filter { trackNames[$0].caseInsensitiveCompare(name) == .orderedSame }
            let pattern = try Pattern(name)
            let byWords = trackNames.indices.filter { pattern.matches(StemName.tokens(trackNames[$0])) }
            let found = exact.isEmpty ? byWords : exact
            guard found.count == 1 else {
                throw BuildError.template(found.isEmpty
                    ? "no return track for \"\(name)\" (return tracks: \(trackNames.joined(separator: ", ")))"
                    : "several return tracks match \"\(name)\": \(found.map { trackNames[$0] }.joined(separator: ", "))")
            }
            map[name] = found[0]
        }
        return map
    }
}

/// Hands out Live's shared IDs (automation and modulation targets) above everything in the template.
struct PointeeAllocator {
    var next: Int

    static func isPointee(_ tag: String) -> Bool {
        tag == "AutomationTarget" || tag == "ModulationTarget" || tag == "Pointee" || tag.hasSuffix("ModulationTarget")
    }

    /// Gives every shared ID inside `element` a fresh number and updates references (`PointeeId`) inside it.
    mutating func renumber(_ element: XMLElement) {
        var map: [String: String] = [:]
        let all = element.descendants()
        for e in all where Self.isPointee(e.name ?? "") {
            guard let old = e.attr("Id") else { continue }
            let new = String(next); next += 1
            map[old] = new
            e.setAttr("Id", new)
        }
        for e in all where e.name == "PointeeId" {
            if let old = e.attr("Value"), let new = map[old] { e.setAttr("Value", new) }
        }
    }
}

/// Live stores sample paths both absolute and relative to the set's folder.
func relativePath(from base: URL, to target: URL) -> String {
    let b = base.standardizedFileURL.pathComponents, t = target.standardizedFileURL.pathComponents
    var common = 0
    while common < b.count, common < t.count, b[common] == t[common] { common += 1 }
    let ups = Array(repeating: "..", count: b.count - common)
    return (ups + t[common...]).joined(separator: "/")
}
