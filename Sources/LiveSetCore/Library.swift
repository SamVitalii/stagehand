import Foundation

/// One audio file inside a stem set.
public struct Stem: Sendable, Hashable {
    public let url: URL
    /// Path relative to the library root, used as the key for overrides.
    public let relativePath: String
    /// File name without extension, such as `Keys 2`.
    public var name: String { url.deletingPathExtension().lastPathComponent }
}

/// A folder that directly contains audio files: one selectable song version.
public struct StemSet: Sendable, Hashable {
    /// Top-level folder name, such as `Marvelous - Bethel - MT - A - 68bpm`.
    public let song: String
    /// Path inside the song folder, empty when the stems sit directly in it (`MultiTracks Short`).
    public let subpath: String
    public let url: URL
    public let stems: [Stem]
    /// True when the song folder holds more than one stem set, so the subpath is needed to tell them apart.
    public let hasSiblings: Bool

    public var displayName: String {
        hasSiblings && !subpath.isEmpty ? "\(song) / \(subpath)" : song
    }
}

public struct LibraryScan: Sendable {
    public let root: URL
    public let stemSets: [StemSet]
    /// Top-level folders with no audio in them (other projects, software, etc.).
    public let foldersWithoutAudio: [String]
}

public enum Library {
    public static let teamFolderName = ".live-set-builder"

    public static func scan(_ root: URL, settings: ScanSettings) throws -> LibraryScan {
        let fm = FileManager.default
        let root = root.standardizedFileURL
        let extensions = Set(settings.audioExtensions.map { $0.lowercased() })
        let songFolders = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                     options: [.skipsHiddenFiles])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }

        var stemSets: [StemSet] = []
        var empty: [String] = []
        for folder in songFolders {
            let song = folder.lastPathComponent
            var byDirectory: [String: [URL]] = [:]
            let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
                                           options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while let url = enumerator?.nextObject() as? URL {
                let inside = relative(url, to: folder)
                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                if isDir {
                    if isIgnored(inside, settings.ignore) { enumerator?.skipDescendants() }
                    continue
                }
                guard extensions.contains(url.pathExtension.lowercased()) else { continue }
                let dir = (inside as NSString).deletingLastPathComponent
                byDirectory[dir, default: []].append(url)
            }
            if byDirectory.isEmpty { empty.append(song); continue }
            for (dir, files) in byDirectory.sorted(by: { $0.key.localizedStandardCompare($1.key) == .orderedAscending }) {
                let stems = files
                    .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                    .map { Stem(url: $0, relativePath: relative($0, to: root)) }
                stemSets.append(StemSet(song: song, subpath: dir, url: dir.isEmpty ? folder : folder.appendingPathComponent(dir),
                                        stems: stems, hasSiblings: byDirectory.count > 1))
            }
        }
        return LibraryScan(root: root, stemSets: stemSets, foldersWithoutAudio: empty)
    }

    /// A folder is ignored when its own name, or the end of its path, equals an ignore entry (case-insensitive).
    static func isIgnored(_ relativeDir: String, _ ignore: [String]) -> Bool {
        let path = "/" + relativeDir.lowercased()
        return ignore.contains { entry in path.hasSuffix("/" + entry.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))) }
    }

    static func relative(_ url: URL, to base: URL) -> String {
        let p = url.standardizedFileURL.path, b = base.standardizedFileURL.path
        return p.hasPrefix(b + "/") ? String(p.dropFirst(b.count + 1)) : p
    }
}
