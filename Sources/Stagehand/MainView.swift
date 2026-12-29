import LiveSetCore
import SwiftUI

struct MainView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                LibraryPanel()
                    .frame(width: min(max(geo.size.width / 3, 300), 400))
                    .background(Theme.sidebar.ignoresSafeArea())
                // Full height, title bar included, so it reads as a divider and not a stray line.
                Rectangle().fill(Color.black.opacity(0.35)).frame(width: 1)
                    .padding(.bottom, Theme.footerHeight) // stops at the footer, whose top line runs across
                    .ignoresSafeArea(edges: .top)
                SetStage()
                    .frame(maxWidth: .infinity)
                    .background(Theme.background.ignoresSafeArea())
            }
        }
        // Content starts at the very top: the traffic lights share the first row with the headers.
        .ignoresSafeArea(edges: .top)
        .sheet(isPresented: $model.isAsking) { QuestionsSheet().themedFocus() }
        .sheet(isPresented: Binding(get: { model.result != nil }, set: { if !$0 { model.result = nil } })) {
            if let result = model.result { ResultSheet(result: result).themedFocus() }
        }
        .overlay { if model.isBuilding { BuildingOverlay() } }
    }
}

// MARK: - Library (left third)

struct LibraryPanel: View {
    @EnvironmentObject private var model: AppModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Shares the row with the traffic lights, which sit in the first ~76 pt.
            HStack(alignment: .firstTextBaseline) {
                Text("Library")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Text("\(model.stemSets.count) songs")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.tertiary)
            }
            .padding(.leading, Theme.trafficLightsWidth)
            .padding(.trailing, 18)
            .frame(height: Theme.titleRowHeight)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.tertiary)
                TextField("Search songs or artists", text: $model.search)
                    .textFieldStyle(.plain)
                    .foregroundStyle(Theme.text)
                    .focused($searchFocused)
                if !model.search.isEmpty {
                    Button { model.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.tertiary)
                }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous).fill(Theme.background.opacity(0.7)))
            .overlay(RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous)
                .stroke(searchFocused ? Theme.accent.opacity(0.6) : Theme.line.opacity(0.5), lineWidth: 1))
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 8)

            ScrollView {
                OverlayScrollers()
                LazyVStack(spacing: 2) {
                    ForEach(model.filteredSongs, id: \.url) { SongRow(song: $0) }
                    if model.filteredSongs.isEmpty {
                        Text("No songs match “\(model.search)”")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.tertiary)
                            .padding(.top, 30)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }

            LibraryFooter()
        }
        .background(Button("") { searchFocused = true }.keyboardShortcut("f").opacity(0))
    }
}

struct SongRow: View {
    @EnvironmentObject private var model: AppModel
    let song: StemSet
    @State private var hovering = false

    var body: some View {
        let info = model.info(song)
        let position = model.position(song)
        let unmatched = model.unmatchedCount(song)

        Button { withAnimation(.snappy(duration: 0.2)) { model.toggle(song) } } label: {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .strokeBorder(position == nil ? Theme.line : Theme.accent, lineWidth: 1.5)
                        .background(Circle().fill(position == nil ? .clear : Theme.accent))
                    if let position {
                        Text("\(position + 1)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.background)
                    } else if hovering {
                        Image(systemName: "plus").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondary)
                    }
                }
                .frame(width: 20, height: 20)

                VStack(alignment: .leading, spacing: 2) {
                    Text(info.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if !info.subtitle.isEmpty {
                        Text(info.subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.tertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if unmatched > 0 {
                    Circle().fill(Theme.warning).frame(width: 7, height: 7)
                        .help("\(unmatched) stem\(unmatched == 1 ? "" : "s") no rule places yet")
                }
                if let key = info.key {
                    Text(key)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.secondary)
                        .frame(minWidth: 26)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous)
                    .fill(position != nil ? Theme.accent.opacity(0.10) : (hovering ? Theme.surface : .clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovering = $0 }
        .help(song.displayName)
    }
}

struct LibraryFooter: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "externaldrive.fill").foregroundStyle(Theme.tertiary)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.libraryURL?.lastPathComponent ?? "")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text)
                Text(model.libraryURL?.deletingLastPathComponent().path ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
                    .truncationMode(.middle)
            }
            .lineLimit(1)
            Spacer()
            Menu {
                Button("Reload Library") { model.reload() }
                Button("Choose Another Library…") { model.chooseLibrary() }
                Divider()
                Button("Open Template in Live") { model.openTemplateInLive() }
                Button("Show Rules and Template in Finder") { model.revealTeamFolder() }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 18)
        .footerBand()
    }
}

