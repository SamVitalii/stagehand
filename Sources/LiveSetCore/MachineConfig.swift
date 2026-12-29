import Foundation

/// Settings that belong to one Mac: only where the song library is.
/// Stored at `~/Library/Application Support/LiveSetBuilder/config.json`.
public struct MachineConfig: Codable, Sendable, Equatable {
    public var version: Int = 1
    public var library: String?
    /// Folder the app last saved a set into.
    public var outputFolder: String?

    public init(library: String? = nil, outputFolder: String? = nil) {
        self.library = library
        self.outputFolder = outputFolder
    }

    public static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LiveSetBuilder", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    /// Returns an empty config when the file does not exist yet.
    public static func load(from url: URL = defaultURL) throws -> MachineConfig {
        guard FileManager.default.fileExists(atPath: url.path) else { return MachineConfig() }
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        return try decoder.decode(MachineConfig.self, from: Data(contentsOf: url))
    }

    public func save(to url: URL = defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}

/// Where the team's files live inside a library.
public struct TeamFolder: Sendable {
    public let url: URL
    public init(library: URL) { url = library.appendingPathComponent(Library.teamFolderName, isDirectory: true) }
    public var rules: URL { url.appendingPathComponent("rules.json") }
    /// Live only saves sets inside a project folder, so the template normally lives in `Template Project/Template.als`
    /// (what Live creates when you "Save As…" a set named "Template" here). A loose `template.als` still works.
    public var templateCandidates: [URL] {
        [url.appendingPathComponent("Template Project/Template.als"), url.appendingPathComponent("template.als")]
    }

    /// The first template that exists, or the preferred location when there is none yet.
    public var template: URL {
        templateCandidates.first { FileManager.default.fileExists(atPath: $0.path) } ?? templateCandidates[0]
    }
}
