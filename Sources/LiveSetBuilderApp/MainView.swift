import LiveSetCore
import SwiftUI

struct MainView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HSplitView {
            LibraryPanel()
                .frame(minWidth: 380, idealWidth: 460)
            SetPanel()
                .frame(minWidth: 340, idealWidth: 380)
        }
        .sheet(isPresented: $model.isAsking) { QuestionsSheet() }
    }
}

// MARK: - Library

struct LibraryPanel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search \(model.stemSets.count) songs", text: $model.search)
                    .textFieldStyle(.plain)
                if !model.search.isEmpty {
                    Button { model.search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
            .padding(10)

            List(model.filteredSongs, id: \.url) { song in
                SongRow(song: song)
            }
            .listStyle(.inset)

            Divider()
            HStack {
                Image(systemName: "externaldrive").foregroundStyle(.secondary)
                Text(model.libraryURL?.path ?? "")
                    .lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Reload") { model.reload() }
                Button("Change…") { model.chooseLibrary() }
            }
            .font(.callout)
            .padding(10)
        }
    }
}

struct SongRow: View {
    @EnvironmentObject private var model: AppModel
    let song: StemSet

    var body: some View {
        let unmatched = model.unmatchedCount(song)
        Toggle(isOn: Binding(get: { model.isSelected(song) }, set: { _ in model.toggle(song) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(song.displayName).lineLimit(1)
                HStack(spacing: 6) {
                    Text("\(song.stems.count) stems")
                    if unmatched > 0 {
                        Label("\(unmatched) to decide", systemImage: "questionmark.circle")
                            .foregroundStyle(.orange)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.checkbox)
        .padding(.vertical, 2)
    }
}

// MARK: - Set list

struct SetPanel: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Set list").font(.headline)
                Spacer()
                if !model.setList.isEmpty {
                    Button("Clear") { model.setList = []; model.result = nil }
                        .buttonStyle(.borderless)
                }
            }

            if model.setList.isEmpty {
                Text("Tick songs on the left. The order here becomes the order of scenes (keys 1, 2, 3…) and of the Arrangement. Drag to reorder.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                List {
                    ForEach(Array(model.setList.enumerated()), id: \.element.url) { index, song in
                        HStack {
                            Text(index < 10 ? "\(index == 9 ? 0 : index + 1)" : "–")
                                .font(.system(.callout, design: .monospaced))
                                .frame(width: 22, height: 22)
                                .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                                .help("Computer key that launches this song's scene")
                            Text(song.displayName).lineLimit(1)
                            Spacer()
                            Button { model.toggle(song) } label: { Image(systemName: "xmark") }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onMove(perform: model.moveSongs)
                }
                .listStyle(.inset)
            }

            LineupControls()

            HStack {
                Button {
                    model.createSet()
                } label: {
                    Text("Create Set…").frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(model.setList.isEmpty || model.isBuilding)
                if model.isBuilding { ProgressView().controlSize(.small) }
            }

            if let result = model.result { ResultCard(result: result) }
        }
        .padding(14)
    }
}

struct LineupControls: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Lineup", selection: $model.lineup) {
                Text("Full playback").tag(AppModel.Lineup.fullPlayback)
                ForEach(model.lineupNames, id: \.self) { Text($0).tag(AppModel.Lineup.named($0)) }
                Divider()
                Text("Custom…").tag(AppModel.Lineup.custom)
            }
            if model.lineup == .custom {
                TextField("Stems to switch off, e.g. drum*, piano*", text: $model.customOff)
            }
            Text(lineupHint)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    var lineupHint: String {
        switch model.lineup {
        case .fullPlayback: return "Every stem plays (vocals stay off)."
        case .named(let name):
            let patterns = model.rules?.lineups[name]?.map(\.description).joined(separator: ", ") ?? ""
            return "Switches off \(patterns). Their routing is kept, so you can switch them back on in Live."
        case .custom: return "Comma-separated name patterns, matched like the rules. Routing is kept."
        }
    }
}

struct ResultCard: View {
    @EnvironmentObject private var model: AppModel
    let result: AppModel.BuildResult

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Created \(result.url.deletingPathExtension().lastPathComponent)", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.headline)
            Text("\(result.report.songs.count) songs, \(result.report.trackCount) tracks")
                .foregroundStyle(.secondary)
            if !result.switchedOff.isEmpty {
                Text("Switched off for the lineup: \(result.switchedOff.joined(separator: ", "))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Open in Live") { model.openInLive() }
                    .help("Live closes the set that's open now and asks whether to save it")
                Button("Show in Finder") { model.revealResult() }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}
