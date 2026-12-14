import CoreGraphics
import Foundation

/// Sorudaki ifadeyi sayfadaki kelimelerle bulanık eşleştirir (PLAN §4a). Claude beklenmez.
enum LocalMatcher {

    struct Match: Equatable, Sendable {
        /// Eşleşen kelimelerin `PageModel.words` indeksleri, sırayla.
        var wordIndices: [Int]
        /// Sayfadaki hâliyle ifade ("Nash equilibria").
        var text: String
    }

    /// Eşleştirme birimi: bir kelime ya da satır sonunda tireyle bölünmüş iki parça ("sports-" + "books").
    struct Token: Equatable {
        var normalized: String
        var wordIndices: [Int]
        var display: String
    }

    static func match(question: String, in page: PageModel) -> Match? {
        match(phrase: QuestionParser.phrase(from: question), in: page)
    }

    static func match(phrase: String, in page: PageModel) -> Match? {
        let query = TextNormalizer.normalize(phrase).split(separator: " ").map(String.init)
        guard !query.isEmpty else { return nil }
        let tokens = tokens(of: page)
        guard !tokens.isEmpty else { return nil }

        // Baştaki tanımlık: "the River" gibi tek kelimelik adlarda ifadenin parçasıdır, kalır.
        // "the Global Poker Index" gibi çok kelimelilerde ad tanımlıksız olandır; önce onu dene.
        var candidates = [query]
        if query.count > 1, ["the", "a", "an"].contains(query[0]) {
            let bare = Array(query.dropFirst())
            candidates = query.count > 2 ? [bare, query] : [query, bare]
        }

        for q in candidates {
            if let (start, count) = bestWindow(query: q, tokens: tokens) {
                var picked = Array(tokens[start..<(start + count)])
                if q.count == 1, let next = phraseExtension(after: start, tokens: tokens, page: page) {
                    picked.append(next)   // "Nash" → "Nash equilibria"
                }
                return Match(wordIndices: picked.flatMap(\.wordIndices),
                             text: picked.map(\.display).joined(separator: " "))
            }
        }
        return nil
    }

    // MARK: - Tokenlar

    static func tokens(of page: PageModel) -> [Token] {
        var out: [Token] = []
        let body = page.bodyLines
        var skipFirstOfLine: Int?
        for (li, line) in body.enumerated() {
            for wi in line.wordRange {
                if skipFirstOfLine == wi { skipFirstOfLine = nil; continue }
                let word = page.words[wi]
                // Satır sonu tiresi: bir sonraki satırın ilk kelimesiyle birleştir.
                if wi == line.wordRange.upperBound - 1, word.text.hasSuffix("-"), word.text.count > 2,
                   li + 1 < body.count, let nextIndex = body[li + 1].wordRange.first {
                    let next = page.words[nextIndex]
                    let joinedText = String(word.text.dropLast()) + next.text
                    out.append(Token(normalized: TextNormalizer.normalize(joinedText),
                                     wordIndices: [wi, nextIndex], display: joinedText))
                    skipFirstOfLine = nextIndex
                    continue
                }
                guard !word.normalized.isEmpty else { continue }
                out.append(Token(normalized: word.normalized, wordIndices: [wi], display: word.text))
            }
        }
        return out
    }

    // MARK: - Arama

    /// Her token için izin verilen en çok düzenleme uzaklığı.
    static func tolerance(for token: String) -> Int {
        switch token.count {
        case ...3: 0
        case 4...6: 1
        default: 2
        }
    }

    /// En düşük toplam uzaklıklı pencere; eşitlikte sayfada ilk geçen.
    static func bestWindow(query: [String], tokens: [Token]) -> (Int, Int)? {
        let n = query.count
        guard tokens.count >= n else { return nil }
        var best: (start: Int, cost: Int)?
        for start in 0...(tokens.count - n) {
            var cost = 0
            var ok = true
            for k in 0..<n {
                let t = tokens[start + k].normalized
                let q = query[k]
                let d = levenshtein(q, t, limit: tolerance(for: q))
                if d > tolerance(for: q) { ok = false; break }
                cost += d
            }
            if ok, best == nil || cost < best!.cost {
                best = (start, cost)
                if cost == 0 { break }
            }
        }
        return best.map { ($0.start, n) }
    }

    /// Tek kelimelik özel isimden sonra gelen terim kelimesi ("Nash" + "equilibria").
    static func phraseExtension(after index: Int, tokens: [Token], page: PageModel) -> Token? {
        guard index + 1 < tokens.count else { return nil }
        let current = tokens[index]
        guard let lastWord = current.wordIndices.last.map({ page.words[$0].text }),
              lastWord.first?.isUppercase == true,
              lastWord.last.map({ $0.isLetter }) == true else { return nil }
        let next = tokens[index + 1]
        guard let first = next.display.first, first.isLowercase, next.normalized.count >= 4,
              !extensionStopwords.contains(next.normalized) else { return nil }
        return next
    }

    private static let extensionStopwords: Set<String> = [
        "that", "this", "with", "from", "have", "were", "they", "their", "them", "then", "than", "when",
        "where", "which", "while", "would", "could", "should", "said", "says", "also", "into", "onto",
        "about", "after", "before", "over", "under", "been", "being", "will", "just", "only", "even",
        "very", "much", "more", "most", "some", "such", "each", "every", "here", "there", "what",
    ]

    /// Sınırlı Levenshtein: `limit`'i aşınca erken çıkar.
    static func levenshtein(_ a: String, _ b: String, limit: Int) -> Int {
        if a == b { return 0 }
        let a = Array(a), b = Array(b)
        if abs(a.count - b.count) > limit { return limit + 1 }
        var prev = Array(0...b.count)
        var cur = [Int](repeating: 0, count: b.count + 1)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            cur[0] = i
            var rowMin = cur[0]
            for j in 1...max(b.count, 1) where !b.isEmpty {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                rowMin = min(rowMin, cur[j])
            }
            if rowMin > limit { return limit + 1 }
            swap(&prev, &cur)
        }
        return a.isEmpty ? b.count : (b.isEmpty ? a.count : prev[b.count])
    }

    // MARK: - Çizim kutuları

    /// Eşleşmenin her satırı için ayrı bir dikdörtgen (normalize, sol üst orijin).
    static func lineRects(for match: Match, in page: PageModel) -> [CGRect] {
        var byLine: [Int: CGRect] = [:]
        var order: [Int] = []
        for wi in match.wordIndices {
            let w = page.words[wi]
            let box = trimmedBox(w)
            if let r = byLine[w.lineIndex] {
                byLine[w.lineIndex] = r.union(box)
            } else {
                byLine[w.lineIndex] = box
                order.append(w.lineIndex)
            }
        }
        return order.compactMap { byLine[$0] }
    }

    /// Baştaki/sondaki noktalamayı ("Vegas," “for) kutudan çıkarır. Harf genişliği oranıyla yaklaşık.
    static func trimmedBox(_ w: Word) -> CGRect {
        let chars = Array(w.text)
        guard chars.count > 1 else { return w.box }
        let isMark: (Character) -> Bool = { !$0.isLetter && !$0.isNumber }
        let lead = chars.prefix(while: isMark).count
        let trail = chars.reversed().prefix(while: isMark).count
        guard lead + trail > 0, lead + trail < chars.count else { return w.box }
        let unit = w.box.width / CGFloat(chars.count)
        return CGRect(x: w.box.minX + unit * CGFloat(lead), y: w.box.minY,
                      width: w.box.width - unit * CGFloat(lead + trail), height: w.box.height)
    }
}
