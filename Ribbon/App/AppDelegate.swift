import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()
    private var onboardingWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var notch: NotchController?
    private var pushToTalk: PushToTalkHotkey?

    private var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if #available(macOS 26.0, *) {
            Task { await AnalyzerSession.prepare() }
        }
        guard !isRunningTests else { return }
        state.start()
        notch = NotchController(state: state,
                                showOnboarding: { [weak self] in self?.showOnboarding() },
                                showSettings: { [weak self] in self?.showSettings() })
        notch?.start()
        #if DEBUG
        // Sadece Debug derlemesi: sesi atlayıp soru sormak için (kartı otomatik test etmek).
        // `object` soru metnidir. Release derlemesinde bu dinleyici yoktur.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.berkayermis.ribbon.debug.ask"), object: nil, queue: .main
        ) { [weak self] note in
            let q = note.object as? String ?? ""
            MainActor.assumeIsolated {
                guard let self, !q.isEmpty else { return }
                self.state.query.clear()
                self.state.query.ask(q)
            }
        }
        #endif
        pushToTalk = PushToTalkHotkey(
            isEnabled: { [weak self] in self?.state.isKindleFrontmost ?? false },
            onDown: { [weak self] in
                guard let self else { return }
                self.state.pushToTalkDown()
                self.notch?.setVoiceMode(.listening)
            },
            onUp: { [weak self] in
                guard let self else { return }
                Task {
                    await self.state.pushToTalkUp()
                    self.notch?.setVoiceMode(self.state.lastQuestion == nil ? .none : .result)
                }
            })
        pushToTalk?.start()
        state.permissions.refresh()
        if !state.permissions.allRequiredGranted {
            showOnboarding()
        }
        // claude kontrolü bitince sorun varsa onboarding'i aç.
        Task {
            await state.checkClaude()
            if state.claudeHealth?.isOK != true { showOnboarding() }
        }
    }

    /// Ribbon açıkken uygulamaya yeniden tıklanınca (Finder, Spotlight, Launchpad) Ayarlar açılır.
    /// Çentiksiz ekranlarda ayraç menüsü olmadığı için Ayarlar'a ve Çık'a giden yol budur.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func showOnboarding() {
        if onboardingWindow == nil {
            let view = PermissionsView(state: state) { [weak self] in self?.onboardingWindow?.close() }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Ribbon"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.backgroundColor = NSColor(white: 0.085, alpha: 1)
            window.setContentSize(PermissionsView.size)
            window.isReleasedWhenClosed = false
            window.center()
            onboardingWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        onboardingWindow?.makeKeyAndOrderFront(nil)
    }

    func showSettings() {
        if settingsWindow == nil {
            let view = SettingsView(state: state, onSetup: { [weak self] in
                self?.settingsWindow?.close()
                self?.showOnboarding()
            })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = L("Settings")
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.backgroundColor = NSColor(white: 0.085, alpha: 1)
            window.setContentSize(SettingsView.size)
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