// MARK: - The set (right two thirds)

struct SetStage: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SetHeader()
                .padding(.horizontal, 32)
                .padding(.top, 19)

            LineupBar()
                .padding(.horizontal, 32)
                .padding(.top, 18)

            if model.setList.isEmpty {
                EmptySetView()
            } else {
                SetListView()
            }

            ActionBar()
        }
    }
}

struct SetHeader: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("NEW SET")
                .font(.system(size: 11, weight: .bold))
                .tracking(1.4)
                .foregroundStyle(Theme.accent)
            TextField("Set name", text: $model.setName)
                .textFieldStyle(.plain)
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.text)
                .help("Click to rename the set")
        }
    }
}

/// Who's playing live: the chosen musicians' stems stay in the set but start switched off.
struct LineupBar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Playing live")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .padding(.trailing, 4)
                chip("Full Playback*", .fullPlayback)
                ForEach(model.lineupNames, id: \.self) { chip(label(for: $0), .named($0)) }
                chip("Custom", .custom)
            }
            if model.lineup == .custom {
                HStack(spacing: 8) {
                    TextField("Stems to switch off, e.g. drum*, piano*", text: $model.customOff)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous).fill(Theme.surface))
                        .frame(maxWidth: 360)
                    Text("Matched like the rules")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiary)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.snappy(duration: 0.2), value: model.lineup)
    }

    /// "live drums and keys" → "Drums and Keys".
    func label(for name: String) -> String {
        var text = name
        if text.lowercased().hasPrefix("live ") { text = String(text.dropFirst(5)) }
        let small: Set<String> = ["and", "or", "of", "the", "with"]
        return text.split(separator: " ").enumerated().map { i, word in
            i > 0 && small.contains(word.lowercased()) ? word.lowercased() : word.prefix(1).uppercased() + word.dropFirst()
        }.joined(separator: " ")
    }

    func chip(_ title: String, _ value: AppModel.Lineup) -> some View {
        let selected = model.lineup == value
        return Button { model.lineup = value } label: {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Theme.background : Theme.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(selected ? Theme.text : Theme.surface))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(hint(value))
    }

    func hint(_ value: AppModel.Lineup) -> String {
        switch value {
        case .fullPlayback: return "Every stem plays, except vocals: they stay in the set, switched off"
        case .named(let name):
            let patterns = model.rules?.lineups[name]?.map(\.description).joined(separator: ", ") ?? ""
            return "Switches off \(patterns). Routing is kept, so you can switch them back on in Live."
        case .custom: return "Name your own stems to switch off"
        }
    }
}

struct EmptySetView: View {
    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.12)).frame(width: 92, height: 92)
                Image(systemName: "music.note.list")
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(Theme.accent)
            }
            Text("Pick tonight's songs")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text("Click songs in the library. Their order here is the order of scenes, keys 1 to 9 then 0, and of the Arrangement.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SetListView: View {
    @EnvironmentObject private var model: AppModel
    /// The song being dragged; the others slide out of its way as it moves.
    @State private var dragging: StemSet?

    var body: some View {
        ScrollView {
            OverlayScrollers()
            LazyVStack(spacing: 10) {
                ForEach(Array(model.setList.enumerated()), id: \.element.url) { index, song in
                    SongCard(song: song, index: index)
                        .opacity(dragging == song ? 0.4 : 1)
                        .onDrag {
                            dragging = song
                            return NSItemProvider(object: song.url.absoluteString as NSString)
                        }
                        .onDrop(of: [.text], delegate: ReorderDrop(target: song, model: model, dragging: $dragging))
                }
                RouteLegend()
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 24)
            .padding(.top, 14)
            .padding(.bottom, 16)
        }
        // A drop anywhere else in the list still ends the drag.
        .onDrop(of: [.text], delegate: ReorderDrop(target: nil, model: model, dragging: $dragging))
    }
}

/// Moves the dragged song to the position of the card under the pointer, live.
struct ReorderDrop: DropDelegate {
    let target: StemSet?
    let model: AppModel
    @Binding var dragging: StemSet?

