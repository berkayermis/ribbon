import SwiftUI

/// İlk açılış ekranı: izinleri sırayla ister ve `claude` CLI'ı kontrol eder.
struct PermissionsView: View {
    @Bindable var state: AppState
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Glossmark kurulumu").font(.title2.bold())
            Text("Glossmark, Kindle sayfanı okur ve sorularını Claude ile cevaplar. Aşağıdaki izinleri ver.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 10) {
                ForEach(Permissions.Kind.allCases) { kind in
                    PermissionRow(kind: kind, state: state.permissions.states[kind] ?? .notDetermined) {
                        Task { await state.permissions.request(kind) }
                    } openSettings: {
                        state.permissions.openSettings(kind)
                    }
                }
            }

            if state.permissions.screenRecordingRequested,
               state.permissions.states[.screenRecording] != .granted {
                HStack {
                    Image(systemName: "arrow.clockwise.circle").foregroundStyle(.orange)
                    Text("Ekran kaydı iznini verdikten sonra Glossmark'ı yeniden başlat.")
                    Spacer()
                    Button("Yeniden başlat") { state.relaunch() }
                }
                .font(.callout)
            }

            Divider()

            ClaudeRow(state: state)

            Divider()

            if let hint = state.kindle.automationHint {
                HStack {
                    Image(systemName: "globe").foregroundStyle(.orange)
                    Text(hint + ". Glossmark sadece sekme adresine bakar.")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Sistem Ayarları'nı aç") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                    }.buttonStyle(.link)
                }
                .font(.callout)
            }

            HStack {
                Label(state.kindle.menuTitle, systemImage: state.kindle.isFound ? "book.fill" : "book")
                    .foregroundStyle(state.kindle.isFound ? .primary : .secondary)
                Spacer()
                Button("Kapat", action: onClose).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            state.permissions.refresh()
        }
        .task {
            // Sistem Ayarları'ndan dönüşte durumu tazele.
            while !Task.isCancelled {
                state.permissions.refresh()
                try? await Task.sleep(for: .seconds(1.5))
            }
        }
    }
}

private struct PermissionRow: View {
    let kind: Permissions.Kind
    let state: Permissions.State
    let request: () -> Void
    let openSettings: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            StatusIcon(ok: state.isGranted, optional: !kind.isRequired)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).font(.headline)
                Text(kind.reason).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if state.isGranted {
                Text("Verildi").foregroundStyle(.green).font(.callout)
            } else {
                Button("İzin ver", action: request)
                Button("Sistem Ayarları'nı aç", action: openSettings).buttonStyle(.link)
            }
        }
    }
}

private struct ClaudeRow: View {
    @Bindable var state: AppState

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if state.isCheckingClaude {
                ProgressView().controlSize(.small).frame(width: 20)
            } else {
                StatusIcon(ok: state.claudeHealth?.isOK == true, optional: false)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Claude CLI").font(.headline)
                Text(state.claudeMenuTitle).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let path = state.claudeHealth?.path {
                    Text(path).font(.caption.monospaced()).foregroundStyle(.tertiary)
                }
            }
            Spacer()
            Button("Tekrar dene") { Task { await state.checkClaude() } }
                .disabled(state.isCheckingClaude)
        }
    }
}

private struct StatusIcon: View {
    let ok: Bool
    let optional: Bool
    var body: some View {
        Image(systemName: ok ? "checkmark.circle.fill" : (optional ? "circle.dashed" : "exclamationmark.circle"))
            .foregroundStyle(ok ? .green : (optional ? .secondary : .orange))
            .font(.title3)
            .frame(width: 20)
    }
}
