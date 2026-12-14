import CoreGraphics
import Foundation
import Vision

/// Vision ile sayfa OCR'ı. Her kelimenin kutusunu verir.
enum OCRService {

    static func recognize(_ image: CGImage) throws -> PageModel {
        let fullW = CGFloat(image.width), fullH = CGFloat(image.height)
        let cropTop = 0
        let work = image
        let cropH = CGFloat(work.height)

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // PLAN §3 `true` diyor; ölçüm: true 830 ms, false 318 ms, fixture'daki terimler ikisinde de tam.
        // M1 hedefi (sayfa çevrilince < 1 sn) için kapalı.
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]

        try VNImageRequestHandler(cgImage: work, options: [:]).perform([request])

        /// Kırpılmış görüntüdeki Vision kutusu → tam pencere görüntüsünde sol üst orijinli normalize kutu.
        func toFull(_ visionBox: CGRect) -> CGRect {
            let top = CoordinateMapper.flipVisionBox(visionBox)
            return CGRect(x: top.minX,
                          y: (CGFloat(cropTop) + top.minY * cropH) / fullH,
                          width: top.width,
                          height: top.height * cropH / fullH)
        }

        var pieces: [RawLine] = []
        for obs in request.results ?? [] {
            guard let cand = obs.topCandidates(1).first else { continue }
            let s = cand.string
            var words: [(String, CGRect)] = []
            for range in tokenRanges(s) {
                guard let box = try? cand.boundingBox(for: range)?.boundingBox else { continue }
                words.append((String(s[range]), toFull(box)))
            }
            guard !words.isEmpty else { continue }
            pieces.append(RawLine(words: words.map { (text: $0.0, box: $0.1) }, box: toFull(obs.boundingBox)))
        }

        let lines = mergeIntoVisualLines(pieces)
        return PageModel.build(rawLines: lines, imageSize: CGSize(width: fullW, height: fullH))
    }

    /// Boşlukla ayrılmış parçaların aralıkları.
    static func tokenRanges(_ s: String) -> [Range<String.Index>] {
        var out: [Range<String.Index>] = []
        var start: String.Index?
        var i = s.startIndex
        while i < s.endIndex {
            if s[i].isWhitespace {
                if let st = start { out.append(st..<i); start = nil }
            } else if start == nil {
                start = i
            }
            i = s.index(after: i)
        }
        if let st = start { out.append(st..<s.endIndex) }
        return out
    }

    /// Aynı yükseklikte duran Vision gözlemlerini (iki yana yaslı satır, alt bilgi öğeleri) tek satır yapar.
    static func mergeIntoVisualLines(_ pieces: [RawLine]) -> [RawLine] {
        var lines: [RawLine] = []
        for p in pieces.sorted(by: { $0.box.midY < $1.box.midY }) {
            if let i = lines.lastIndex(where: {
                abs($0.box.midY - p.box.midY) < min($0.box.height, p.box.height) * 0.5
            }) {
                lines[i].words += p.words
                lines[i].words.sort { $0.box.minX < $1.box.minX }
                lines[i].box = lines[i].box.union(p.box)
            } else {
                lines.append(p)
            }
        }
        return lines
    }
}
