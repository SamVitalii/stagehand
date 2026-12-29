import Foundation

/// Finds the actual song library from whatever folder someone picks: the drive, the library itself,
/// or a song folder inside it. Cheap: it never scans deeper than it has to.
public enum LibraryLocator {
    public enum Result: Equatable {
        /// A library with team files (`.live-set-builder`). `adjusted` is true when it isn't the folder that was picked.
        case existing(URL, adjusted: Bool)
        /// No team files anywhere nearby, but this folder looks like a library (song folders with audio).
        case fresh(URL, adjusted: Bool)
        /// Several libraries with team files were found below the picked folder.
        case several([URL])
        /// Nothing here looks like a song library.
        case nothing
    }

    public static func locate(from picked: URL, audioExtensions: [String] = ScanSettings.default.audioExtensions) -> Result {
        let picked = picked.standardizedFileURL.resolvingSymlinksInPath()
        let exts = Set(audioExtensions.map { $0.lowercased() })

        if hasTeamFolder(picked) { return .existing(picked, adjusted: false) }

        // Picked a folder inside a library (a song, or MultiTracks): walk up.
        var parent = picked.deletingLastPathComponent()
        while parent.path != "/" && parent.path != picked.path {
            if hasTeamFolder(parent) { return .existing(parent, adjusted: true) }
            let next = parent.deletingLastPathComponent()
            if next.path == parent.path { break }
            parent = next
        }

        // Picked something above the library, like the drive: look two levels down.
        let children = subfolders(picked)
        let below = children.filter(hasTeamFolder) + children.flatMap(subfolders).filter(hasTeamFolder)
        if below.count == 1 { return .existing(below[0], adjusted: true) }
        if below.count > 1 { return .several(below) }

        // No team files yet: is the picked folder a library, or is one just below it?
        // Prefer the picked folder unless a subfolder clearly holds more songs (picked the drive, not the library).
        let own = songFolderCount(picked, exts)
        let best = children.map { ($0, songFolderCount($0, exts)) }.max { $0.1 < $1.1 }
        if let (url, count) = best, count >= 2, count > own { return .fresh(url, adjusted: true) }
        if own >= 1 { return .fresh(picked, adjusted: false) }
        return .nothing
    }

    static func hasTeamFolder(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.appendingPathComponent(Library.teamFolderName).path, isDirectory: &isDir)
            && isDir.boolValue
    }

    static func subfolders(_ url: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey],
                                                        options: [.skipsHiddenFiles])) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map { $0.standardizedFileURL.resolvingSymlinksInPath() }
    }

    /// How many subfolders hold audio directly or one level down (a song folder or Song/MultiTracks).
    static func songFolderCount(_ url: URL, _ exts: Set<String>) -> Int {
        subfolders(url).filter { song in
            containsAudio(song, exts) || subfolders(song).contains { containsAudio($0, exts) }
        }.count
    }

    static func containsAudio(_ url: URL, _ exts: Set<String>) -> Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [])
            .contains { !$0.hasPrefix(".") && exts.contains(($0 as NSString).pathExtension.lowercased()) }
    }
}
