import Foundation
import LiveSetCore

let usage = """
als-gen – build Ableton Live performance sets from stem folders

USAGE
  als-gen config show
  als-gen config set-library <path>
  als-gen init   [--library <path>]                 write default rules.json into the library's .live-set-builder folder
  als-gen list                                        numbered list of selectable songs (stem sets)
  als-gen check  [--ask]                              classify every stem; with --ask, decide the unmatched ones
  als-gen build  [options] <song> [<song> …]          write a performance set; songs by number from `list` or by name
  als-gen build  [options] --all                      write a set with every song (the fallback project)

OPTIONS
  --library <path>     song library; defaults to the path in config.json
  --rules <file>       rules file; defaults to <library>/.live-set-builder/rules.json
  --template <file>    template set; defaults to <library>/.live-set-builder/Template Project/Template.als
  --out <file.als>     where to write; defaults to "./Live Set <date> Project/Live Set <date>.als"
  --unmatched <mode>   ask | off | skip, overriding rules.json for this run
  --gap <bars>         empty bars between songs in the Arrangement (default 8)
  --off <patterns>     switch off stems a live player covers, e.g. --off "drum*,piano*,organ*"
                       (routing is kept, so switching a track on in Live restores it)
  --lineup <name>      switch off the stems listed under "lineups" in rules.json
  --force              overwrite an existing output file
"""

struct CLIError: Error, CustomStringConvertible { let description: String }

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

let booleanFlags: Set<String> = ["ask", "all", "force"]

/// Splits `--name value` options and `--flag` switches from positional arguments.
func parse(_ args: ArraySlice<String>) throws -> (positional: [String], options: [String: String]) {
    var positional: [String] = [], options: [String: String] = [:]
    var it = args.makeIterator()
    while let arg = it.next() {
        if arg.hasPrefix("--"), booleanFlags.contains(String(arg.dropFirst(2))) {
            options[String(arg.dropFirst(2))] = "true"
        } else if arg.hasPrefix("--") {
            guard let value = it.next() else { throw CLIError(description: "\(arg) needs a value") }
            options[String(arg.dropFirst(2))] = value
        } else {
            positional.append(arg)
        }
    }
    return (positional, options)
}

func expand(_ path: String) -> URL {
    URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
}

func resolveLibrary(_ options: [String: String]) throws -> URL {
    if let path = options["library"] { return expand(path) }
    if let path = try MachineConfig.load().library { return expand(path) }
    throw CLIError(description: "no library set. Run `als-gen config set-library <path>` or pass --library <path>")
}

func resolveRules(_ options: [String: String], library: URL) throws -> (RulesFile, URL) {
    let url = options["rules"].map(expand) ?? TeamFolder(library: library).rules
    guard FileManager.default.fileExists(atPath: url.path) else {
        throw CLIError(description: "no rules file at \(url.path). Run `als-gen init` or pass --rules <file>")
    }
    return (try RulesFile.load(from: url), url)
}

func requireDirectory(_ url: URL) throws {
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
        throw CLIError(description: "library folder not found: \(url.path)")
    }
}

// MARK: - Commands

func configCommand(_ positional: [String]) throws {
    switch positional.first {
    case "show":
        let config = try MachineConfig.load()
        print("config:  \(MachineConfig.defaultURL.path)")
        print("library: \(config.library ?? "(not set)")")
    case "set-library":
        guard positional.count == 2 else { throw CLIError(description: "usage: als-gen config set-library <path>") }
        let url = expand(positional[1])
        try requireDirectory(url)
        var config = try MachineConfig.load()
        config.library = url.path
        try config.save()
        print("library set to \(url.path)")
    default:
        throw CLIError(description: "usage: als-gen config show | set-library <path>")
    }
}

func initCommand(_ options: [String: String]) throws {
    let library = try resolveLibrary(options)
    try requireDirectory(library)
    let team = TeamFolder(library: library)
    guard !FileManager.default.fileExists(atPath: team.rules.path) else {
        throw CLIError(description: "\(team.rules.path) already exists; not overwriting it")
    }
    _ = try RulesFile.decode(Data(DefaultRules.json.utf8))  // never write a file the tool itself can't read
    try FileManager.default.createDirectory(at: team.url, withIntermediateDirectories: true)
    try Data(DefaultRules.json.utf8).write(to: team.rules, options: .withoutOverwriting)
    print("wrote \(team.rules.path)")
    print("next: in Live, Save As… a configured set named \"Template\" into \(team.url.path)")
}

