import AppKit
import Foundation
import LiveSetCore
import UniformTypeIdentifiers

/// Everything the window shows, and the actions behind its buttons.
@MainActor
final class AppModel: ObservableObject {
    enum Setup: Equatable {
        case needsLibrary
        /// The saved library is on a drive that isn't connected; reloads by itself when a drive mounts.
        case libraryUnavailable(URL)
        case needsRules(URL)
        case needsTemplate(URL)
        case ready
    }

    enum Lineup: Hashable {
        case fullPlayback
        case named(String)
        case custom
    }

    /// One stem the rules can't place, with the user's answer.
    struct Question: Identifiable {
        enum Scope: String, CaseIterable, Identifiable {
            case rule = "Every song", file = "This file only", once = "Just this time"
            var id: String { rawValue }
        }
        let stem: Stem
        let song: String
        var outcome: Outcome?
        var scope: Scope = .rule
        var pattern: String
        var id: String { stem.relativePath }
    }

    struct BuildResult {
        let url: URL
        let report: SetBuilder.Report
        let switchedOff: [String]
    }

    @Published private(set) var setup: Setup = .needsLibrary
    @Published private(set) var libraryURL: URL?
    @Published private(set) var rules: RulesFile?
    @Published private(set) var stemSets: [StemSet] = []
    @Published var setList: [StemSet] = []
    @Published var search = ""
    @Published var lineup: Lineup = .fullPlayback
    @Published var customOff = ""
    @Published var questions: [Question] = []
    @Published var isAsking = false
    /// True when the decisions sheet was opened by Create Set, so answering it carries on building.
    @Published private(set) var buildsAfterAnswers = false
    @Published private(set) var isBuilding = false
    @Published var result: BuildResult?
    @Published var setName = "Live Set \(AppModel.dateFormatter.string(from: Date()))"
    @Published private(set) var outputFolder: URL?
    /// "Just this time" answers, kept until the library reloads.
    @Published private(set) var onceAnswers: [String: Outcome] = [:]
    @Published private(set) var infos: [URL: SongInfo] = [:]
    @Published var problem: String?
    /// An informational message (not an error), shown as an alert.
    @Published var notice: (title: String, message: String)?

    private var rulesURL: URL?