    func dropEntered(info: DropInfo) {
        guard let dragging, let target, dragging != target,
              let from = model.setList.firstIndex(of: dragging),
              let to = model.setList.firstIndex(of: target) else { return }
        withAnimation(.snappy(duration: 0.22)) {
            model.setList.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func validateDrop(info: DropInfo) -> Bool { dragging != nil }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

struct SongCard: View {
    @EnvironmentObject private var model: AppModel
    let song: StemSet
    let index: Int
    @State private var hovering = false

    var body: some View {
        let info = model.info(song)
        let unmatched = model.unmatchedCount(song)

        HStack(spacing: 16) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.tertiary.opacity(hovering ? 1 : 0))
                .help("Drag to reorder")

            // The square shows the song's place; only the 10th needs a note, because its key is 0.
            Text("\(index + 1)")
                .font(.system(size: index < 9 ? 20 : 17, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.accent)
                .frame(width: 42, height: 42)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accent.opacity(0.13)))
                .overlay(alignment: .bottom) {
                    if index == 9 {
                        Text("key 0")
                            .font(.system(size: 8, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.accent.opacity(0.8))
                            .padding(.bottom, 2)
                    }
                }
                .help(index < 10 ? "Press \(index == 9 ? 0 : index + 1) in Live to launch this song's scene" : "Only the first ten songs get a computer key; launch this one from its scene in Live")

            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(info.title)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if !info.subtitle.isEmpty {
                        Text(info.subtitle)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.tertiary)
                            .lineLimit(1)
                    }
                }
                HStack(spacing: 6) {
                    if let key = info.key { Tag(text: key, color: Theme.text, icon: "music.note") }
                    if let bpm = info.bpm { Tag(text: "\(bpm) BPM", color: Theme.text, icon: "metronome") }
                    RouteStrip(song: song)
                        .frame(maxWidth: 260)
                    if unmatched > 0 {
                        Button { model.decide(song) } label: {
                            Tag(text: "\(unmatched) to decide", color: Theme.warning)
                        }
                        .buttonStyle(.plain)
                        .help("Choose where these stems go")
                    }
                }
            }

            Spacer(minLength: 8)

            Button { withAnimation(.snappy(duration: 0.2)) { model.remove(song) } } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Theme.raised))
            }
            .buttonStyle(.plain)
            .opacity(hovering ? 1 : 0)
            .help("Remove from the set")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(hovering ? Theme.raised : Theme.surface))
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Move Up") { model.move(song, by: -1) }.disabled(index == 0)
            Button("Move Down") { model.move(song, by: 1) }.disabled(index == model.setList.count - 1)
            if unmatched > 0 { Button("Decide Stems…") { model.decide(song) } }
            Divider()
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([song.url]) }
            Button("Remove from Set") { model.remove(song) }
        }
    }
}

/// One coloured segment per return, sized by how many of the song's stems go there.
struct RouteStrip: View {
    @EnvironmentObject private var model: AppModel
    let song: StemSet

    struct Segment: Identifiable {
        let name: String
        let color: Color
        let count: Int
        let switchedOff: Int
        var id: String { name }
    }

    var segments: [Segment] {
        let returns = model.rules?.returns ?? []
        var counts: [String: (Int, Int)] = [:]
        for stem in song.stems {
            let key: String
            switch model.outcome(stem) {
            case .send(let name): key = name
            case .off: key = "Off"
            case .skip: continue
            case nil: key = "?"
            }
            let off = model.isSwitchedOff(stem) ? 1 : 0
            counts[key, default: (0, 0)].0 += 1
            counts[key, default: (0, 0)].1 += off
        }
        let order = returns + ["?", "Off"]
        return order.compactMap { name in
            guard let (count, off) = counts[name] else { return nil }
            let color: Color = name == "Off" ? Theme.off : name == "?" ? Theme.warning : Theme.color(forReturn: name, in: returns)
            return Segment(name: name, color: color, count: count, switchedOff: off)
        }
    }

