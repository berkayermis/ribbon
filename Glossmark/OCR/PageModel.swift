import CryptoKit
import Foundation

/// OCR ile okunan bir kelime.
struct Word: Sendable, Equatable {
    var index: Int
    var text: String
    var normalized: String
    /// Pencere görüntüsüne göre normalize kutu (0–1), orijin **sol üst**.
    var box: CGRect
    var lineIndex: Int
}

/// Görsel bir satır. Vision'ın aynı yükseklikteki gözlemleri tek satırda birleştirilir.
struct Line: Sendable, Equatable {
    enum Role: Sendable, Equatable { case header, body, footer }
    var index: Int
    var text: String
    var box: CGRect
    var wordRange: Range<Int>
    var role: Role
}

/// Bir Kindle sayfasının metni ve kelime kutuları.
struct PageModel: Sendable, Equatable {
    var words: [Word]
    var lines: [Line]
    /// Ana metin bloğunun kutusu (normalize, sol üst orijin).
    var textBlockBox: CGRect
    /// Sadece ana metin (başlık ve alt bilgi hariç), satırlar `\n` ile.
    var fullText: String
    /// Normalize edilmiş ana metnin SHA-256'sı. Sayfa değişimini bu belirler.
    var hash: String
    var title: String?
    var pageNumber: Int?
    /// Görüntü boyutu (piksel).
    var imageSize: CGSize
    /// Metinde şifre, anahtar vb. görünüyorsa `true`. Böyle bir sayfa Claude'a gönderilmez (M4).
    var containsSecrets: Bool

    var bodyLines: [Line] { lines.filter { $0.role == .body } }

    static let empty = PageModel(words: [], lines: [], textBlockBox: .zero, fullText: "", hash: "",
                                 title: nil, pageNumber: nil, imageSize: .zero, containsSecrets: false)
}

/// Bir satırın ham hâli: OCR'dan gelen kelimeler, henüz rolü belli değil.
struct RawLine: Sendable {
    var words: [(text: String, box: CGRect)]
    var box: CGRect
    var text: String { words.map(\.text).joined(separator: " ") }
}

extension PageModel {
    /// Ham satırlardan sayfa modelini kurar: başlık / ana metin / alt bilgi ayrımı, hash, sayfa no.
    static func build(rawLines: [RawLine], imageSize: CGSize) -> PageModel {
        let sorted = rawLines.sorted { $0.box.midY < $1.box.midY }
        guard !sorted.isEmpty else { return .empty }

        let heights = sorted.map(\.box.height).sorted()
        let medianHeight = heights[heights.count / 2]

        func role(of line: RawLine, at i: Int) -> Line.Role {
            let text = line.text
            let small = line.box.height < medianHeight * 0.8
            if line.box.midY > 0.85, small || matchesFooter(text) { return .footer }
            // Üstteki küçük yazılar başlıktır. Kindle araç çubuğu (fare üste gelince açılır) da
            // buraya düşer; ana metne karışıp sahte "sayfa değişti" üretmez.
            if line.box.midY < 0.12, small || (i == 0 && isUppercaseTitle(text)) { return .header }
            return .body
        }

        var words: [Word] = []
        var lines: [Line] = []
        for (i, raw) in sorted.enumerated() {
            let start = words.count
            for w in raw.words {
                words.append(Word(index: words.count, text: w.text, normalized: TextNormalizer.normalize(w.text),
                                  box: w.box, lineIndex: i))
            }
            lines.append(Line(index: i, text: raw.text, box: raw.box, wordRange: start..<words.count,
                              role: role(of: raw, at: i)))
        }

        let body = lines.filter { $0.role == .body }
        let fullText = body.map(\.text).joined(separator: "\n")
        let block = body.map(\.box).reduce(CGRect.null) { $0.union($1) }
        let normalizedBody = TextNormalizer.normalize(body.map(\.text).joined(separator: " "))
        let hash = SHA256.hash(data: Data(normalizedBody.utf8)).map { String(format: "%02x", $0) }.joined()

        let headers = lines.filter { $0.role == .header }
        let title = headers.first { isUppercaseTitle($0.text) }?.text ?? headers.first?.text
        let footerText = lines.filter { $0.role == .footer }.map(\.text).joined(separator: " ")
        let pageNumber = parsePageNumber(footerText)

        let allText = lines.map(\.text).joined(separator: "\n")
        if SensitiveTextScanner.containsSensitive(allText) {
            // Gizli bilgi olan sayfanın metni ve kutuları hiç tutulmaz. Sadece işaret kalır.
            var redacted = PageModel.empty
            redacted.imageSize = imageSize
            redacted.containsSecrets = true
            return redacted
        }
        return PageModel(words: words, lines: lines, textBlockBox: block.isNull ? .zero : block,
                         fullText: fullText, hash: hash, title: title, pageNumber: pageNumber,
                         imageSize: imageSize, containsSecrets: false)
    }

