import AppKit
import AVFoundation
import Observation
import Speech

/// Ribbon'ın istediği izinler ve durumları.
@MainActor @Observable
final class Permissions {
    enum State: Equatable {
        case granted, denied, notDetermined
        var isGranted: Bool { self == .granted }
    }

    enum Kind: CaseIterable, Identifiable {
        case screenRecording, microphone, speechRecognition, accessibility
        var id: Self { self }

        var title: String {
            switch self {
            case .screenRecording: L("Screen Recording")
            case .microphone: L("Microphone")
            case .speechRecognition: L("Speech Recognition")
            case .accessibility: L("Accessibility (optional)")
            }
        }

        var reason: String {
            switch self {
            case .screenRecording: L("To read the Kindle window.")
            case .microphone: L("To hear your question while you hold the key.")
            case .speechRecognition: L("To turn your question into text on this Mac.")
            case .accessibility: L("Only to open a card when you hover over a term.")
            }
        }

        var isRequired: Bool { self != .accessibility }

        var settingsURL: URL {
            let anchor = switch self {
            case .screenRecording: "Privacy_ScreenCapture"
            case .microphone: "Privacy_Microphone"
            case .speechRecognition: "Privacy_SpeechRecognition"
            case .accessibility: "Privacy_Accessibility"
            }
            return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
        }
    }

    private(set) var states: [Kind: State] = [:]
    /// Ekran kaydı izni verildikten sonra ScreenCaptureKit çoğu zaman yeniden başlatma ister.
    private(set) var screenRecordingRequested = false

    var allRequiredGranted: Bool {
        Kind.allCases.filter(\.isRequired).allSatisfy { states[$0]?.isGranted == true }
    }

    func refresh() {
        // macOS, ekran kaydında "reddedildi" ile "sorulmadı" ayrımını vermez.
        states[.screenRecording] = CGPreflightScreenCaptureAccess() ? .granted : .notDetermined

        states[.microphone] = switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }

        states[.speechRecognition] = switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }

        states[.accessibility] = AXIsProcessTrusted() ? .granted : .notDetermined
    }

    func request(_ kind: Kind) async {
        switch kind {
        case .screenRecording:
            screenRecordingRequested = true
            if !CGRequestScreenCaptureAccess() {
                NSWorkspace.shared.open(kind.settingsURL)
            }
        case .microphone:
            if states[.microphone] == .denied {
                NSWorkspace.shared.open(kind.settingsURL)
            } else {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
            }
        case .speechRecognition:
            if states[.speechRecognition] == .denied {
                NSWorkspace.shared.open(kind.settingsURL)
            } else {
                await Self.requestSpeechAuthorization()
            }
        case .accessibility:
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            if !AXIsProcessTrustedWithOptions(options) {
                NSWorkspace.shared.open(kind.settingsURL)
            }
        }
        refresh()
    }

    /// Geri çağrı arka planda gelir; MainActor dışında kurulur (bkz. SpeechService).
    private nonisolated static func requestSpeechAuthorization() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            SFSpeechRecognizer.requestAuthorization { _ in c.resume() }
        }
    }

    func openSettings(_ kind: Kind) {
        NSWorkspace.shared.open(kind.settingsURL)
    }
}
