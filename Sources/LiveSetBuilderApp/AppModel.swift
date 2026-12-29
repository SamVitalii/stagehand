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
    @Published private(set) var isBuilding = false
    @Published var result: BuildResult?
    @Published var problem: String?
    /// An informational message (not an error), shown as an alert.
    @Published var notice: (title: String, message: String)?

    private var rulesURL: URL?
    private var pendingOutput: URL?

    init() {
        let config = (try? MachineConfig.load()) ?? MachineConfig()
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
        return q.isEmpty ? stemSets : stemSets.filter { $0.displayName.localizedCaseInsensitiveContains(q) }
    }

    var lineupNames: [String] { rules?.lineups.keys.sorted() ?? [] }

    func unmatchedCount(_ set: StemSet) -> Int {
        guard let rules else { return 0 }
        return set.stems.filter { rules.classify($0) == .unmatched }.count
    }

    func isSelected(_ set: StemSet) -> Bool { setList.contains(set) }

    func toggle(_ set: StemSet) {
        if let i = setList.firstIndex(of: set) { setList.remove(at: i) } else { setList.append(set) }
        result = nil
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
            problem = "Could not add the starter template: \(error)"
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
            problem = "This set can't be used as a template: \(error)"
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
            // Keep the set list, dropping songs that no longer exist.
            setList = setList.compactMap { old in scan.stemSets.first { $0.url == old.url } }
            setup = FileManager.default.fileExists(atPath: team.template.path) ? .ready : .needsTemplate(team.template)
        } catch {
            setup = .needsLibrary
            problem = "\(error)"
        }
    }

    // MARK: - Creating a set

    func moveSongs(from source: IndexSet, to destination: Int) {
        setList.move(fromOffsets: source, toOffset: destination)
    }

    /// Asks where to save, asks about unmatched stems if needed, then builds.
    func createSet() {
        guard rules != nil, !setList.isEmpty else { return }
        guard let output = askForOutput() else { return }
        pendingOutput = output
        let unmatched = rules!.unmatched == .ask ? rules!.unmatchedStems(in: setList) : []
        if unmatched.isEmpty {
            build(to: output, once: [:])
        } else {
            questions = unmatched.map { stem in
                Question(stem: stem, song: setList.first { $0.stems.contains(stem) }?.displayName ?? "",
                         pattern: StemName.key(stem.name))
            }
            isAsking = true
        }
    }

    var canAnswerAll: Bool { questions.allSatisfy { $0.outcome != nil } }

    /// Saves the answers that should be remembered, then builds with all of them.
    func answerQuestions() {
        guard var rules, let rulesURL, let output = pendingOutput else { return }
        var once: [String: Outcome] = [:]
        do {
            for q in questions {
                guard let outcome = q.outcome else { continue }
                switch q.scope {
                case .rule:
                    // An earlier answer in this batch may already cover this name.
                    if rules.classify(q.stem) == .unmatched { try rules.addRule(pattern: q.pattern, outcome: outcome) }
                case .file: rules.overrides[q.stem.relativePath] = outcome
                case .once: once[q.stem.relativePath] = outcome
                }
            }
            try rules.save(to: rulesURL)
        } catch {
            problem = "Could not save your answers: \(error)"
            return
        }
        self.rules = rules
        isAsking = false
        build(to: output, once: once)
    }

    private func askForOutput() -> URL? {
        let panel = NSSavePanel()
        panel.title = "Create Live Set"
        panel.prompt = "Create"
        panel.message = "Live keeps every set in a project folder, so this creates \"<name> Project\" here."
        panel.nameFieldStringValue = "Live Set \(Self.dateFormatter.string(from: Date()))"
        let config = (try? MachineConfig.load()) ?? MachineConfig()
        panel.directoryURL = config.outputFolder.map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let picked = panel.url else { return nil }

        let name = picked.deletingPathExtension().lastPathComponent
        let folder = picked.deletingLastPathComponent()
        let output = folder.appendingPathComponent("\(name) Project").appendingPathComponent("\(name).als")
        if FileManager.default.fileExists(atPath: output.path) {
            let alert = NSAlert()
            alert.messageText = "\"\(name)\" already exists"
            alert.informativeText = "Replace the set in \(output.deletingLastPathComponent().path)?"
            alert.addButton(withTitle: "Replace")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        }
        var updated = config
        updated.outputFolder = folder.path
        try? updated.save()
        return output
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

    private func build(to output: URL, once: [String: Outcome]) {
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
                problem = "\(error)"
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

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}
