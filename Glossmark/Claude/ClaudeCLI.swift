import Foundation
import os

private let log = Logger(subsystem: "com.berkayermis.glossmark", category: "ClaudeCLI")

/// `claude` CLI'ı bulur, kullanıcının ayarlarından izole çalıştırır ve sağlığını kontrol eder.
enum ClaudeCLI {

    // MARK: - İzolasyon

    /// Kullanıcının CLAUDE.md, hook, plugin, MCP ve ayar dosyalarını yüklemeyen bayraklar.
    /// Hepsi `claude --help` (2.1.346) çıktısıyla doğrulandı:
    /// - `--safe-mode`: CLAUDE.md, skill, plugin, hook, MCP, özel komut/agent kapalı; OAuth (abonelik) çalışır.
    ///   (`--bare` kullanılmaz: OAuth'u okumaz, sadece API anahtarı kabul eder.)
    /// - `--setting-sources ""`: user/project/local settings dosyaları yüklenmez.
    /// - `--strict-mcp-config` + boş `--mcp-config`: hiçbir MCP sunucusu yüklenmez.
    /// - `--tools ""`: yerleşik araç yok.
    /// - `--permission-prompts none`: izin isteyecek her şey otomatik reddedilir.
    /// - `--no-session-persistence`: oturum diske yazılmaz.
    /// Sonuç: Claude dosya okuyamaz, komut çalıştıramaz, web'e çıkamaz. Sadece gönderilen metni görür.
    static let isolationArguments: [String] = [
        "--safe-mode",
        "--setting-sources", "",
        "--strict-mcp-config",
        "--mcp-config", #"{"mcpServers":{}}"#,
        "--tools", "",
        "--permission-prompts", "none",
        "--no-session-persistence",
    ]

    // MARK: - Bulma

    /// Sıra: ayarlardaki yol → `zsh -lc` → bilinen yollar → `zsh -ic` (son çare).
    static func locate() async -> String? {
        let fm = FileManager.default
        if let custom = Settings.claudePath, fm.isExecutableFile(atPath: custom) { return custom }

        if let p = await shellLookup(flags: "-lc"), fm.isExecutableFile(atPath: p) { return p }

        let home = fm.homeDirectoryForCurrentUser.path
        let known = [
            "\(home)/.local/bin/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
            "\(home)/.claude/local/claude",
        ]
        if let p = known.first(where: { fm.isExecutableFile(atPath: $0) }) { return p }

        if let p = await shellLookup(flags: "-ic"), fm.isExecutableFile(atPath: p) { return p }
        return nil
    }

    private static func shellLookup(flags: String) async -> String? {
        guard let r = try? await ProcessRunner.run("/bin/zsh", arguments: [flags, "command -v claude"], timeout: 5),
              r.exitCode == 0 else { return nil }
        // Etkileşimli shell başka satırlar da basabilir; mutlak yol olan son satırı al.
        return r.stdoutString
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { $0.hasPrefix("/") }
    }

    // MARK: - Sağlık kontrolü

    struct Health: Sendable, Equatable {
        enum Stage: Sendable, Equatable { case notFound, notLoggedIn, requestFailed(String), ok }
        var stage: Stage
        var path: String?
        var version: String?
        var latency: TimeInterval?

        var isOK: Bool { stage == .ok }

        var summary: String {
            switch stage {
            case .notFound: "claude bulunamadı. Claude Code'u kur."
            case .notLoggedIn: "claude giriş yapılmamış. Terminalde `claude` çalıştırıp giriş yap."
            case .requestFailed(let why): "Test isteği başarısız: \(why)"
            case .ok:
                "claude hazır" + (version.map { " (\($0))" } ?? "")
                    + (latency.map { String(format: ", test %.1f sn", $0) } ?? "")
            }
        }
    }

    /// 1) binary'yi bul 2) sürüm 3) `auth status` 4) izole kısa test isteği.
    static func checkHealth() async -> Health {
        guard let path = await locate() else { return Health(stage: .notFound) }
        var health = Health(stage: .ok, path: path)

        if let r = try? await ProcessRunner.run(path, arguments: ["--version"], timeout: 10), r.exitCode == 0 {
            health.version = r.stdoutString.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        log.info("claude at \(path, privacy: .public), version \(health.version ?? "?", privacy: .public)")

        if let r = try? await ProcessRunner.run(path, arguments: ["auth", "status"], timeout: 10),
           parseLoggedIn(r.stdout) == false {
            health.stage = .notLoggedIn
            return health
        }

        let cwd = Settings.claudeWorkingDirectory
        try? FileManager.default.createDirectory(at: cwd, withIntermediateDirectories: true)

        let args = ["-p", "--output-format", "json", "--model", "haiku",
                    "--system-prompt", "You are a connectivity check. Follow the instruction exactly."]
            + isolationArguments
        let start = Date()
        do {
            let r = try await ProcessRunner.run(
                path, arguments: args, stdin: Data("Reply with exactly: pong".utf8),
                currentDirectory: cwd, timeout: 20)
            health.latency = Date().timeIntervalSince(start)
            if r.timedOut {
                health.stage = .requestFailed("20 sn içinde cevap gelmedi")
            } else {
                switch parseTestResult(r.stdout) {
                case .success: break
                case .failure(let why):
                    let err = r.stderrString.trimmingCharacters(in: .whitespacesAndNewlines)
                    health.stage = .requestFailed(err.isEmpty ? why.message : "\(why.message) — \(err.prefix(200))")
                }
            }
        } catch {
            health.stage = .requestFailed(error.localizedDescription)
        }
        return health
    }

    // MARK: - Ayrıştırma (birim testli)

    /// `claude auth status` JSON'ı. Ayrıştırılamazsa `nil` (bilinmiyor).
    static func parseLoggedIn(_ data: Data) -> Bool? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj["loggedIn"] as? Bool
    }

    struct TestFailure: Error, Equatable { var message: String }

    /// `--output-format json` sonucu. Cevap tam olarak "pong" olmalı.
    /// Fazladan metin varsa kullanıcı hook'u veya CLAUDE.md cevaba karışmış demektir.
    static func parseTestResult(_ data: Data) -> Result<Void, TestFailure> {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(TestFailure(message: "çıktı JSON değil"))
        }
        if obj["is_error"] as? Bool == true {
            let text = (obj["result"] as? String) ?? (obj["subtype"] as? String) ?? "bilinmeyen hata"
            return .failure(TestFailure(message: text))
        }
        let result = (obj["result"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard result.lowercased().trimmingCharacters(in: .punctuationCharacters) == "pong" else {
            return .failure(TestFailure(message: "beklenmeyen cevap: \(result.prefix(120))"))
        }
        return .success(())
    }
}
