import AppKit
import SwiftUI

/// "Change"e basınca bir sonraki tuşu kaydeder.
/// Değiştirici tuş (Shift, Option…) bırakılınca kaydedilir; o sırada normal bir tuşa basılırsa o tuş kaydedilir.
/// Böylece fn + F5 gibi basışlarda fn değil F5 seçilir.
@MainActor @Observable
final class TalkKeyRecorder {
    private(set) var isRecording = false
    private(set) var current: TalkKey = Settings.talkKey
    private(set) var rejected = false
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var pendingModifier: UInt16?

    func start() {
        stop()
        isRecording = true
        rejected = false
        pendingModifier = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return nil   // kayıt sırasında tuşlar başka yere gitmesin
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
        pendingModifier = nil
    }

    func reset() {
        stop()
        save(.shift)
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .keyDown:
            guard !event.isARepeat else { return }
            if event.keyCode == 53, pendingModifier == nil {   // Esc: vazgeç
                stop()
                return
            }
            if let key = TalkKey.from(keyCode: event.keyCode, isModifierEvent: false) {
                save(key)
            } else {
                rejected = true
                pendingModifier = nil
            }
        case .flagsChanged:
            guard let flag = TalkKey.modifierFlags[event.keyCode] else { return }
            let isPress = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                .contains(NSEvent.ModifierFlags(rawValue: UInt(flag.rawValue)))
            if isPress {
                pendingModifier = event.keyCode
            } else if pendingModifier == event.keyCode,
                      let key = TalkKey.from(keyCode: event.keyCode, isModifierEvent: true) {
                save(key)
            }
        default:
            break
        }
    }

    private func save(_ key: TalkKey) {
        Settings.talkKey = key
        current = key
        rejected = false
        stop()
    }
}

/// Seçili tuşu gösteren ve değiştiren satır.
struct TalkKeyField: View {
    @Bindable var recorder: TalkKeyRecorder

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(recorder.isRecording ? L("Press a key…") : recorder.current.displayName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(recorder.isRecording ? BookmarkRibbon.ink : .primary)
                    .padding(.horizontal, 14)
                    .frame(minWidth: 120, minHeight: 34)
                    .background(recorder.isRecording ? BookmarkRibbon.yellow : Color.white.opacity(0.08),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .animation(.easeOut(duration: 0.15), value: recorder.isRecording)
                Button(recorder.isRecording ? L("Cancel") : L("Change")) {
                    recorder.isRecording ? recorder.stop() : recorder.start()
                }
                if !recorder.isRecording && recorder.current != .shift {
                    Button(L("Use Shift")) { recorder.reset() }
                        .buttonStyle(.link)
                }
            }
            Text(recorder.rejected
                 ? L("That key turns pages in Kindle. Pick another one.")
                 : L("Hold it alone in Kindle to ask. Space, arrows, Esc and Return are taken by Kindle."))
                .font(.system(size: 11.5))
                .foregroundStyle(recorder.rejected ? BookmarkRibbon.yellow : .secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onDisappear { recorder.stop() }
    }
}

/// Ayarlar penceresi: bas-konuş tuşu ve cevap kaynağı.
struct SettingsView: View {
    @Bindable var state: AppState
    var onSetup: () -> Void = {}
    @State private var recorder = TalkKeyRecorder()
    @State private var showInRecordings = Settings.showInRecordings

    static let size = CGSize(width: 440, height: 450)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Settings"))
                .font(.system(size: 24, weight: .semibold, design: .serif))
                .padding(.bottom, 22)

            section(L("TALK KEY")) {
                TalkKeyField(recorder: recorder)
            }
            .padding(.bottom, 22)

            section(L("SCREEN RECORDING")) {
                Toggle(L("Show Ribbon in screen recordings"), isOn: $showInRecordings)
                    .toggleStyle(.switch)
                    .onChange(of: showInRecordings) { _, on in Settings.showInRecordings = on }
                Text(L("Turn on to film a demo with Loom or QuickTime. Others who see your screen will then see the cards too."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 22)

            section(L("ANSWERS FROM")) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(state.claudeHealth?.isOK == true ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                    Text("Claude")
                        .font(.system(size: 14, weight: .semibold))
                    Text(state.claudeMenuTitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            HStack {
                Button(L("Setup…"), action: onSetup)
                Spacer()
                Button(L("Quit Ribbon")) { NSApp.terminate(nil) }
            }
        }
        .padding(.horizontal, 32)
        .padding(.top, 40)
        .padding(.bottom, 24)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Color(white: 0.085))
        .environment(\.colorScheme, .dark)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .tracking(1.2)
                .foregroundStyle(.secondary)
            content()
        }
    }
}
