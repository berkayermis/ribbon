import SwiftUI

@main
struct GlossmarkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("Glossmark", systemImage: "text.magnifyingglass") {
            MenuContent(state: appDelegate.state) { appDelegate.showOnboarding() }
        }
        .menuBarExtraStyle(.menu)
    }
}

private struct MenuContent: View {
    @Bindable var state: AppState
    var showOnboarding: () -> Void

    var body: some View {
        Text(state.kindle.menuTitle)
        Text(state.claudeMenuTitle)
        if !state.permissions.allRequiredGranted {
            Text("Eksik izin var")
        }
        Divider()
        Button("Kurulum ve izinler…", action: showOnboarding)
        Button("Kindle'ı yeniden ara") { Task { await state.kindle.refresh() } }
        Divider()
        Button("Glossmark'tan çık") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
