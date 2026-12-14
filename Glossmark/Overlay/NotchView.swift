import SwiftUI

/// Çentik panelinin içeriği. Kapalıyken çentik gibi görünür, iki yanında küçük durum göstergesi vardır.
struct NotchView: View {
    @Bindable var model: NotchModel
    @Bindable var state: AppState
    var showOnboarding: () -> Void

    private var cornerRadius: CGFloat { model.isExpanded ? 20 : 10 }

    var body: some View {
        ZStack(alignment: .top) {
            NotchShape(bottomRadius: cornerRadius)
                .fill(.black)

            VStack(spacing: 0) {
                collapsedBar
                    .frame(height: model.notchSize.height)
                if model.voiceMode != .none {
                    voiceContent
                        .transition(.opacity)
                } else if model.isExpanded {
                    expandedContent
                        .transition(.opacity)
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
    }

    // MARK: Kapalı

    private var collapsedBar: some View {
        HStack(spacing: 0) {
            Image(systemName: "text.magnifyingglass")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: NotchController.earWidth)
            Spacer(minLength: model.notchSize.width)
            Circle()
                .fill(statusColor)
                .frame(width: 7, height: 7)
                .frame(width: NotchController.earWidth)
        }
    }

    private var statusColor: Color {
        if !state.permissions.allRequiredGranted || state.claudeHealth?.isOK == false { return .orange }
        return state.kindle.isFound ? .green : Color.white.opacity(0.35)
    }

    // MARK: Dinleme (M2)

    private var voiceContent: some View {
        HStack(spacing: 12) {
            Image(systemName: voiceIcon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(voiceColor)
                .symbolEffect(.pulse, isActive: model.voiceMode == .listening)
                .frame(width: 22)
            Text(voiceText)
                .font(.system(size: 14, weight: model.voiceMode == .result ? .semibold : .regular))
                .foregroundStyle(state.speech.transcript.isEmpty && model.voiceMode == .listening
                                 ? Color.white.opacity(0.55) : .white)
                .lineLimit(2)
                .truncationMode(.head)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 10)
        .frame(maxHeight: .infinity)
    }

    private var voiceIcon: String {
        if case .error = state.speech.state { return "exclamationmark.triangle.fill" }
        if !state.canListen { return "mic.slash.fill" }
        return model.voiceMode == .result ? "questionmark.bubble.fill" : "mic.fill"
    }

    private var voiceColor: Color {
        if case .error = state.speech.state { return .orange }
        if !state.canListen { return .orange }
        return model.voiceMode == .result ? .white : .red
    }

    private var voiceText: String {
        if !state.canListen { return "Mikrofon ve konuşma tanıma izni gerekli (Kurulum)" }
        if case .error(let message) = state.speech.state { return message }
        switch model.voiceMode {
        case .result: return state.lastQuestion ?? ""
        default: return state.speech.transcript.isEmpty ? "Dinliyorum…" : state.speech.transcript
        }
    }

    // MARK: Açık

    private var expandedContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            StatusLine(icon: state.kindle.isFound ? "book.fill" : "book",
                       text: state.kindle.menuTitle, ok: state.kindle.isFound)
            if let hint = state.kindle.automationHint {
                StatusLine(icon: "globe", text: hint, ok: false)
            }
            if let pageInfo = state.pageMenuTitle {
                StatusLine(icon: "text.viewfinder", text: pageInfo, ok: state.pipeline.page?.containsSecrets != true)
            }
            StatusLine(icon: "sparkles", text: state.claudeMenuTitle, ok: state.claudeHealth?.isOK == true)
            if !state.permissions.allRequiredGranted {
                StatusLine(icon: "lock", text: "Eksik izin var", ok: false)
            }

            Spacer(minLength: 0)

            HStack(spacing: 14) {
                NotchButton("Kurulum", systemImage: "gearshape", action: showOnboarding)
                NotchButton(state.showsDebugBoxes ? "Kutuları gizle" : "Kutuları göster",
                            systemImage: "square.dashed") {
                    state.showsDebugBoxes.toggle()
                }
                Spacer()
                NotchButton("Çık", systemImage: "power") { NSApp.terminate(nil) }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }
}

private struct StatusLine: View {
    let icon: String
    let text: String
    let ok: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .frame(width: 16)
                .foregroundStyle(ok ? .green : .orange)
            Text(text)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }
}

private struct NotchButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    init(_ title: String, systemImage: String, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Üst kenarı düz, alt köşeleri yuvarlak dikdörtgen. Çentiğin biçimi.
struct NotchShape: Shape {
    var bottomRadius: CGFloat

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let r = min(bottomRadius, rect.height / 2, rect.width / 2)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}
