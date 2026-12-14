@preconcurrency import AVFoundation
import Speech
import os

private let log = Logger(subsystem: "com.berkayermis.glossmark", category: "AnalyzerSession")

/// macOS 26'nın yeni cihaz üstü konuşma tanıması (`SpeechAnalyzer` + `SpeechTranscriber`).
/// Eski `SFSpeechRecognizer`'dan belirgin şekilde daha doğru. Ses cihazdan çıkmaz.
/// Model hazır değilse `SpeechService` eski tanıyıcıya düşer.
@available(macOS 26.0, *)
@MainActor
final class AnalyzerSession {
    static let locale = Locale(identifier: "en-US")
    private(set) static var format: AVAudioFormat?
    static var isReady: Bool { format != nil }

    /// Uygulama açılırken bir kez: İngilizce modeli yoksa Apple'dan indirir (sadece model gelir,
    /// hiçbir veri gitmez), sonra analiz biçimini önbelleğe alır.
    static func prepare() async {
        let probe = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        var status = await AssetInventory.status(forModules: [probe])
        if status == .supported || status == .downloading {
            log.info("downloading speech model")
            do {
                try await AssetInventory.assetInstallationRequest(supporting: [probe])?.downloadAndInstall()
            } catch {
                log.error("speech model download failed: \(error.localizedDescription, privacy: .public)")
            }
            status = await AssetInventory.status(forModules: [probe])
        }
        guard status == .installed else {
            log.info("speech model not installed; using SFSpeechRecognizer")
            return
        }
        format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [probe])
        log.info("speech analyzer ready")
    }

    let continuation: AsyncStream<AnalyzerInput>.Continuation
    var onText: ((String) -> Void)?

    private let transcriber: SpeechTranscriber
    private let analyzer: SpeechAnalyzer
    private var resultsTask: Task<Void, Never>?
    private var finalized = ""
    private var volatile = ""

    var text: String { Self.join(finalized, volatile) }

    init(contextualStrings: [String]) {
        transcriber = SpeechTranscriber(locale: Self.locale, transcriptionOptions: [],
                                        reportingOptions: [.volatileResults, .fastResults],
                                        attributeOptions: [])
        analyzer = SpeechAnalyzer(modules: [transcriber],
                                  options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        self.continuation = continuation

        let context = AnalysisContext()
        context.contextualStrings[.general] = Array(contextualStrings.prefix(100))
        // Bu sıradan önce gelen ses akışta bekler; ilk kelime kaybolmaz.
        Task { [analyzer] in
            do {
                try await analyzer.setContext(context)
                try await analyzer.start(inputSequence: stream)
            } catch {
                log.error("analyzer start failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        resultsTask = Task { [weak self, transcriber] in
            do {
                for try await result in transcriber.results {
                    self?.receive(String(result.text.characters), isFinal: result.isFinal)
                }
            } catch {
                log.info("results ended: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func receive(_ text: String, isFinal: Bool) {
        if isFinal {
            finalized = Self.join(finalized, text)
            volatile = ""
        } else {
            volatile = text
        }
        onText?(self.text)
    }

    /// Ses bitti: son sonuçları bekler (en çok 1 sn) ve metni döndürür.
    func finish() async -> String {
        continuation.finish()
        do {
            try await analyzer.finalizeAndFinishThroughEndOfInput()
        } catch {
            log.info("finalize failed: \(error.localizedDescription, privacy: .public)")
        }
        let results = resultsTask
        let timeout = Task { try? await Task.sleep(for: .seconds(1)); results?.cancel() }
        await results?.value
        timeout.cancel()
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func cancel() {
        continuation.finish()
        resultsTask?.cancel()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }

    nonisolated static func join(_ a: String, _ b: String) -> String {
        [a, b].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Mikrofon biçiminden modelin biçimine (16 kHz, mono, Int16) çevirip akışa yazan ses alıcısı.
    /// Ses iş parçacığında çalışır; bu yüzden nonisolated.
    nonisolated static func makeSink(_ continuation: AsyncStream<AnalyzerInput>.Continuation,
                                     from source: AVAudioFormat, to target: AVAudioFormat)
        -> @Sendable (AVAudioPCMBuffer) -> Void {
        let converter = AVAudioConverter(from: source, to: target)
        return { buffer in
            guard let converter else { return }
            let ratio = target.sampleRate / source.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            nonisolated(unsafe) let input = buffer
            let fed = FedFlag()
            var error: NSError?
            converter.convert(to: out, error: &error) { _, status in
                if fed.value {
                    status.pointee = .noDataNow
                    return nil
                }
                fed.value = true
                status.pointee = .haveData
                return input
            }
            if error == nil, out.frameLength > 0 {
                continuation.yield(AnalyzerInput(buffer: out))
            }
        }
    }
}

private final class FedFlag: @unchecked Sendable { var value = false }
