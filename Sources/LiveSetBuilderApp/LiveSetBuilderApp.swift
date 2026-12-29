import AppKit
import SwiftUI

@main
struct LiveSetBuilderApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var preview = AudioPreview()

    init() {
        // Lets the window come to the front when run straight from `swift run` / Xcode without an app bundle.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        Window("Live Set Builder", id: "main") {
            ContentView()
                .environmentObject(model)
                .environmentObject(preview)
                .frame(minWidth: 900, minHeight: 560)
                .background(WindowConfigurator())
                .preferredColorScheme(.dark)
                .themedFocus()
                .tint(Theme.accent)
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Create Set…") { model.createSet() }
                    .disabled(!model.canCreate || model.setup != .ready)
                Button("Choose Where Sets Are Saved…") { model.chooseOutputFolder() }
                Divider()
                Button("Choose Library…") { model.chooseLibrary() }
                Button("Reload Library") { model.reload() }
                    .keyboardShortcut("r")
                Button("Open Template in Live") { model.openTemplateInLive() }
                    .disabled(model.setup != .ready)
            }
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            if model.setup == .ready { MainView() } else { SetupView() }
        }
        .alert("Something went wrong", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.problem ?? "")
        }
        .alert(model.notice?.title ?? "", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.notice?.message ?? "")
        }
    }
}