func listCommand(_ options: [String: String]) throws {
    let library = try resolveLibrary(options)
    try requireDirectory(library)
    let settings = (try? resolveRules(options, library: library).0.scan) ?? .default
    let scan = try Library.scan(library, settings: settings)
    for (i, set) in scan.stemSets.enumerated() {
        print("\(String(i + 1).leftPad(3))  \(set.displayName)  (\(set.stems.count) stems)")
    }
    print("\n\(scan.stemSets.count) songs")
}

func checkCommand(_ options: [String: String]) throws -> Int32 {
    let library = try resolveLibrary(options)
    try requireDirectory(library)
    var (rules, rulesURL) = try resolveRules(options, library: library)
    let scan = try Library.scan(library, settings: rules.scan)

    if options["ask"] != nil {
        let resolver = Resolver(rules: rules, rulesURL: rulesURL)
        do {
            for set in scan.stemSets { for stem in set.stems { _ = try resolver.outcome(for: stem) } }
        } catch is Resolver.Quit {
            print("\nstopped; answers so far are saved")
        }
        rules = resolver.rules
        print("\nanswered \(resolver.answered) question(s)\n")
    }

    var counts: [String: Int] = [:]
    var unmatched: [String: [Stem]] = [:]   // normalized name → stems
    var duplicateWarnings: [String] = []
    for set in scan.stemSets {
        var seen: [String: Int] = [:]
        for stem in set.stems {
            seen[stem.name.lowercased(), default: 0] += 1
            switch rules.classify(stem) {
            case .unmatched: unmatched[StemName.key(stem.name), default: []].append(stem)
            case let c: counts[c.outcome!.description, default: 0] += 1
            }
        }
        for (name, n) in seen where n > 1 {
            duplicateWarnings.append("\(set.displayName): \"\(name)\" appears \(n) times (different file types?)")
        }
    }

    let total = scan.stemSets.reduce(0) { $0 + $1.stems.count }
    print("Library: \(library.path)")
    print("Rules:   \(rulesURL.path)")
    print("Songs:   \(scan.stemSets.count)")
    if !scan.foldersWithoutAudio.isEmpty {
        print("Folders without audio (not songs): \(scan.foldersWithoutAudio.joined(separator: ", "))")
    }
    print("Stems:   \(total)")
    for key in rules.returns + ["off", "skip"] where counts[key] != nil {
        print("  \(key.padding(toLength: 10, withPad: " ", startingAt: 0)) \(counts[key]!)")
    }
    let unmatchedCount = unmatched.values.reduce(0) { $0 + $1.count }
    print("  \("unmatched".padding(toLength: 10, withPad: " ", startingAt: 0)) \(unmatchedCount)")

    if !duplicateWarnings.isEmpty {
        print("\nPossible duplicate stems:")
        duplicateWarnings.sorted().forEach { print("  \($0)") }
    }
    if !unmatched.isEmpty {
        print("\nUnmatched names (\(unmatched.count)):")
        for (name, stems) in unmatched.sorted(by: { ($0.value.count, $1.key) > ($1.value.count, $0.key) }) {
            print("  \"\(name)\"  ×\(stems.count)")
            for stem in stems.prefix(3) { print("      \(stem.relativePath)") }
            if stems.count > 3 { print("      … and \(stems.count - 3) more") }
        }
    }
    return unmatched.isEmpty ? 0 : 2
}

