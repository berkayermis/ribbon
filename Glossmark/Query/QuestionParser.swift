import Foundation

/// Sorudan aranacak ifadeyi çıkarır (PLAN §4a).
/// "Where is Las Vegas located?" → "Las Vegas", "What does the River mean?" → "the River".
enum QuestionParser {

    /// Baştaki soru kalıpları. Uzundan kısaya sıralı.
    private static let prefixes: [String] = [
        "can you tell me about", "tell me more about", "tell me about", "what is the meaning of",
        "what's the meaning of", "what is meant by", "what do you mean by", "what does", "what do",
        "who was", "who were", "who is", "who are", "who's", "what is", "what are", "what was",
        "what were", "what's", "where is", "where are", "where was", "where's", "explain",
        "define", "meaning of", "describe",
    ]

    /// Soru kalıbından sonra gelen işaret sözcükleri: "what is that downfall" → "downfall".
    /// "the" bilerek yok: "the River" kitapta bir ad.
    private static let determiners: [String] = [
        "the word", "the term", "the phrase", "the name", "this word", "this term",
        "that", "this", "these", "those", "a", "an",
    ]

    /// Sondaki dolgu kelimeleri.
    private static let suffixes: [String] = [
        "located", "mean", "means", "refer to", "stand for", "exactly", "again", "here",
        "in this book", "on this page", "please",
    ]

    /// Soruyu temizler. Büyük/küçük harf korunur (eşleştirme normalleştirir).
    static func phrase(from question: String) -> String {
        var s = question
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "?!.,;: "))

        let lower = s.lowercased()
        if let p = prefixes.first(where: { lower == $0 || lower.hasPrefix($0 + " ") }) {
            s = String(s.dropFirst(p.count)).trimmingCharacters(in: .whitespaces)
        }
        let afterPrefix = s.lowercased()
        if let d = determiners.first(where: { afterPrefix.hasPrefix($0 + " ") }) {
            s = String(s.dropFirst(d.count)).trimmingCharacters(in: .whitespaces)
        }

        var changed = true
        while changed {
            changed = false
            let l = s.lowercased()
            if let suf = suffixes.first(where: { l.hasSuffix(" " + $0) }) {
                s = String(s.dropLast(suf.count)).trimmingCharacters(in: .whitespaces)
                changed = true
            }
            s = s.trimmingCharacters(in: CharacterSet(charactersIn: "?!.,;:\"'“” "))
        }
        return s
    }
}
