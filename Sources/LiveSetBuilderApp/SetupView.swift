import SwiftUI

/// First-run and repair screens: no library, drive not connected, no rules, or no template.
struct SetupView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.13)).frame(width: 96, height: 96)
                Image(systemName: icon)
                    .font(.system(size: 38, weight: .medium))
                    .foregroundStyle(Theme.accent)
            }
            Text(title)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(Theme.text)
            Text(message)
                .font(.system(size: 14))
                .lineSpacing(3)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.secondary)
                .frame(maxWidth: 500)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) { actions }
                .padding(.top, 6)
            footer
        }
        .padding(48)
        .frame(maxWidth: 640)
        .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Theme.surface))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }

    var icon: String {
        switch model.setup {
        case .needsLibrary: return "folder.badge.questionmark"
        case .libraryUnavailable: return "externaldrive.badge.xmark"
        case .needsRules: return "list.bullet.rectangle"
        case .needsTemplate: return "doc.badge.gearshape"
        case .ready: return "checkmark"
        }
    }

    var title: String {
        switch model.setup {
        case .needsLibrary: return "Choose your song library"
        case .libraryUnavailable: return "Connect your song library"
        case .needsRules: return "Set up this library"
        case .needsTemplate: return "Choose a template"
        case .ready: return ""
        }
    }

    var message: String {
        switch model.setup {
        case .needsLibrary:
            return "Pick the folder with one folder per song, stems inside. Picking the whole drive is fine too: the app finds the library on it."
        case .libraryUnavailable(let url):
            return "Waiting for \(url.path).\nPlug in the drive and the app carries on by itself."
        case .needsRules:
            return "This folder has songs but no routing rules yet. The default rules send Guide, Click, Drums, Bass, Guitars and Keys stems to matching return tracks and switch vocals off, based on file names. They're saved next to your songs, so every Mac using this library shares them."
        case .needsTemplate:
            return "New sets copy their return tracks, outputs and Main track from a template. Start with the built-in one and set its outputs in Live, or use a set you've already configured."
        case .ready:
            return ""
        }
    }

    @ViewBuilder var actions: some View {
        switch model.setup {
        case .needsLibrary:
            Button("Choose Library…") { model.chooseLibrary() }.primaryButton().keyboardShortcut(.defaultAction)
        case .libraryUnavailable:
            Button("Choose Another Library…") { model.chooseLibrary() }.softButton()
            Button("Try Again") { model.reload() }.primaryButton().keyboardShortcut(.defaultAction)
        case .needsRules:
            Button("Choose Another Library…") { model.chooseLibrary() }.softButton()
            Button("Use Default Rules") { model.createDefaultRules() }.primaryButton().keyboardShortcut(.defaultAction)
        case .needsTemplate:
            Button("Use an Existing Set…") { model.useExistingSetAsTemplate() }.softButton()
            Button("Use Starter Template") { model.installStarterTemplate() }.primaryButton().keyboardShortcut(.defaultAction)
        case .ready:
            EmptyView()
        }
    }

    @ViewBuilder var footer: some View {
        switch model.setup {
        case .libraryUnavailable:
            ProgressView().controlSize(.small).tint(Theme.accent).padding(.top, 4)
        case .needsTemplate:
            Text("The starter template sends Guide and Click nowhere until you choose their outputs, so a click can't reach the audience by mistake.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.tertiary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
        default:
            EmptyView()
        }
    }
}
