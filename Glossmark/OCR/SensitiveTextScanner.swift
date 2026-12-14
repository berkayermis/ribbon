import Foundation

/// Metinde gizli bilgi kalıbı var mı? Varsa o sayfa Claude'a gönderilmez (SECURITY.md §3).
/// Yanlış pozitif kabul edilebilir; yanlış negatif değil.
enum SensitiveTextScanner {
    private static let patterns: [String] = [
        #"sk-[A-Za-z0-9_\-]{20,}"#,                         // Anthropic / OpenAI anahtarı
        #"\bAKIA[0-9A-Z]{16}\b"#,                            // AWS erişim anahtarı
        #"\bgh[pousr]_[A-Za-z0-9]{30,}"#,                    // GitHub token
        #"\bxox[abprs]-[A-Za-z0-9\-]{10,}"#,                 // Slack token
        #"\bAIza[0-9A-Za-z_\-]{35}\b"#,                      // Google API anahtarı
        #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#,              // özel anahtar
        #"\beyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\."#, // JWT
        #"(?i)\b(password|passwd|passcode|pwd|şifre|parola)\s*[:=]\s*\S+"#,
        // Giriş / hesap sayfası işaretleri. "Show password" açıkken şifre ekranda düz yazıdır.
        // Bir kitapta "password" kelimesi geçerse yanlış pozitif olur; bu kabul edilebilir.
        #"(?i)\b(passwords?|passcode|şifre(?:ni|niz)?|parola|one[- ]time code|verification code|doğrulama kodu)\b"#,
        #"(?i)\b(sign[- ]?in|log[- ]?in|giriş yap)\b.*\b(e-?mail|account|hesap)\b"#,
        #"(?i)\b(api[_\- ]?key|secret|token)\s*[:=]\s*\S{8,}"#,
    ]

    private static let regexes: [NSRegularExpression] = patterns.compactMap {
        try? NSRegularExpression(pattern: $0)
    }

    static func containsSensitive(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        if regexes.contains(where: { $0.firstMatch(in: text, range: range) != nil }) { return true }
        return containsCardNumber(text)
    }

    /// Rakam ve ayraç (boşluk/tire) dizilerinde her 13–19 haneli ardışık pencereyi Luhn ile dener.
    /// Uzun dizilerde de kart numarası gizlenemez.
    static func containsCardNumber(_ text: String) -> Bool {
        guard let re = try? NSRegularExpression(pattern: #"\d(?:[ \-]?\d)+"#) else { return false }
        let range = NSRange(text.startIndex..., in: text)
        for m in re.matches(in: text, range: range) {
            guard let r = Range(m.range, in: text) else { continue }
            let digits = text[r].compactMap(\.wholeNumberValue)
            guard digits.count >= 13 else { continue }
            for length in 13...min(19, digits.count) {
                for start in 0...(digits.count - length) where luhn(Array(digits[start..<(start + length)])) {
                    return true
                }
            }
        }
        return false
    }

    static func luhn(_ digits: [Int]) -> Bool {
        var sum = 0
        for (i, d) in digits.reversed().enumerated() {
            if i % 2 == 1 {
                let x = d * 2
                sum += x > 9 ? x - 9 : x
            } else {
                sum += d
            }
        }
        return sum % 10 == 0
    }
}
