import SwiftUI

/// İlk açılış: her adımda tek konu, tek düğme. Üstte pencereden sarkan sarı ayraç adımı gösterir.
/// Sıra: hoş geldin → ekran kaydı → mikrofon + konuşma tanıma → (sorun varsa) Claude → nasıl kullanılır.
struct PermissionsView: View {
    @Bindable var state: AppState
    var onClose: () -> Void

    enum Step: Int, CaseIterable { case welcome, screen, voice, claude, howTo }

    @State private var step: Step
    @State private var talkRecorder = TalkKeyRecorder()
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
            title: L("Ask about anything that stops you."),
            text: String(format: L("When a name, place or idea in Kindle stops you, hold %@ and ask. Ribbon marks it on the page and drops the answer from the notch."), Settings.talkKey.shortName),
            note: nil
        ) {
            PrimaryButton(L("Let's start")) { advance() }
        }
    }

    private var screen: some View {
        StepBody(
            title: L("So I can see your page"),
            text: L("Ribbon looks only at the Kindle window. Other windows, passwords and files stay unseen. Nothing is recorded."),
            note: screenNote
        ) {
            if screenGranted {
                PrimaryButton(L("Continue")) { advance() }
            } else if state.permissions.screenRecordingRequested {
                PrimaryButton(L("Restart Ribbon")) { state.relaunch() }
            } else {
                PrimaryButton(L("Allow Screen Recording")) {
                    Task { await state.permissions.request(.screenRecording) }
                }
            }
        }
    }

    private var screenNote: String? {
        guard !screenGranted, state.permissions.screenRecordingRequested else { return nil }
        return L("After you turn on Ribbon in System Settings, restart the app. macOS applies this permission only after a restart.")
    }

    private var voice: some View {
        StepBody(
            title: L("So I can hear your question"),
            text: String(format: L("The microphone is on only while you hold %@. Your voice becomes text on this Mac and is sent nowhere."), Settings.talkKey.shortName),
            note: voiceDenied ? L("Permission was denied before. The button opens System Settings.") : nil
        ) {
            if voiceGranted {
                PrimaryButton(L("Continue")) { advance() }
            } else {
                PrimaryButton(L("Turn on the microphone")) {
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
            title: L("I can't reach Claude"),
            text: L("Answers come from the claude command on this Mac. Type claude in Terminal once, log in, then try again."),
            note: state.claudeHealth?.summary
        ) {
            if state.isCheckingClaude {
                ProgressView().controlSize(.small).frame(height: 40)
            } else {
                PrimaryButton(L("Try again")) { Task { await state.checkClaude() } }
                Button(L("Skip for now")) { advance() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .opacity(0.55)
                    .padding(.top, 10)
            }
        }
    }

    private var howTo: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("You're ready."))
                .font(.system(size: 30, weight: .semibold, design: .serif))
                .padding(.bottom, 22)
            HowToRow(number: 1) {
                Text(AttributedString(localized: "Hold **\(talkRecorder.current.shortName)** in Kindle"))
            }
            HowToRow(number: 2) {
                Text(AttributedString(localized: "Ask: *\u{201C}Where is Las Vegas?\u{201D}*"))
            }
            HowToRow(number: 3) {
                Text(L("Let go. The answer drops from the notch."))
            }
            Text(L("Esc closes the card. Turning the page closes it too."))
                .font(.system(size: 12))
                .opacity(0.5)
                .padding(.top, 14)
                .padding(.bottom, 18)
            Text(L("TALK KEY"))
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .tracking(1.2)
                .opacity(0.5)
                .padding(.bottom, 8)
            TalkKeyField(recorder: talkRecorder)
            Spacer(minLength: 0)
            HStack {
                PrimaryButton(L("Done"), action: onClose)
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