    static func matchesFooter(_ text: String) -> Bool {
        text.range(of: #"(?i)\bpage\s+\d+\s+of\s+\d+|\bmins?\s+left\b|\bhrs?\b.*\bleft\b|\blocation\s+\d+|\d+\s*%"#,
                   options: .regularExpression) != nil
    }

    static func isUppercaseTitle(_ text: String) -> Bool {
        let letters = text.filter(\.isLetter)
        return !letters.isEmpty && letters == letters.uppercased() && text.split(separator: " ").count <= 10
    }

    static func parsePageNumber(_ text: String) -> Int? {
        for pattern in [#"(?i)\bpage\s+(\d+)\s+of\s+\d+"#, #"(?i)\blocation\s+(\d+)"#] {
            if let r = text.range(of: pattern, options: .regularExpression) {
                let digits = text[r].split(whereSeparator: { !$0.isNumber }).first
                if let digits, let n = Int(digits) { return n }
            }
        }
        return nil
    }
}

/// Eşleştirme için metin normalleştirme (PLAN §4a).
enum TextNormalizer {
    static func normalize(_ s: String) -> String {
        var t = s.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{2014}", with: " ")
            .replacingOccurrences(of: "\u{2013}", with: " ")
        t = String(t.unicodeScalars.map { scalar -> Character in
            if CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar)
                || scalar == "'" || scalar == "-" || CharacterSet.whitespaces.contains(scalar) {
                return Character(scalar)
            }
            return " "
        })
        // Kelime başı/sonundaki kesme işareti ve tireyi at ("sports-" tire birleştirmesi M3'te).
        let tokens = t.split(whereSeparator: \.isWhitespace).map {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: "'-"))
        }.filter { !$0.isEmpty }
        return tokens.joined(separator: " ")
    }
}

// MARK: - Sayfa kimliği

extension PageModel {
    /// İki OCR sonucu aynı sayfa mı? OCR aynı sayfayı her seferinde bir iki kelime farklı okuyabilir;
    /// Kindle da fare hareketinde araç çubuğu açar. Bu yüzden birebir hash yerine benzerlik kullanılır.
    ///
    /// Kural: eski ana metin satırlarının en az %80'i, yeni sayfada aynı yükseklikte (±%1)
    /// neredeyse aynı metinle (≥ %85 benzer) bulunmalı. Sayfa çevirme veya metnin yeniden akması
    /// (pencere boyutu, yazı boyutu) bunu bozar; o durumda yeni sayfadır.
    func isSamePage(as other: PageModel) -> Bool {
        let a = bodyLines, b = other.bodyLines
        guard !a.isEmpty, !b.isEmpty else { return a.isEmpty && b.isEmpty && containsSecrets == other.containsSecrets }
        guard containsSecrets == other.containsSecrets else { return false }
        var matched = 0
        for line in a {
            let t = TextNormalizer.normalize(line.text)
            if b.contains(where: { abs($0.box.midY - line.box.midY) < 0.01
                && Self.similarity(t, TextNormalizer.normalize($0.text)) >= 0.85 }) {
                matched += 1
            }
        }
        return Double(matched) / Double(a.count) >= 0.8
    }

    /// 0–1 arası metin benzerliği (Levenshtein'a dayalı).
    static func similarity(_ x: String, _ y: String) -> Double {
        if x == y { return 1 }
        let n = max(x.count, y.count)
        guard n > 0 else { return 1 }
        let limit = Int(Double(n) * 0.15) + 1
        let d = LocalMatcher.levenshtein(x, y, limit: limit)
        return d > limit ? 0 : 1 - Double(d) / Double(n)
    }
}
