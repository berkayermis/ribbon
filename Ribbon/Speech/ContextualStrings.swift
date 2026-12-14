import Foundation

/// Sayfadaki özel isimleri bulur. Konuşma tanımaya `contextualStrings` olarak verilir,
/// böylece "DraftKings" gibi kelimeler doğru yazıya dökülür (PLAN §3).
enum ContextualStrings {
    static let limit = 100

    /// Büyük harfle başlayan kelime dizileri. Cümle başındaki tek kelimeler (The, But, I) atlanır.
    static func from(page: PageModel) -> [String] {
        let words = page.bodyLines.flatMap { line in page.words[line.wordRange] }
        guard !words.isEmpty else { return [] }

        var phrases: [String] = []
        var seen = Set<String>()
        var current: [String] = []
        var currentStartsSentence = false

        func flush() {
            defer { current = []; currentStartsSentence = false }
            guard !current.isEmpty else { return }
            // Cümle başındaki tek kelime genelde özel isim değildir; içinde büyük harf varsa (DraftKings) tut.
            if current.count == 1, currentStartsSentence, !hasInnerCapital(current[0]) { return }
            if current.count == 1, stopwords.contains(current[0].lowercased()) { return }
            let phrase = current.joined(separator: " ")
            if seen.insert(phrase.lowercased()).inserted { phrases.append(phrase) }
            // Çok kelimeli ifadenin parçalarını da ekle ("Global Poker Index" → "Poker").
            if current.count > 1 {
                for w in current where !stopwords.contains(w.lowercased()) && seen.insert(w.lowercased()).inserted {
                    phrases.append(w)
                }
            }
        }

        var previousEndsSentence = true
        for word in words {
            let core = word.text.trimmingCharacters(in: .punctuationCharacters.union(.symbols))
            let isCapitalized = core.first?.isUppercase == true && core.count > 1
            if isCapitalized {
                if current.isEmpty { currentStartsSentence = previousEndsSentence }
                current.append(core)
            } else {
                flush()
            }
            // Kelimeden sonra noktalama varsa dizi biter.
            if let last = word.text.last, ",.;:!?”\")".contains(last) { flush() }
            previousEndsSentence = word.text.last.map { ".!?”".contains($0) } ?? false
        }
        flush()
        return Array(phrases.prefix(limit))
    }

    private static func hasInnerCapital(_ s: String) -> Bool {
        s.dropFirst().contains { $0.isUppercase }
    }

    private static let stopwords: Set<String> = [
        "the", "a", "an", "i", "i'm", "i’m", "i'd", "i’d", "i've", "i’ve", "it", "but", "and", "or", "if",
        "in", "of", "my", "we", "they", "their", "then", "there", "this", "that", "people", "most", "because",
    ]
}
