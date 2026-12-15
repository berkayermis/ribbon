import Foundation
import os

private let log = Logger(subsystem: "com.berkayermis.ribbon", category: "CLIBridge")

/// Kalıcı `claude -p --input-format stream-json --output-format stream-json` süreci (PLAN §5.2).
/// Bir istek bir anda; cevap `result` olayındaki `structured_output`'tan okunur.
final class CLISession: @unchecked Sendable {
    struct ResultEvent: Sendable {
        var isError: Bool
        var text: String?
        var structured: Data?
    }

    enum SessionError: Error { case exited(String), busy, timeout }

    private let process = Process()
    private let stdin: FileHandle
    private let lock = NSLock()
    private var buffer = Data()
    private var stderrTail = Data()
    private var pending: CheckedContinuation<ResultEvent, Error>?
    /// Bekleyen isteğin kimliği. Zaman aşımı sadece kendi isteğini bitirebilir.
    private var pendingID = 0
    private var exited = false
    private(set) var useCount = 0

    init(executable: String, arguments: [String], workingDirectory: URL) throws {
        let inPipe = Pipe(), outPipe = Pipe(), errPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = ProcessRunner.cleanEnvironment()
        process.currentDirectoryURL = workingDirectory
        process.standardInput = inPipe
        process.standardOutput = outPipe
        process.standardError = errPipe
        stdin = inPipe.fileHandleForWriting

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] h in self?.received(h.availableData) }
        errPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard let self, !d.isEmpty else { return }
            self.lock.withLock {
                self.stderrTail.append(d)
                if self.stderrTail.count > 4096 { self.stderrTail = self.stderrTail.suffix(2048) }
            }
        }
        process.terminationHandler = { [weak self] _ in
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            self?.didExit()
        }
        try process.run()
    }

    var isAlive: Bool { lock.withLock { !exited } && process.isRunning }

    func send(_ text: String, timeout: Duration) async throws -> ResultEvent {
        let message: [String: Any] = [
            "type": "user",
            "message": ["role": "user", "content": [["type": "text", "text": text]]],
        ]
        var line = try JSONSerialization.data(withJSONObject: message)
        line.append(0x0A)

        return try await withCheckedThrowingContinuation { (c: CheckedContinuation<ResultEvent, Error>) in
            let requestID: Int? = lock.withLock {
                guard pending == nil, !exited else { return nil }
                pending = c
                pendingID += 1
                useCount += 1
                return pendingID
            }
            guard let requestID else {
                c.resume(throwing: SessionError.busy)
                return
            }
            do {
                try stdin.write(contentsOf: line)
            } catch {
                finish(.failure(SessionError.exited("stdin: \(error.localizedDescription)")))
                return
            }
            Task { [weak self] in
                try? await Task.sleep(for: timeout)
                guard let self else { return }
                if self.finish(.failure(SessionError.timeout), onlyID: requestID) { self.terminate() }
            }
        }
    }

    func terminate() {
        if process.isRunning { process.terminate() }
    }

    // MARK: - Çıktı

    private func received(_ data: Data) {
        guard !data.isEmpty else { return }
        var lines: [Data] = []
        lock.withLock {
            buffer.append(data)
            while let nl = buffer.firstIndex(of: 0x0A) {
                lines.append(buffer[buffer.startIndex..<nl])
                buffer.removeSubrange(buffer.startIndex...nl)
            }
        }
        for line in lines {
            guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  obj["type"] as? String == "result" else { continue }
            let structured = obj["structured_output"].flatMap { o -> Data? in
                guard !(o is NSNull) else { return nil }
                return try? JSONSerialization.data(withJSONObject: o)
            }
            finish(.success(ResultEvent(isError: obj["is_error"] as? Bool ?? false,
                                        text: obj["result"] as? String, structured: structured)))
        }
    }

    private func didExit() {
        let tail = lock.withLock { () -> String in
            exited = true
            return String(decoding: stderrTail, as: UTF8.self)
        }
        finish(.failure(SessionError.exited(tail.trimmingCharacters(in: .whitespacesAndNewlines))))
    }

    @discardableResult
    private func finish(_ result: Result<ResultEvent, Error>, onlyID: Int? = nil) -> Bool {
        let c: CheckedContinuation<ResultEvent, Error>? = lock.withLock {
            if let onlyID, onlyID != pendingID { return nil }   // eski isteğin zamanlayıcısı
            defer { pending = nil }
            return pending
        }
        guard let c else { return false }
        c.resume(with: result)
        return true
    }
}

/// `ask` kanalı. Sayfa değişince veya 10 sorudan sonra süreç yenilenir; yedek süreç önceden ısıtılır.
actor CLIBridge: ClaudeBridge {
    static let maxQuestionsPerSession = 10
    static let timeout: Duration = .seconds(20)

    private let model: String
    private var executable: String?
    private var current: CLISession?
    private var spare: CLISession?

    init(model: String = "haiku") {
        self.model = model
    }

    private var arguments: [String] {
        ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
         "--model", model, "--effort", "low",
         "--system-prompt", Prompts.system,
         "--json-schema", Schemas.glossJSON]
            + ClaudeCLI.isolationArguments
    }

    private func makeSession() async throws -> CLISession {
        if executable == nil { executable = await ClaudeCLI.locate() }
        guard let executable else { throw ClaudeError.notFound }
        let cwd = Settings.claudeWorkingDirectory
        try? FileManager.default.createDirectory(at: cwd, withIntermediateDirectories: true)
        return try CLISession(executable: executable, arguments: arguments, workingDirectory: cwd)
    }

    func prewarm() async {
        if spare == nil || spare?.isAlive == false { spare = try? await makeSession() }
    }

    func resetContext() async {
        current?.terminate()
        current = nil
        await prewarm()
    }

    private func takeSession() async throws -> CLISession {
        if let c = current, c.isAlive, c.useCount < Self.maxQuestionsPerSession { return c }
        current?.terminate()
        if let s = spare, s.isAlive {
            current = s
        } else {
            current = try await makeSession()
        }
        spare = nil
        Task { await self.prewarm() }
        return current!
    }

    func ask(_ prompt: String) async throws -> Gloss {
        // Son kontrol: gizli bilgi içeren metin hiçbir koşulda gönderilmez.
        guard !SensitiveTextScanner.containsSensitive(prompt) else { throw ClaudeError.sensitiveContent }

        let session = try await takeSession()
        var message = prompt
        for attempt in 0..<2 {
            let event: CLISession.ResultEvent
            do {
                event = try await session.send(message, timeout: Self.timeout)
            } catch CLISession.SessionError.timeout {
                current = nil
                throw ClaudeError.timeout
            } catch CLISession.SessionError.exited(let stderr) {
                current = nil
                log.error("claude exited: \(stderr.prefix(300), privacy: .public)")
                throw ClaudeError.classify(stderr.isEmpty ? L("process exited") : stderr)
            }
            if event.isError { throw ClaudeError.classify(event.text ?? "bilinmeyen hata") }
            if let gloss = Self.decode(event), gloss.isValid { return gloss }
            log.notice("invalid gloss (attempt \(attempt + 1)); retrying once")
            message = Prompts.retry
        }
        throw ClaudeError.invalidResponse
    }

    static func decode(_ event: CLISession.ResultEvent) -> Gloss? {
        if let data = event.structured, let g = try? JSONDecoder().decode(Gloss.self, from: data) { return g }
        // Yedek: metin cevabının içindeki JSON.
        guard let text = event.text, let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}")
        else { return nil }
        return try? JSONDecoder().decode(Gloss.self, from: Data(text[start...end].utf8))
    }
}