    var body: some View {
        let segments = segments
        GeometryReader { geo in
            let total = max(segments.reduce(0) { $0 + $1.count }, 1)
            let spacing: CGFloat = 2
            let width = geo.size.width - spacing * CGFloat(max(segments.count - 1, 0))
            HStack(spacing: spacing) {
                ForEach(segments) { seg in
                    Capsule()
                        .fill(seg.color.opacity(seg.switchedOff == seg.count ? 0.3 : 1))
                        .frame(width: max(width * CGFloat(seg.count) / CGFloat(total), 4))
                }
            }
            .frame(height: 6)
            .frame(maxHeight: .infinity)
        }
        .frame(height: 18)
        .help(segments.map { seg in
            let name = seg.name == "?" ? "Undecided" : seg.name == "Off" ? "Vocals and other off" : seg.name
            return "\(name): \(seg.count)" + (seg.switchedOff > 0 ? " (\(seg.switchedOff) switched off for the lineup)" : "")
        }.joined(separator: "\n"))
    }
}

struct ActionBar: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(summary)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text)
                Button { model.chooseOutputFolder() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "folder")
                        Text(model.outputFolder.map { "Last saved to \(($0.path as NSString).abbreviatingWithTildeInPath)" } ?? "You'll choose where to save")
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
                }
                .buttonStyle(.plain)
                .help("Change the folder new sets are saved in")
            }
            Spacer()
            if !model.setList.isEmpty {
                Button("Clear") { withAnimation { model.setList = [] } }
                    .softButton(tint: Theme.secondary)
            }
            Button { model.createSet() } label: {
                HStack(spacing: 8) {
                    Text("Create Set…")
                    Text("⌘↩").font(.system(size: 12, weight: .medium)).opacity(0.6)
                }
            }
            .primaryButton()
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!model.canCreate)
        }
        .padding(.horizontal, 32)
        .footerBand()
    }

    var summary: String {
        let songs = model.setList.count
        guard songs > 0 else { return "No songs yet" }
        let stems = model.setList.reduce(0) { $0 + $1.stems.count }
        var text = "\(songs) song\(songs == 1 ? "" : "s") · \(stems) stems"
        let undecided = model.unmatchedInSet
        if undecided > 0 { text += " · \(undecided) to decide" }
        return text
    }
}

// MARK: - Building and done

struct BuildingOverlay: View {
    var body: some View {
        ZStack {
            Theme.background.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView().controlSize(.large).tint(Theme.accent)
                Text("Building your set…")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.text)
                Text("Reading stem lengths from the drive")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.tertiary)
            }
            .padding(32)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.surface))
            .shadow(color: .black.opacity(0.4), radius: 30, y: 10)
        }
        .transition(.opacity)
    }
}

struct ResultSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let result: AppModel.BuildResult

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                ZStack {
                    Circle().fill(Theme.success.opacity(0.15)).frame(width: 72, height: 72)
                    Image(systemName: "checkmark")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(Theme.success)
                }
                Text(result.url.deletingPathExtension().lastPathComponent)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.text)
                Text("\(result.report.songs.count) songs · \(result.report.trackCount) tracks")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.top, 30)

            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(result.report.songs.enumerated()), id: \.offset) { index, song in
                    HStack(spacing: 10) {
                        Text("\(index + 1)")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 18)
                        Text(SongInfo.parse(song.name).title)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                        Spacer()
                        Text("bar \(song.startBar)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.tertiary)
                    }
                }
                if !result.switchedOff.isEmpty {
                    Text("Switched off for the lineup: \(result.switchedOff.joined(separator: ", "))")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiary)
                        .padding(.top, 6)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.background.opacity(0.6)))
            .padding(.horizontal, 28)
            .padding(.top, 20)

            Text("Opening it closes the set that's open in Live now, and Live asks whether to save that one first.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
                .padding(.top, 16)

            HStack(spacing: 10) {
                Button("Show in Finder") { model.revealResult() }
                    .softButton()
                Spacer()
                Button("Done") { dismiss() }
                    .softButton()
                    .keyboardShortcut(.cancelAction)
                Button("Open in Live") { model.openInLive(); dismiss() }
                    .primaryButton()
                    .keyboardShortcut(.defaultAction)
            }
            .padding(24)
        }
        .frame(width: 460)
        .background(Theme.surface)
    }
}

/// Explains the colours in each card's route strip.
struct RouteLegend: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let returns = model.rules?.returns ?? []
        HStack(spacing: 14) {
            ForEach(returns, id: \.self) { item($0, Theme.color(forReturn: $0, in: returns)) }
            item("Off", Theme.off)
        }
    }

    func item(_ name: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(color).frame(width: 12, height: 5)
            Text(name).font(.system(size: 11)).foregroundStyle(Theme.tertiary)
        }
    }
}
