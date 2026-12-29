import AppKit
import LiveSetCore
import SwiftUI

/// Asks where stems go that no rule places: listen, then click a destination.
struct QuestionsSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var preview: AudioPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.questions.count == 1 ? "1 stem needs a home" : "\(model.questions.count) stems need a home")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(Theme.text)
                Text("No rule matches these names. Listen, then pick where each goes. “Every song” saves a rule, so the same name is placed by itself next time.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)

            ScrollView {
                OverlayScrollers()
                VStack(spacing: 10) {
                    ForEach($model.questions) { $question in
                        QuestionCard(question: $question, returns: model.rules?.returns ?? [])
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
            }

            HStack {
                let left = model.questions.filter { $0.outcome == nil }.count
                Text(left == 0 ? "All set" : "\(left) left")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(left == 0 ? Theme.success : Theme.tertiary)
                Spacer()
                Button("Cancel") {
                    preview.stop()
                    model.isAsking = false
                }
                .softButton()
                .keyboardShortcut(.cancelAction)
                Button(model.buildsAfterAnswers ? "Create Set" : "Save") {
                    preview.stop()
                    model.answerQuestions()
                }
                .primaryButton()
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canAnswerAll)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .background(Theme.background.opacity(0.4))
        }
        .frame(width: 720, height: 540)
        .background(Theme.surface)
        .onDisappear { preview.stop() }
    }
}

struct QuestionCard: View {
    @EnvironmentObject private var preview: AudioPreview
    @Binding var question: AppModel.Question
    let returns: [String]

    var body: some View {
        let playing = preview.playing == question.stem.url
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Button { preview.toggle(question.stem.url) } label: {
                    Image(systemName: playing ? "stop.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(playing ? Theme.background : Theme.accent)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(playing ? Theme.accent : Theme.accent.opacity(0.15)))
                }
                .buttonStyle(.plain)
                .help("Play from 30% in")

                VStack(alignment: .leading, spacing: 2) {
                    Text(question.stem.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(question.song)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.tertiary)
                        .lineLimit(1)
                }
                Spacer()
                Button { NSWorkspace.shared.activateFileViewerSelecting([question.stem.url]) } label: {
                    Image(systemName: "folder").foregroundStyle(Theme.secondary)
                }
                .buttonStyle(.plain)
                .help("Show in Finder")
            }

            // Destinations as coloured chips: one click per stem.
            HStack(spacing: 6) {
                ForEach(returns, id: \.self) { name in
                    chip(name, .send(name), Theme.color(forReturn: name, in: returns))
                }
                Rectangle().fill(Theme.line).frame(width: 1, height: 18).padding(.horizontal, 2)
                chip("Off", .off, Theme.secondary, help: "In the set, but silent")
                chip("Skip", .skip, Theme.secondary, help: "Leave it out of the set")
            }

            if question.outcome != nil {
                HStack(spacing: 10) {
                    Text("Remember for")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.tertiary)
                    ScopeSwitch(selection: $question.scope)
                    // The slot keeps its height for every choice, so the card doesn't jump.
                    Group {
                        if question.scope == .rule {
                            TextField("Pattern", text: $question.pattern)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Theme.text)
                                .help("Words that must appear in the stem name; end with * to match the start of a word")
                        } else {
                            Text(question.scope == .file ? "Only \(question.stem.url.lastPathComponent)" : "Not saved")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.tertiary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Theme.background.opacity(question.scope == .rule ? 0.6 : 0.25)))
                }
                .transition(.opacity)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.raised.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            .stroke(question.outcome == nil ? Theme.warning.opacity(0.35) : .clear, lineWidth: 1))
        .animation(.snappy(duration: 0.2), value: question.outcome)
    }

    func chip(_ title: String, _ outcome: Outcome, _ color: Color, help: String? = nil) -> some View {
        let selected = question.outcome == outcome
        return Button { question.outcome = outcome } label: {
            HStack(spacing: 5) {
                Circle().fill(selected ? Theme.background : color).frame(width: 7, height: 7)
                Text(title)
            }
            .font(.system(size: 12, weight: selected ? .semibold : .medium))
            .foregroundStyle(selected ? Theme.background : Theme.text)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(selected ? color : Theme.surface))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(help ?? "Send to the \(title) return")
    }
}

/// "Remember for" choice in the theme's pill style, the same height as the pattern field.
struct ScopeSwitch: View {
    @Binding var selection: AppModel.Question.Scope

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppModel.Question.Scope.allCases) { scope in
                let selected = selection == scope
                Button { selection = scope } label: {
                    Text(scope.rawValue)
                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Theme.background : Theme.secondary)
                        .padding(.horizontal, 11)
                        .frame(height: 22)
                        .background(Capsule().fill(selected ? Theme.text : .clear))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .focusable(false)
            }
        }
        .padding(2)
        .background(Capsule().fill(Theme.surface))
        .fixedSize()
        .animation(.snappy(duration: 0.15), value: selection)
    }
}
