import SwiftUI

/// İlk açılış: her adımda tek konu, tek düğme. Üstte pencereden sarkan sarı ayraç adımı gösterir.
/// Sıra: hoş geldin → ekran kaydı → mikrofon + konuşma tanıma → (sorun varsa) Claude → nasıl kullanılır.
struct PermissionsView: View {
    @Bindable var state: AppState
    var onClose: () -> Void

    enum Step: Int, CaseIterable { case welcome, screen, voice, claude, howTo }

    @State private var step: Step
    private let fixedStart: Bool

    init(state: AppState, onClose: @escaping () -> Void, startAt: Step? = nil) {
        self.state = state
        self.onClose = onClose
        _step = State(initialValue: startAt ?? .welcome)
        fixedStart = startAt != nil
    }

    static let size = CGSize(width: 440, height: 500)
    private static let paper = Color(red: 0.96, green: 0.94, blue: 0.9)

    private var screenGranted: Bool { state.permissions.states[.screenRecording]?.isGranted == true }
    private var voiceGranted: Bool {
        state.permissions.states[.microphone]?.isGranted == true
            && state.permissions.states[.speechRecognition]?.isGranted == true
    }
    private var claudeOK: Bool { state.claudeHealth?.isOK == true }

    /// Claude sağlamsa o adım hiç gösterilmez.
    private var steps: [Step] { Step.allCases.filter { $0 != .claude || !claudeOK } }

    var body: some View {
        ZStack(alignment: .top) {
            Color(white: 0.085).ignoresSafeArea()

            VStack(spacing: 0) {
                StepRibbon(label: ribbonLabel)
                    .padding(.bottom, 28)

                Group {
                    switch step {
                    case .welcome: welcome
                    case .screen: screen
                    case .voice: voice
                    case .claude: claude
                    case .howTo: howTo
                    }
                }
                .id(step)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 24)),
                                        removal: .opacity.combined(with: .offset(x: -24))))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.horizontal, 44)
                .padding(.bottom, 26)

                dots.padding(.bottom, 20)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(Self.paper)
        .environment(\.colorScheme, .dark)
        .onAppear { if !fixedStart { step = firstOpenStep() } }
        .task {
            // Sistem Ayarları'ndan dönüşte durumu tazele.
            while !Task.isCancelled {
                state.permissions.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onChange(of: screenGranted) { _, granted in if granted && step == .screen { advance() } }
        .onChange(of: voiceGranted) { _, granted in if granted && step == .voice { advance() } }
        .onChange(of: claudeOK) { _, ok in if ok && step == .claude { advance() } }
    }

    // MARK: Adımlar

    private var welcome: some View {
        StepBody(
            title: "Okurken takıldığın her şeyi sor.",
            text: "Kindle'da bir isme, yere ya da kavrama takılınca Shift'i basılı tut ve sor. Ribbon onu sayfada işaretler, cevabı çentikten indirir.",
            note: nil
        ) {
            PrimaryButton("Başlayalım") { advance() }
        }
    }

    private var screen: some View {
        StepBody(
            title: "Sayfanı görebilmem için",
            text: "Ribbon sadece Kindle penceresine bakar. Öteki pencereler, şifreler ve dosyalar görülmez. Hiçbir şey kaydedilmez.",
            note: screenNote
        ) {
            if screenGranted {
                PrimaryButton("Devam") { advance() }
            } else if state.permissions.screenRecordingRequested {
                PrimaryButton("Ribbon'ı yeniden başlat") { state.relaunch() }
            } else {
                PrimaryButton("Ekran Kaydı iznini ver") {
                    Task { await state.permissions.request(.screenRecording) }
                }
            }
        }
    }

    private var screenNote: String? {
        guard !screenGranted, state.permissions.screenRecordingRequested else { return nil }
        return "Sistem Ayarları'nda Ribbon'ı açtıktan sonra uygulamayı yeniden başlat. macOS bu izni ancak yeniden başlatınca verir."
    }

    private var voice: some View {
        StepBody(
            title: "Sorunu duyabilmem için",
            text: "Mikrofon sadece Shift basılıyken açılır. Sesin Mac'inde yazıya dökülür, hiçbir yere gönderilmez.",
            note: voiceDenied ? "İzin daha önce reddedilmiş. Düğme Sistem Ayarları'nı açar." : nil
        ) {
            if voiceGranted {
                PrimaryButton("Devam") { advance() }
            } else {
                PrimaryButton("Mikrofonu aç") {
                    Task {
                        await state.permissions.request(.microphone)
                        await state.permissions.request(.speechRecognition)
                    }
                }
            }
        }
    }

    private var voiceDenied: Bool {
        state.permissions.states[.microphone] == .denied || state.permissions.states[.speechRecognition] == .denied
    }

    private var claude: some View {
        StepBody(
            title: "Claude'a ulaşamadım",
            text: "Cevaplar Mac'indeki claude komutundan gelir. Terminalde bir kez claude yazıp giriş yap, sonra tekrar dene.",
            note: state.claudeHealth?.summary
        ) {
            if state.isCheckingClaude {
                ProgressView().controlSize(.small).frame(height: 40)
            } else {
                PrimaryButton("Tekrar dene") { Task { await state.checkClaude() } }
                Button("Şimdilik geç") { advance() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .opacity(0.55)
                    .padding(.top, 10)
            }
        }
    }

    private var howTo: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Hazırsın.")
                .font(.system(size: 30, weight: .semibold, design: .serif))
                .padding(.bottom, 22)
            HowToRow(number: 1) {
                Text("Kindle'da ") + Text("Shift").bold() + Text("'i basılı tut")
            }
            HowToRow(number: 2) {
                Text("Sor: ") + Text("\u{201C}Where is Las Vegas?\u{201D}").italic()
            }
            HowToRow(number: 3) {
                Text("Bırak. Cevap çentikten iner.")
            }
            Text("Kartı Esc ile kapatırsın. Sayfayı çevirince kendisi kapanır.")
                .font(.system(size: 12))
                .opacity(0.5)
                .padding(.top, 14)
            Spacer(minLength: 0)
            HStack {
                PrimaryButton("Bitti", action: onClose)
                    .keyboardShortcut(.defaultAction)
                Spacer()
            }
        }
    }

    // MARK: Yardımcılar

    private var ribbonLabel: String {
        guard let i = steps.firstIndex(of: step) else { return "" }
        return step == .howTo ? "✓" : "\(i + 1)"
    }

    private var dots: some View {
        HStack(spacing: 7) {
            ForEach(steps, id: \.self) { s in
                Capsule()
                    .fill(s == step ? BookmarkRibbon.yellow : Color.white.opacity(0.18))
                    .frame(width: s == step ? 16 : 6, height: 6)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: step)
    }

    private func advance() {
        let rest = steps.drop { $0 != step }.dropFirst()
        let next = rest.first { !isDone($0) } ?? .howTo
        withAnimation(.spring(response: 0.45, dampingFraction: 0.88)) { step = next }
    }

    private func isDone(_ s: Step) -> Bool {
        switch s {
        case .welcome: true
        case .screen: screenGranted
        case .voice: voiceGranted
        case .claude: claudeOK
        case .howTo: false
        }
    }

    /// Daha önce kurulum yapıldıysa ilk eksik adımdan başla; hepsi tamamsa kullanım adımını göster.
    private func firstOpenStep() -> Step {
        if !screenGranted && !voiceGranted { return .welcome }
        return steps.first { $0 != .welcome && !isDone($0) } ?? .howTo
    }
}