func buildCommand(_ positional: [String], _ options: [String: String]) throws {
    let library = try resolveLibrary(options)
    try requireDirectory(library)
    var (rules, rulesURL) = try resolveRules(options, library: library)
    if let mode = options["unmatched"] {
        guard let policy = UnmatchedPolicy(rawValue: mode) else { throw CLIError(description: "--unmatched must be ask, off or skip") }
        rules.unmatched = policy
    }
    let scan = try Library.scan(library, settings: rules.scan)

    let chosen: [StemSet]
    if options["all"] != nil {
        guard positional.isEmpty else { throw CLIError(description: "use either --all or song names, not both") }
        chosen = scan.stemSets
    } else {
        guard !positional.isEmpty else { throw CLIError(description: "name the songs to include (see `als-gen list`), or pass --all") }
        chosen = try positional.map { try pickSong($0, from: scan.stemSets) }
    }

    let templateURL = options["template"].map(expand) ?? TeamFolder(library: library).template
    guard FileManager.default.fileExists(atPath: templateURL.path) else {
        throw CLIError(description: "no template found. Save a configured set in Live as \"Template\" inside \(TeamFolder(library: library).url.path) (Live creates \"Template Project/Template.als\"), or pass --template <file>")
    }
    let outURL = try outputURL(options["out"])
    if FileManager.default.fileExists(atPath: outURL.path), options["force"] == nil {
        throw CLIError(description: "\(outURL.path) already exists; pass --force to overwrite it")
    }

    var switchOff: [Pattern] = []
    if let name = options["lineup"] {
        guard let patterns = rules.lineups[name] else {
            let known = rules.lineups.keys.sorted()
            throw CLIError(description: "no lineup \"\(name)\" in rules.json" + (known.isEmpty ? "" : " (lineups: \(known.joined(separator: ", ")))"))
        }
        switchOff += patterns
    }
    if let list = options["off"] {
        do {
            switchOff += try list.split(separator: ",").map { try Pattern(String($0)) }
        } catch {
            throw CLIError(description: "--off: \(error)")
        }
    }

    let interactive = isatty(fileno(stdin)) != 0
    let resolver = Resolver(rules: rules, rulesURL: rulesURL)
    let songs: [PlannedSong]
    do {
        songs = try Planner.plan(chosen, rules: rules, switchOff: switchOff) { stem in
            interactive ? try resolver.outcome(for: stem) : nil
        }
    } catch is Resolver.Quit {
        throw CLIError(description: "stopped; nothing was written (answers so far are saved)")
    }

    var builderOptions = SetBuilder.Options()
    if let gap = options["gap"] {
        guard let bars = Int(gap), bars >= 0 else { throw CLIError(description: "--gap must be a whole number of bars") }
        builderOptions.gapBars = bars
    }
    let builder = try SetBuilder(template: templateURL, options: builderOptions)
    let (als, report) = try builder.build(songs, rules: rules, outputURL: outURL)

    try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try als.write(to: outURL, options: .atomic)

    print("Wrote \(outURL.path)")
    print("\(report.songs.count) song(s), \(report.trackCount) stem tracks:")
    let lineupOff = songs.flatMap(\.stems).filter { !$0.active && $0.outcome != .off }
    if !switchOff.isEmpty {
        print("switched off for this lineup (\(switchOff.map(\.description).joined(separator: ", "))): "
              + (lineupOff.isEmpty ? "nothing matched" : lineupOff.map { $0.stem.name }.uniqued().joined(separator: ", ")))
    }
    for (i, song) in report.songs.enumerated() {
        let key = i < 10 ? "key \(i == 9 ? 0 : i + 1)" : "no key"
        print("  \(String(i + 1).leftPad(2)). \(song.name)  – \(song.tracks) tracks, scene \(i + 1) (\(key)), bar \(song.startBar)")
    }
}

/// A song by its number in `list`, its exact name, or a unique part of its name.
func pickSong(_ query: String, from sets: [StemSet]) throws -> StemSet {
    if let n = Int(query) {
        guard (1...sets.count).contains(n) else { throw CLIError(description: "song number \(n) is out of range (1–\(sets.count))") }
        return sets[n - 1]
    }
    if let exact = sets.first(where: { $0.displayName.caseInsensitiveCompare(query) == .orderedSame }) { return exact }
    let matches = sets.filter { $0.displayName.localizedCaseInsensitiveContains(query) }
    switch matches.count {
    case 1: return matches[0]
    case 0: throw CLIError(description: "no song matches \"\(query)\" (see `als-gen list`)")
    default:
        throw CLIError(description: "\"\(query)\" matches several songs; use the number or a longer name:\n"
            + matches.map { "  \(sets.firstIndex(of: $0)! + 1)  \($0.displayName)" }.joined(separator: "\n"))
    }
}

func outputURL(_ option: String?) throws -> URL {
    if let option {
        let url = expand(option)
        guard url.pathExtension.lowercased() == "als" else { throw CLIError(description: "--out must end in .als") }
        return url
    }
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    let name = "Live Set \(formatter.string(from: Date()))"
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("\(name) Project").appendingPathComponent("\(name).als")
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] { var seen = Set<Element>(); return filter { seen.insert($0).inserted } }
}

extension String {
    func leftPad(_ width: Int) -> String { count >= width ? self : String(repeating: " ", count: width - count) + self }
}

// MARK: - Entry point

let args = CommandLine.arguments.dropFirst()
guard let command = args.first, !["-h", "--help", "help"].contains(command) else {
    print(usage)
    exit(args.isEmpty ? 1 : 0)
}

do {
    let (positional, options) = try parse(args.dropFirst())
    switch command {
    case "config": try configCommand(positional)
    case "init": try initCommand(options)
    case "list": try listCommand(options)
    case "check": exit(try checkCommand(options))
    case "build": try buildCommand(positional, options)
    default: fail("unknown command \"\(command)\"\n\n\(usage)")
    }
} catch {
    fail("\(error)")
}
