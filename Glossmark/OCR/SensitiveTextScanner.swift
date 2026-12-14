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

    /// Kart numarası: 13–19 hane, gerçek bir kart başlangıcı (IIN) ve Luhn.
    /// - Ayraçsız uzun dizide her pencere denenir (kart uzun bir dizinin içine gizlenemez).
    /// - Gruplu dizide ("4111 1111 …") sadece grup sınırlarında başlayıp biten pencereler denenir.
    /// - Bütün grupları yıl olan diziler (grafik ekseni: "2000 2005 2010 2015") kart sayılmaz.
    static func containsCardNumber(_ text: String) -> Bool {
        guard let re = try? NSRegularExpression(pattern: #"\d(?:[ \-]?\d)+"#) else { return false }
        let range = NSRange(text.startIndex..., in: text)
        for m in re.matches(in: text, range: range) {
            guard let r = Range(m.range, in: text) else { continue }
            let groups = text[r].split(whereSeparator: { $0 == " " || $0 == "-" })
                .map { $0.compactMap(\.wholeNumberValue) }
            if groups.count == 1 {
                let d = groups[0]
                guard d.count >= 13 else { continue }
                for length in 13...min(19, d.count) {
                    for start in 0...(d.count - length) where isCard(Array(d[start..<(start + length)])) {
                        return true
                    }
                }
            } else {
                for i in groups.indices {
                    var window: [Int] = []
                    for j in i..<groups.count {
                        window += groups[j]
                        if window.count > 19 { break }
                        guard window.count >= 13, isCard(window) else { continue }
                        if groups[i...j].allSatisfy(isYear) { continue }
                        return true
                    }
                }
            }
        }
        return false
    }

    static func isCard(_ d: [Int]) -> Bool {
        (13...19).contains(d.count) && hasCardPrefix(d) && luhn(d)
    }

    /// Visa 4, Mastercard 51–55 / 2221–2720, Amex 34/37, Diners 30/36/38, Discover/UnionPay 6, JCB 35.
    static func hasCardPrefix(_ d: [Int]) -> Bool {
        guard d.count >= 4 else { return false }
        let two = d[0] * 10 + d[1]
        let four = d[0] * 1000 + d[1] * 100 + d[2] * 10 + d[3]
        switch d[0] {
        case 4, 6: return true
        case 5: return (51...55).contains(two)
        case 3: return [30, 34, 35, 36, 37, 38].contains(two)
        case 2: return (2221...2720).contains(four)
        default: return false
        }
    }

    private static func isYear(_ g: [Int]) -> Bool {
        guard g.count == 4 else { return false }
        let v = g.reduce(0) { $0 * 10 + $1 }
        return (1800...2100).contains(v)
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
