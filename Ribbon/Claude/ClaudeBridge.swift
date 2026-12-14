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
        case .notFound: "claude bulunamadı. Claude Code'u kur."
        case .notLoggedIn: "Claude'a giriş yapılmamış. Terminalde `claude` çalıştırıp giriş yap."
        case .rateLimited: "Claude kullanım limiti doldu. Biraz sonra tekrar dene."
        case .timeout: "Claude 20 sn içinde cevap vermedi."
        case .sensitiveContent: "Bu sayfada gizli bilgi algılandı. Claude'a gönderilmedi."
        case .invalidResponse: "Claude'un cevabı okunamadı. Tekrar sor."
        case .failed(let why): "Claude hatası: \(why)"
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
