import SwiftUI

/// Çentik panelinin içeriği. Panel sabit; siyah şekil duruma göre yay animasyonuyla büyür.
struct NotchView: View {
    @Bindable var model: NotchModel
    @Bindable var state: AppState
    var showOnboarding: () -> Void

    private var cornerRadius: CGFloat {
        model.isExpanded ? 20 : (model.voiceMode != .none ? 14 : 10)
    }

    private var earWidth: CGFloat {
        model.voiceMode != .none ? NotchModel.voiceEarWidth : NotchModel.earWidth
    }

    var body: some View {
        ZStack(alignment: .top) {
            NotchShape(bottomRadius: cornerRadius)
                .fill(.black)
                .frame(width: model.shapeSize.width, height: model.shapeSize.height)

            VStack(spacing: 0) {
                topBar
                    .frame(width: model.shapeSize.width, height: model.notchSize.height)
                if model.voiceMode != .none {
                    voiceRow
                        .frame(width: model.shapeSize.width - 28, height: NotchModel.voiceRowHeight - 4)
                        .transition(.opacity.combined(with: .offset(y: -4)))
                } else if model.isExpanded {
                    expandedContent
                        .frame(width: model.shapeSize.width,
                               height: model.shapeSize.height - model.notchSize.height)
                        .transition(.opacity)
                }
            }
            .frame(width: model.shapeSize.width, height: model.shapeSize.height, alignment: .top)
            .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .ignoresSafeArea()
    }

    // MARK: Üst şerit (çentiğin iki yanı)

    private var topBar: some View {
        HStack(spacing: 0) {
            Group {
                if model.voiceMode == .listening {
                    MiniWaveform(level: state.speech.level)
                } else if model.voiceMode == .result {
                    Image(systemName: "sparkle")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                } else {
                    Color.clear
                }
            }
            .frame(width: earWidth)
            Spacer(minLength: 0)
            Group {
                if model.voiceMode == .listening {
                    BreathingDot(color: Color(red: 1, green: 0.42, blue: 0.38))
                } else {
                    ReadingIndicator(status: readingStatus)
                }
            }
            .frame(width: earWidth)
        }
    }

    private var readingStatus: ReadingIndicator.Status {
        if !state.permissions.allRequiredGranted || state.claudeHealth?.isOK == false { return .problem }
        return state.kindle.isFound ? .reading : .idle
    }

    // MARK: Dinleme satırı

    private var voiceRow: some View {
        Text(voiceText)
            .font(.system(size: 12, weight: model.voiceMode == .result ? .medium : .regular))
            .foregroundStyle(.white.opacity(voiceTextIsPlaceholder ? 0.45 : 0.88))
            .lineLimit(1)
            .truncationMode(.head)
            .frame(maxWidth: .infinity)
            .contentTransition(.opacity)
            .animation(.easeOut(duration: 0.15), value: voiceText)
    }

    private var voiceTextIsPlaceholder: Bool {
        model.voiceMode == .listening && state.speech.transcript.isEmpty && state.canListen
    }

    private var voiceText: String {
        if !state.canListen { return "Mikrofon izni gerekli" }
        if case .error(let message) = state.speech.state { return message }
        switch model.voiceMode {
        case .result: return state.lastQuestion ?? ""
        default: return state.speech.transcript.isEmpty ? "Dinliyorum" : state.speech.transcript
        }
    }

    // MARK: Fareyle açılan durum paneli

    private var expandedContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            StatusLine(icon: state.kindle.isFound ? "book.fill" : "book",
                       text: state.kindle.menuTitle, ok: state.kindle.isFound)
            if let pageInfo = state.pageMenuTitle {
                StatusLine(icon: "text.viewfinder", text: pageInfo, ok: state.pipeline.page?.containsSecrets != true)
            }
            StatusLine(icon: "sparkles", text: state.claudeMenuTitle, ok: state.claudeHealth?.isOK == true)
            if !state.permissions.allRequiredGranted {
                StatusLine(icon: "lock", text: "Eksik izin var", ok: false)
            }

            Spacer(minLength: 0)

            HStack(spacing: 10) {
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
        .padding(.top, 8)
        .padding(.bottom, 14)
    }
}

/// Sesin şiddetine göre hafifçe oynayan üç küçük çubuk.
private struct MiniWaveform: View {
    var level: Float

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { i in
                    let wobble = 0.5 + 0.5 * sin(t * 7 + Double(i) * 1.7)
                    let amp = CGFloat(min(1, max(0.12, level * 1.6)))
                    Capsule()
                        .fill(.white.opacity(0.85))
                        .frame(width: 2.5, height: 3 + 9 * amp * CGFloat(0.55 + 0.45 * wobble))
                }
            }
        }
    }
}

/// Çentiğin sağındaki durum: kitap okunuyor mu? Kamera ışığına benzemesin diye nokta değil, kitap.
private struct ReadingIndicator: View {
    enum Status { case reading, idle, problem }
    var status: Status

    var body: some View {
        switch status {
        case .reading:
            Image(systemName: "book")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
        case .idle:
            Image(systemName: "book.closed")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.28))
        case .problem:
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.orange.opacity(0.9))
        }
    }
}

/// Yavaşça nefes alan küçük nokta.
private struct BreathingDot: View {
    var color: Color
    @State private var on = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .opacity(on ? 1 : 0.35)
            .scaleEffect(on ? 1 : 0.8)
            .onAppear {
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { on = true }
            }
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
