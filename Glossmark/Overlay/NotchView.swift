import SwiftUI

/// Çentik panelinin içeriği. Panel sabit; siyah şekil duruma göre yay animasyonuyla büyür.
struct NotchView: View {
    @Bindable var model: NotchModel
    @Bindable var state: AppState
    var showMenu: () -> Void

    private var cornerRadius: CGFloat {
        model.voiceMode != .none ? 14 : 10
    }

    private var earWidth: CGFloat {
        model.voiceMode != .none ? NotchModel.voiceEarWidth : NotchModel.earWidth
    }

    var body: some View {
        ZStack(alignment: .top) {
            BookmarkRibbon(content: ribbonContent, isOpen: model.isExpanded, onTap: showMenu)
                .frame(width: NotchModel.ribbonSize.width, alignment: .top)
                .offset(y: model.notchSize.height - 1)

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

    // MARK: Ayraç şerit (fareyle açılır)

    private var ribbonContent: BookmarkRibbon.Content {
        if !state.permissions.allRequiredGranted { return .problem("İZİN") }
        if state.claudeHealth?.isOK == false { return .problem("CLAUDE") }
        guard state.kindle.isFound else { return .idle }
        guard let page = state.pipeline.page else { return .reading(nil, nil) }
        if page.containsSecrets { return .secret }
        return .reading(page.pageNumber, page.progress)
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

/// Çentikten aşağı sarkan kitap ayracı. Fosforlu kalemle aynı sarı. Tıklanınca menü açılır.
struct BookmarkRibbon: View {
    enum Content: Equatable {
        case reading(Int?, Double?)
        case idle, secret
        case problem(String)
    }
    var content: Content
    var isOpen: Bool
    var onTap: () -> Void

    static let yellow = Color(red: 1, green: 0.847, blue: 0.302)
    static let ink = Color(red: 0.227, green: 0.184, blue: 0)

    private var fill: Color {
        switch content {
        case .reading: return Self.yellow
        case .idle: return Color(red: 0.85, green: 0.82, blue: 0.76)
        case .secret: return Color(red: 0.78, green: 0.78, blue: 0.8)
        case .problem: return Color(red: 1, green: 0.706, blue: 0.369)
        }
    }

    var body: some View {
        let size = NotchModel.ribbonSize
        ZStack(alignment: .top) {
            RibbonShape(tail: 11)
                .fill(fill)
                .shadow(color: .black.opacity(isOpen ? 0.18 : 0), radius: 3, y: 1.5)
            VStack(spacing: 0) {
                label
                    .padding(.top, 13)
                if case .reading(_, let progress?) = content {
                    ProgressTrack(value: progress)
                        .frame(width: 4, height: 34)
                        .padding(.top, 10)
                }
            }
            .foregroundStyle(Self.ink)
            .opacity(isOpen ? 1 : 0)
            .animation(isOpen ? .easeOut(duration: 0.3).delay(0.18) : .easeOut(duration: 0.1), value: isOpen)
        }
        .frame(width: size.width, height: isOpen ? size.height : 0, alignment: .top)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .animation(.spring(response: 0.55, dampingFraction: 0.82), value: isOpen)
        .animation(.easeInOut(duration: 0.25), value: content)
        .help("Glossmark menüsü")
    }

    @ViewBuilder private var label: some View {
        switch content {
        case .reading(let page?, _):
            VStack(spacing: 2) {
                Text(verbatim: String(page))
                    .font(.system(size: 17, weight: .semibold, design: .serif))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                caption("SAYFA")
            }
            .padding(.horizontal, 3)
        case .reading(nil, _):
            glyph("book", "OKUNUYOR")
        case .idle:
            glyph("book.closed", "KİNDLE")
        case .secret:
            glyph("lock", "GİZLİ")
        case .problem(let text):
            glyph("exclamationmark", text)
        }
    }

    private func glyph(_ name: String, _ text: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: name).font(.system(size: 13, weight: .semibold))
            caption(text)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 7, weight: .medium, design: .monospaced))
            .tracking(0.6)
            .opacity(0.7)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// Ayracın içindeki dikey ilerleme çizgisi.
private struct ProgressTrack: View {
    var value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottom) {
                Capsule().fill(BookmarkRibbon.ink.opacity(0.18))
                Capsule().fill(BookmarkRibbon.ink)
                    .frame(height: max(g.size.width, g.size.height * value))
            }
        }
    }
}

/// Altında V kesiği olan şerit.
struct RibbonShape: Shape {
    var tail: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let t = min(tail, rect.height)
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - t))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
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
