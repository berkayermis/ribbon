import AppKit
import os

private let log = Logger(subsystem: "com.berkayermis.glossmark", category: "WebKindleLocator")

/// Tarayıcıda açık Kindle web okuyucusunu (read.amazon.*) bulur.
///
/// Güvenlik:
/// - Sadece çalışan, desteklenen tarayıcılara sorulur. Kapalı tarayıcı başlatılmaz.
/// - Adres filtresi AppleScript'in içinde çalışır. Kindle olmayan sekmelerin adresi, başlığı
///   veya içeriği tarayıcıdan dışarı hiç çıkmaz.
/// - Dönen adres Swift tarafında `KindleURLPolicy` ile bir kez daha, sıkı biçimde denetlenir.
enum WebKindleLocator {

    enum Dialect: Sendable { case safari, chromium }

    struct Browser: Sendable {
        var bundleID: String
        var name: String
        var dialect: Dialect
    }

    /// Firefox desteklenmez: AppleScript ile sekme adresi vermez.
    /// Arc desteklenmez: sekme başlıkları sol kenar çubuğunda; üstten kırpma onları temizlemez.
    static let supportedBrowsers: [Browser] = [
        Browser(bundleID: "com.apple.Safari", name: "Safari", dialect: .safari),
        Browser(bundleID: "com.apple.SafariTechnologyPreview", name: "Safari Technology Preview", dialect: .safari),
        Browser(bundleID: "com.google.Chrome", name: "Google Chrome", dialect: .chromium),
        Browser(bundleID: "com.brave.Browser", name: "Brave", dialect: .chromium),
        Browser(bundleID: "com.microsoft.edgemac", name: "Microsoft Edge", dialect: .chromium),
    ]

    static func browser(bundleID: String) -> Browser? {
        supportedBrowsers.first { $0.bundleID == bundleID }
    }

    /// Kindle sekmesi açık bir tarayıcı penceresi. `bounds` global, orijin sol üst (CG ile aynı).
    struct Match: Sendable, Equatable {
        var browserBundleID: String
        var url: String
        var bounds: CGRect
    }

    enum LookupError: Error, Equatable {
        /// Kullanıcı Glossmark'a bu tarayıcıyı kontrol izni vermedi (AppleScript hata -1743).
        case automationDenied(browser: String)
        case failed(browser: String)
    }

    struct Result: Sendable {
        var matches: [Match] = []
        var errors: [LookupError] = []
    }

    static func runningSupportedBrowsers() -> [Browser] {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return supportedBrowsers.filter { running.contains($0.bundleID) }
    }

    static func lookup(in browsers: [Browser]) async -> Result {
        var result = Result()
        for browser in browsers {
            do {
                let output = try await runScript(script(for: browser))
                result.matches += parse(output, browserBundleID: browser.bundleID)
            } catch let error as LookupError {
                result.errors.append(error)
            } catch {
                result.errors.append(.failed(browser: browser.name))
            }
        }
        return result
    }

    // MARK: - AppleScript

    /// Her pencerenin görünen sekmesine bakar. Sadece `https://read.amazon.` ile başlayanları döndürür.
    /// Satır biçimi: `URL<TAB>x1,y1,x2,y2`
    static func script(for browser: Browser) -> String {
        let urlExpr = browser.dialect == .safari ? "URL of current tab of w" : "URL of active tab of w"
        return """
        tell application id "\(browser.bundleID)"
            set out to ""
            repeat with w in windows
                try
                    set u to \(urlExpr)
                    if u starts with "https://read.amazon." then
                        set b to bounds of w
                        set out to out & u & tab & (item 1 of b) & "," & (item 2 of b) & "," & (item 3 of b) & "," & (item 4 of b) & linefeed
                    end if
                end try
            end repeat
            return out
        end tell
        """
    }

    private static func runScript(_ source: String) async throws -> String {
        let r = try await ProcessRunner.run("/usr/bin/osascript", arguments: ["-e", source], timeout: 5)
        if r.exitCode != 0 {
            let err = r.stderrString
            let name = source.firstMatch(of: /application id "([^"]+)"/).map { String($0.1) } ?? "?"
            let browserName = browser(bundleID: name)?.name ?? name
            if err.contains("-1743") { throw LookupError.automationDenied(browser: browserName) }
            log.error("osascript failed for \(browserName, privacy: .public): exit \(r.exitCode)")
            throw LookupError.failed(browser: browserName)
        }
        return r.stdoutString
    }

    // MARK: - Ayrıştırma (birim testli)

    static func parse(_ output: String, browserBundleID: String) -> [Match] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            guard parts.count == 2, KindleURLPolicy.isKindleReader(parts[0]) else { return nil }
            let n = parts[1].split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard n.count == 4, n[2] > n[0], n[3] > n[1] else { return nil }
            return Match(browserBundleID: browserBundleID, url: parts[0],
                         bounds: CGRect(x: n[0], y: n[1], width: n[2] - n[0], height: n[3] - n[1]))
        }
    }
}

/// Kindle web okuyucusunun adresi mi? Varsayılan cevap: hayır.
enum KindleURLPolicy {
    /// Amazon'un Kindle Cloud Reader alan adları. Tam eşleşme gerekir, alt alan adı kabul edilmez.
    static let allowedHosts: Set<String> = [
        "read.amazon.com", "read.amazon.co.uk", "read.amazon.de", "read.amazon.fr",
        "read.amazon.es", "read.amazon.it", "read.amazon.nl", "read.amazon.ca",
        "read.amazon.com.au", "read.amazon.in", "read.amazon.co.jp", "read.amazon.com.br",
        "read.amazon.com.mx", "read.amazon.com.tr",
    ]

    static func isKindleReader(_ string: String) -> Bool {
        guard let comps = URLComponents(string: string),
              comps.scheme == "https",
              comps.user == nil, comps.password == nil,
              comps.port == nil,
              let host = comps.host?.lowercased() else { return false }
        guard allowedHosts.contains(host) else { return false }
        // Giriş, hesap ve doğrulama sayfaları: alan adı doğru olsa bile yakalanmaz.
        let rest = (comps.path + "?" + (comps.query ?? "")).lowercased()
        return !blockedPathMarkers.contains { rest.contains($0) }
    }

    static let blockedPathMarkers = [
        "signin", "sign-in", "sign_in", "login", "log-in", "logout", "/ap/", "auth", "password",
        "register", "account", "mfa", "otp", "verify", "captcha", "openid", "oauth",
    ]
}