    init() {
        let config = (try? MachineConfig.load()) ?? MachineConfig()
        outputFolder = config.outputFolder.map { URL(fileURLWithPath: $0) }
        if let path = config.library { load(library: URL(fileURLWithPath: path)) }
        // When the library's drive is plugged in, carry on without making the user do anything.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, case .libraryUnavailable = self.setup else { return }
                self.reload()
            }
        }
    }

    // MARK: - Library

    var filteredSongs: [StemSet] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? stemSets : stemSets.filter { $0.displayName.localizedCaseInsensitiveContains(q) || info($0).subtitle.localizedCaseInsensitiveContains(q) }
    }

    var lineupNames: [String] { rules?.lineups.keys.sorted() ?? [] }

    func info(_ set: StemSet) -> SongInfo { infos[set.url] ?? SongInfo.parse(set) }

    /// Where a stem goes: a "just this time" answer, then the rules. Nil when nothing places it.
    func outcome(_ stem: Stem) -> Outcome? {
        onceAnswers[stem.relativePath] ?? rules?.classify(stem).outcome
    }

    func unmatchedStems(_ set: StemSet) -> [Stem] {
        guard rules?.unmatched == .ask else { return [] }
        return set.stems.filter { outcome($0) == nil }
    }

    func unmatchedCount(_ set: StemSet) -> Int { unmatchedStems(set).count }

    var unmatchedInSet: Int { setList.reduce(0) { $0 + unmatchedCount($1) } }

    /// True when the chosen lineup switches this stem off (its routing is kept).
    func isSwitchedOff(_ stem: Stem) -> Bool {
        guard let patterns = try? switchOffPatterns(), !patterns.isEmpty else { return false }
        let tokens = StemName.tokens(stem.name)
        return patterns.contains { $0.matches(tokens) }
    }

    func isSelected(_ set: StemSet) -> Bool { setList.contains(set) }

    func position(_ set: StemSet) -> Int? { setList.firstIndex(of: set) }

    func toggle(_ set: StemSet) {
        if let i = setList.firstIndex(of: set) { setList.remove(at: i) } else { setList.append(set) }
    }

    func remove(_ set: StemSet) { setList.removeAll { $0 == set } }

    func move(_ set: StemSet, by offset: Int) {
        guard let i = setList.firstIndex(of: set) else { return }
        let j = i + offset
        guard setList.indices.contains(j) else { return }
        setList.swapAt(i, j)
    }

    func chooseLibrary() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Use This Library"
        panel.message = "Choose the folder that holds one folder per song"
        guard panel.runModal() == .OK, let picked = panel.url else { return }

        // People often pick the drive or a song folder; find the real library from there.
        let library: URL
        switch LibraryLocator.locate(from: picked) {
        case .existing(let url, let adjusted):
            library = url
            if adjusted {
                notice = ("Using “\(url.lastPathComponent)”",
                          "This library's rules and template are in \(url.path), so that's the folder the app will use.")
            }
        case .fresh(let url, let adjusted):
            library = url
            if adjusted {
                notice = ("Using “\(url.lastPathComponent)”",
                          "The song folders are in \(url.path), so that's the folder the app will use.")
            }
        case .several(let urls):
            guard let choice = chooseAmong(urls) else { return }
            library = choice
        case .nothing:
            problem = "No song folders were found in \(picked.path). Choose the folder that holds one folder per song, with the stems inside."
            return
        }

        var config = (try? MachineConfig.load()) ?? MachineConfig()
        config.library = library.path
        do { try config.save() } catch { problem = "Could not save the library location: \(error.localizedDescription)" }
        setList = []
        load(library: library)
    }

    private func chooseAmong(_ urls: [URL]) -> URL? {
        let alert = NSAlert()
        alert.messageText = "Several song libraries found"
        alert.informativeText = "Which one should the app use?"
        let shown = Array(urls.prefix(3))
        for url in shown { alert.addButton(withTitle: url.lastPathComponent) }
        alert.addButton(withTitle: "Cancel")
        let index = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return index < shown.count ? shown[index] : nil
    }

    // MARK: - Template

    /// Installs the built-in starter template, then explains the one thing left to set up.
    func installStarterTemplate() {
        guard let libraryURL else { return }
        let team = TeamFolder(library: libraryURL)
        do {
            try StarterTemplate.install(into: team)
        } catch {
            problem = "Could not add the starter template: \(Self.describe(error))"
            return
        }
        reload()
        let alert = NSAlert()
        alert.messageText = "Starter template added"
        alert.informativeText = "Drums, Bass, Guitars and Keys go to Main. Guide and Click don't play anywhere yet, so the click can't reach the audience by mistake: open the template in Live, set their outputs to your in-ear or monitor channels, and save."
        alert.addButton(withTitle: "Open Template in Live")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn { openTemplateInLive() }
    }

    /// Copies a configured set the user already has into the team folder as the template.
    func useExistingSetAsTemplate() {
        guard let libraryURL, let rules else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "als") ?? .data]
        panel.prompt = "Use as Template"
        panel.message = "Choose a Live set configured the way you play, with at least one song in it"
        guard panel.runModal() == .OK, let source = panel.url else { return }

        // Make sure the tool can work with it before copying.
        do {
            _ = try SetBuilder(template: source).build([], rules: rules, outputURL: source)
        } catch {
            problem = "This set can't be used as a template: \(Self.describe(error))"
            return
        }
        let target = TeamFolder(library: libraryURL).url.appendingPathComponent("Template Project/Template.als")
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
            try FileManager.default.copyItem(at: source, to: target)
        } catch {
            problem = "Could not copy the set: \(error.localizedDescription)"
            return
        }
        reload()
    }

    func openTemplateInLive() {
        guard let libraryURL else { return }
        let url = TeamFolder(library: libraryURL).template
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.open(url)
    }

    func reload() {
        if let libraryURL { load(library: libraryURL) }
    }

    /// Writes the default rules.json into the library (only offered when it's missing).
    func createDefaultRules() {
        guard let libraryURL else { return }
        let team = TeamFolder(library: libraryURL)
        do {
            try FileManager.default.createDirectory(at: team.url, withIntermediateDirectories: true)
            try Data(DefaultRules.json.utf8).write(to: team.rules, options: .withoutOverwriting)
        } catch {
            problem = "Could not create rules.json: \(error.localizedDescription)"
        }
        reload()
    }

    func revealTeamFolder() {
        guard let libraryURL else { return }
        let url = TeamFolder(library: libraryURL).url
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func load(library url: URL) {
        libraryURL = url
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            setup = .libraryUnavailable(url)
            return
        }
        let team = TeamFolder(library: url)
        guard FileManager.default.fileExists(atPath: team.rules.path) else {
            // A saved setting may point at the drive or a song folder; switch to the library found from there.
            if case .existing(let found, true) = LibraryLocator.locate(from: url) {
                var config = (try? MachineConfig.load()) ?? MachineConfig()
                config.library = found.path
                try? config.save()
                notice = ("Using “\(found.lastPathComponent)”", "This library's rules and template are in \(found.path), so that's the folder the app will use.")
                load(library: found)
                return
            }
            setup = .needsRules(team.rules)
            return
        }
        do {
            let rules = try RulesFile.load(from: team.rules)
            let scan = try Library.scan(url, settings: rules.scan)
            self.rules = rules
            self.rulesURL = team.rules
            self.stemSets = scan.stemSets
            self.infos = Dictionary(scan.stemSets.map { ($0.url, SongInfo.parse($0)) }, uniquingKeysWith: { a, _ in a })
            // Keep the set list, dropping songs that no longer exist.
            setList = setList.compactMap { old in scan.stemSets.first { $0.url == old.url } }
            setup = FileManager.default.fileExists(atPath: team.template.path) ? .ready : .needsTemplate(team.template)
        } catch {
            setup = .needsLibrary
            problem = Self.describe(error)
        }
    }

    // MARK: - Creating a set

    func moveSongs(from source: IndexSet, to destination: Int) {
        setList.move(fromOffsets: source, toOffset: destination)
    }

    var trimmedSetName: String {
        setName.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    }

    var outputURL: URL? {
        guard let outputFolder, !trimmedSetName.isEmpty else { return nil }
        return outputFolder.appendingPathComponent("\(trimmedSetName) Project").appendingPathComponent("\(trimmedSetName).als")
    }

    var canCreate: Bool { !setList.isEmpty && !isBuilding && !trimmedSetName.isEmpty }

    /// Builds the set, first asking about stems no rule places.
    func createSet() {
        guard canCreate, askWhereToSave(), let output = outputURL else { return }
        if FileManager.default.fileExists(atPath: output.path) {
            let alert = NSAlert()
            alert.messageText = "“\(trimmedSetName)” already exists"
            alert.informativeText = "Replace the set in \(output.deletingLastPathComponent().path)?"
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        let unmatched = setList.flatMap(unmatchedStems)
        if unmatched.isEmpty {
            build(to: output)
        } else {
            ask(about: unmatched, thenBuild: true)
        }
    }

    /// Save dialog with the set name and last folder filled in; remembers both.
    private func askWhereToSave() -> Bool {
        let panel = NSSavePanel()
        panel.title = "Create Live Set"
        panel.prompt = "Create"
        panel.message = "Live keeps every set in a project folder, so this creates “<name> Project” here."
        panel.nameFieldStringValue = trimmedSetName
        panel.canCreateDirectories = true
        panel.directoryURL = outputFolder ?? FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let picked = panel.url else { return false }

        // Folders like /Users or the top of the system disk aren't writable; say so before building, and let the user pick again.
        let parent = picked.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            let alert = NSAlert()
            alert.messageText = "You can't save in “\(parent.lastPathComponent)”"
            alert.informativeText = "macOS doesn't allow saving in that folder. Choose one of your own folders, such as Music, Documents or Desktop, or a folder on your drive."
            alert.addButton(withTitle: "Choose Another Folder")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return false }
            return askWhereToSave()
        }

        setName = picked.lastPathComponent.replacingOccurrences(of: ".als", with: "", options: [.caseInsensitive, .anchored, .backwards])
        let folder = picked.deletingLastPathComponent()
        outputFolder = folder
        var config = (try? MachineConfig.load()) ?? MachineConfig()
        config.outputFolder = folder.path
        try? config.save()
        return !trimmedSetName.isEmpty
    }

    /// Opens the decisions sheet for one song without building.
    func decide(_ set: StemSet) {
        let unmatched = unmatchedStems(set)
        guard !unmatched.isEmpty else { return }
        ask(about: unmatched, thenBuild: false)
    }

    private func ask(about stems: [Stem], thenBuild: Bool) {
        questions = stems.map { stem in
            let set = setList.first { $0.stems.contains(stem) } ?? stemSets.first { $0.stems.contains(stem) }
            return Question(stem: stem, song: set.map { info($0).title } ?? "", pattern: StemName.key(stem.name))
        }
        buildsAfterAnswers = thenBuild
        isAsking = true
    }

    var canAnswerAll: Bool { questions.allSatisfy { $0.outcome != nil } }

    /// Saves the answers that should be remembered, then builds if Create Set opened the sheet.
    func answerQuestions() {
        guard var rules, let rulesURL else { return }
        do {
            for q in questions {
                guard let outcome = q.outcome else { continue }
                switch q.scope {
                case .rule:
                    // An earlier answer in this batch may already cover this name.
                    if rules.classify(q.stem) == .unmatched { try rules.addRule(pattern: q.pattern, outcome: outcome) }
                case .file: rules.overrides[q.stem.relativePath] = outcome
                case .once: onceAnswers[q.stem.relativePath] = outcome
                }
            }
            try rules.save(to: rulesURL)
        } catch {
            problem = "Could not save your answers: \(Self.describe(error))"
            return
        }
        self.rules = rules
        isAsking = false
        if buildsAfterAnswers, let output = outputURL { build(to: output) }
    }

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save Sets Here"
        panel.message = "New sets go in this folder, each in its own “<name> Project” folder"
        panel.directoryURL = outputFolder ?? FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        outputFolder = url
        var config = (try? MachineConfig.load()) ?? MachineConfig()
        config.outputFolder = url.path
        try? config.save()
    }

    private func switchOffPatterns() throws -> [LiveSetCore.Pattern] {
        switch lineup {
        case .fullPlayback: return []
        case .named(let name): return rules?.lineups[name] ?? []
        case .custom:
            return try customOff.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }.map { try LiveSetCore.Pattern($0) }
        }
    }

    private func build(to output: URL) {
        let once = onceAnswers
        guard let rules, let libraryURL else { return }
        let patterns: [LiveSetCore.Pattern]
        do { patterns = try switchOffPatterns() } catch { problem = "Lineup: \(error)"; return }
        let sets = setList
        let template = TeamFolder(library: libraryURL).template
        isBuilding = true
        result = nil

        Task {
            do {
                let built = try await Task.detached(priority: .userInitiated) { () throws -> BuildResult in
                    let songs = try Planner.plan(sets, rules: rules, switchOff: patterns) { once[$0.relativePath] }
                    let (als, report) = try SetBuilder(template: template).build(songs, rules: rules, outputURL: output)
                    try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try als.write(to: output, options: .atomic)
                    let off = songs.flatMap(\.stems).filter { !$0.active && $0.outcome != .off }.map(\.stem.name)
                    return BuildResult(url: output, report: report, switchedOff: Array(Set(off)).sorted())
                }.value
                result = built
            } catch {
                problem = "The set wasn't created. \(Self.describe(error))"
            }
            isBuilding = false
        }
    }

    // MARK: - After building

    func openInLive() {
        guard let url = result?.url else { return }
        NSWorkspace.shared.open(url)
    }

    func revealResult() {
        guard let url = result?.url else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// macOS file errors already have a readable message; the tool's own errors describe themselves.
    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        if [NSCocoaErrorDomain, NSPOSIXErrorDomain].contains(ns.domain) { return ns.localizedDescription }
        return "\(error)"
    }

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd-MM-yyyy"
        return f
    }()
}
