import Foundation

/// Bir alt süreci çalıştırır, çıktısını toplar ve zaman aşımı uygular.
struct ProcessResult: Sendable {
    var exitCode: Int32
    var stdout: Data
    var stderr: Data
    var timedOut: Bool

    var stdoutString: String { String(decoding: stdout, as: UTF8.self) }
    var stderrString: String { String(decoding: stderr, as: UTF8.self) }
}

enum ProcessRunner {
    /// GUI uygulamaları shell ortamını almaz. Alt süreçler için temiz bir ortam kurar.
    /// İç içe Claude Code oturumu sanılmasın diye `CLAUDECODE` / `CLAUDE_CODE_*` değişkenleri atılır.
    /// Alt süreçlere sadece izin listesindeki değişkenler geçer (varsayılan: reddet).
    /// Glossmark bir terminalden veya Paradev'den açılırsa onların değişkenleri (CLAUDE_*, SUPERSET_*,
    /// token'lar, hook adresleri) `claude` sürecine sızmaz. Sızarsa o araçlar `claude`'u kendi ajanı sanar.
    nonisolated static let allowedEnvironmentKeys: Set<String> = [
        "HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "__CF_USER_TEXT_ENCODING",
    ]

    static func cleanEnvironment(from source: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = source.filter { allowedEnvironmentKeys.contains($0.key) || $0.key.hasPrefix("LC_") }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        env["HOME"] = home
        env["PATH"] = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin",
                       "/usr/bin", "/bin", "/usr/sbin", "/sbin"].joined(separator: ":")
        return env
    }

    static func run(
        _ executable: String,
        arguments: [String],
        stdin: Data? = nil,
        currentDirectory: URL? = nil,
        timeout: TimeInterval = 20
    ) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.environment = cleanEnvironment()
            if let currentDirectory { process.currentDirectoryURL = currentDirectory }

            let outPipe = Pipe(), errPipe = Pipe(), inPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe
            process.standardInput = stdin == nil ? FileHandle.nullDevice : inPipe

            let buffers = Buffers()
            outPipe.fileHandleForReading.readabilityHandler = { h in buffers.appendOut(h.availableData) }
            errPipe.fileHandleForReading.readabilityHandler = { h in buffers.appendErr(h.availableData) }

            process.terminationHandler = { p in
                outPipe.fileHandleForReading.readabilityHandler = nil
                errPipe.fileHandleForReading.readabilityHandler = nil
                buffers.appendOut(outPipe.fileHandleForReading.readDataToEndOfFile())
                buffers.appendErr(errPipe.fileHandleForReading.readDataToEndOfFile())
                let (out, err, timedOut) = buffers.snapshot()
                continuation.resume(returning: ProcessResult(
                    exitCode: p.terminationStatus, stdout: out, stderr: err, timedOut: timedOut))
            }

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
                return
            }

            if let stdin {
                inPipe.fileHandleForWriting.write(stdin)
                try? inPipe.fileHandleForWriting.close()
            }

            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if process.isRunning {
                    buffers.markTimedOut()
                    process.terminate()
                }
            }
        }
    }

    private final class Buffers: @unchecked Sendable {
        private let lock = NSLock()
        private var out = Data(), err = Data(), timedOut = false
        func appendOut(_ d: Data) { lock.withLock { out.append(d) } }
        func appendErr(_ d: Data) { lock.withLock { err.append(d) } }
        func markTimedOut() { lock.withLock { timedOut = true } }
        func snapshot() -> (Data, Data, Bool) { lock.withLock { (out, err, timedOut) } }
    }
}