/// Pencerenin üstünden sarkan ayraç: adım numarası.
private struct StepRibbon: View {
    let label: String
    var body: some View {
        ZStack(alignment: .top) {
            RibbonShape(tail: 10)
                .fill(BookmarkRibbon.yellow)
                .frame(width: 40, height: 64)
            Text(label)
                .font(.system(size: 17, weight: .semibold, design: .serif))
                .foregroundStyle(BookmarkRibbon.ink)
                .contentTransition(.numericText())
                .padding(.top, 26)
        }
        .animation(.spring(response: 0.4), value: label)
    }
}

private struct StepBody<Actions: View>: View {
    let title: String
    let text: String
    let note: String?
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 28, weight: .semibold, design: .serif))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 14)
            Text(text)
                .font(.system(size: 14.5))
                .lineSpacing(3)
                .opacity(0.72)
                .fixedSize(horizontal: false, vertical: true)
            if let note {
                Text(note)
                    .font(.system(size: 12))
                    .foregroundStyle(BookmarkRibbon.yellow.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
            }
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 0) { actions }
        }
    }
}

private struct HowToRow<Content: View>: View {
    let number: Int
    @ViewBuilder var content: Content
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text("\(number)")
                .font(.system(size: 13, weight: .semibold, design: .serif))
                .foregroundStyle(BookmarkRibbon.ink)
                .frame(width: 22, height: 22)
                .background(BookmarkRibbon.yellow, in: Circle())
            content
                .font(.system(size: 15))
        }
        .padding(.vertical, 7)
    }
}

private struct PrimaryButton: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(BookmarkRibbon.ink)
                .padding(.horizontal, 20)
                .frame(height: 40)
                .background(BookmarkRibbon.yellow, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
