import Foundation

/// Checks a generated set for the mistakes that make Live refuse a file or quietly lose settings.
public enum SetValidator {
    public static func check(_ liveSet: XMLElement, sceneCount: Int, expectedLocators: Int? = nil) -> [String] {
        var problems: [String] = []
        let tracks = liveSet.child("Tracks")?.childElements ?? []

        // Track IDs unique, group references valid.
        let trackIds = tracks.compactMap { $0.attr("Id") }
        for (id, n) in Dictionary(grouping: trackIds, by: { $0 }).mapValues(\.count) where n > 1 {
            problems.append("track Id \(id) is used \(n) times")
        }
        let groupIds = Set(tracks.filter { $0.name == "GroupTrack" }.compactMap { $0.attr("Id") })
        for t in tracks {
            if let g = t.value("TrackGroupId"), g != "-1", !groupIds.contains(g) {
                problems.append("\(name(t)) points to group \(g), which does not exist")
            }
        }

        // Shared IDs unique and below NextPointeeId.
        let next = Int(liveSet.value("NextPointeeId") ?? "") ?? 0
        var seen = Set<Int>()
        for e in liveSet.descendants() where PointeeAllocator.isPointee(e.name ?? "") {
            guard let id = Int(e.attr("Id") ?? "") else { continue }
            if !seen.insert(id).inserted { problems.append("shared Id \(id) (<\(e.name!)>) is used more than once") }
            if id >= next { problems.append("shared Id \(id) is not below NextPointeeId \(next)") }
        }

        // Slots match scenes; sends match returns.
        let scenes = liveSet.child("Scenes")?.childElements.count ?? 0
        if scenes != sceneCount { problems.append("\(scenes) scenes, expected \(sceneCount)") }
        let returnCount = tracks.filter { $0.name == "ReturnTrack" }.count
        for t in tracks {
            switch t.name {
            case "AudioTrack", "MidiTrack":
                for path in ["DeviceChain/MainSequencer/ClipSlotList", "DeviceChain/FreezeSequencer/ClipSlotList"] {
                    let n = t.at(path)?.childElements.count ?? 0
                    if n != scenes { problems.append("\(name(t)): \(n) slots in \(path.split(separator: "/")[1]), expected \(scenes)") }
                }
            case "GroupTrack":
                let n = t.at("Slots")?.childElements.count ?? 0
                if n != scenes { problems.append("\(name(t)): \(n) group slots, expected \(scenes)") }
            default: break
            }
            if t.name != "ReturnTrack", let sends = t.at("DeviceChain/Mixer/Sends") {
                let n = sends.childElements.count
                if n != returnCount { problems.append("\(name(t)): \(n) sends, expected \(returnCount)") }
            }
        }

        // Every referenced audio file exists.
        var missing = Set<String>()
        for t in tracks where t.name == "AudioTrack" {
            for ref in t.descendants() where ref.name == "FileRef" {
                if let path = ref.value("Path"), !path.isEmpty, !FileManager.default.fileExists(atPath: path) { missing.insert(path) }
            }
        }
        problems += missing.sorted().map { "missing audio file: \($0)" }

        if let expected = expectedLocators {
            let n = liveSet.at("Locators/Locators")?.childElements.count ?? 0
            if n != expected { problems.append("\(n) locators, expected \(expected)") }
        }
        return problems
    }

    static func name(_ track: XMLElement) -> String {
        "\(track.name ?? "track") \"\(track.value("Name/EffectiveName") ?? "?")\""
    }
}
