import Foundation

/// Claude'a erişim. v1: `CLIBridge` (kullanıcının `claude` CLI'ı). İleride: `APIBridge` (PLAN §5).
protocol ClaudeBridge: Sendable {
    func ask(_ prompt: String) async throws -> Gloss
    /// Sayfa değişince bağlamı sıfırla.
    func resetContext() async
    /// İlk soru beklemesin diye süreci önceden başlat.
    func prewarm() async
}

enum ClaudeError: Error, Equatable {
    case notFound
    case notLoggedIn
    case rateLimited
    case timeout
    case sensitiveContent
    case invalidResponse
    case failed(String)

    /// Kartta gösterilen açık mesaj (PLAN §5.7).
    var userMessage: String {
        switch self {
        case .notFound: L("claude not found. Install Claude Code.")
        case .notLoggedIn: L("Not logged in to Claude. Run `claude` in Terminal and log in.")
        case .rateLimited: L("Claude usage limit reached. Try again later.")
        case .timeout: L("Claude did not answer within 20 s.")
        case .sensitiveContent: L("Sensitive content on this page. Nothing was sent to Claude.")
        case .invalidResponse: L("Couldn't read Claude's answer. Ask again.")
        case .failed(let why): L("Claude error: \(why)")
        }
    }

    /// CLI'ın hata metninden tür çıkarır.
    static func classify(_ text: String) -> ClaudeError {
        let t = text.lowercased()
        if t.contains("/login") || t.contains("not logged in") || t.contains("invalid api key")
            || t.contains("oauth") || t.contains("authentication") {
            return .notLoggedIn
        }
        if t.contains("rate limit") || t.contains("usage limit") || t.contains("limit reached")
            || t.contains("quota") || t.contains("overloaded") {
            return .rateLimited
        }
        return .failed(String(text.prefix(160)))
    }
}
