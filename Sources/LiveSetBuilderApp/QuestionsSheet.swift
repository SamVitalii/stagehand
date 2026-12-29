import AppKit
import LiveSetCore
import SwiftUI

/// Asks where stems go that no rule places, with a preview button for each.
struct QuestionsSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preview: AudioPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.questions.count == 1 ? "1 stem needs a decision" : "\(model.questions.count) stems need a decision")
                .font(.title3.bold())
            Text("No rule matches these names. Pick where each one goes; \"Every song\" saves a rule so the same name is handled automatically from now on.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            List {
                ForEach($model.questions) { $question in
                    QuestionRow(question: $question, returns: model.rules?.returns ?? [])
                }
            }
            .listStyle(.inset)
            .frame(minHeight: 220)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) {
                    preview.stop()
                    model.isAsking = false
                }
                .keyboardShortcut(.cancelAction)
                Button("Create Set") {
                    preview.stop()
                    model.answerQuestions()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canAnswerAll)
            }
        }
        .padding(18)
        .frame(width: 680, height: 460)
        .onDisappear { preview.stop() }
    }
}

struct QuestionRow: View {
    @EnvironmentObject private var preview: AudioPreview
    @Binding var question: AppModel.Question
    let returns: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button { preview.toggle(question.stem.url) } label: {
                    Image(systemName: preview.playing == question.stem.url ? "stop.fill" : "play.fill")
                        .frame(width: 16)
                }
                .help("Play from 30% in")
                Button { NSWorkspace.shared.activateFileViewerSelecting([question.stem.url]) } label: {
                    Image(systemName: "folder")
                }
                .help("Show in Finder")
                VStack(alignment: .leading, spacing: 1) {
                    Text(question.stem.name).bold()
                    Text(question.song).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Picker("Goes to", selection: $question.outcome) {
                    Text("Choose…").tag(Outcome?.none)
                    ForEach(returns, id: \.self) { Text($0).tag(Outcome?.some(.send($0))) }
                    Divider()
                    Text("Off (in set, silent)").tag(Outcome?.some(.off))
                    Text("Skip (leave out)").tag(Outcome?.some(.skip))
                }
                .labelsHidden()
                .frame(width: 170)
            }
            HStack {
                Picker("Remember", selection: $question.scope) {
                    ForEach(AppModel.Question.Scope.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 330)
                if question.scope == .rule {
                    TextField("Pattern", text: $question.pattern)
                        .help("Words that must appear in the stem name; end with * for a prefix")
                }
            }
            .font(.caption)
        }
        .padding(.vertical, 4)
    }
}
