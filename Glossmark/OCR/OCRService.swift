import CoreGraphics
import Foundation
import Vision

/// Vision ile sayfa OCR'ı. Her kelimenin kutusunu verir.
enum OCRService {

    /// - Parameter isWebPage: Tarayıcı penceresi ise tarayıcı arayüzü (sekmeler, adres çubuğu)
    ///   OCR'dan önce kırpılır. Başka sekmelerin başlıkları OCR'a girmez.
    static func recognize(_ image: CGImage, isWebPage: Bool = false) throws -> PageModel {
        let fullW = CGFloat(image.width), fullH = CGFloat(image.height)

        var cropTop = 0
        var work = image
        if isWebPage {
            cropTop = BrowserChromeDetector.contentTopRow(in: image)
            if cropTop > 0, let c = image.cropping(to: CGRect(x: 0, y: cropTop, width: image.width,
                                                               height: image.height - cropTop)) {
                work = c
            }
        }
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

        var lines = mergeIntoVisualLines(pieces)
        if isWebPage {
            guard let kept = dropBrowserUI(lines, chromeCropped: cropTop > 0) else {
                // Tarayıcı arayüzünün nerede bittiği bilinmiyor: hiçbir metni kullanma (fail closed).
                return PageModel.build(rawLines: [], imageSize: CGSize(width: fullW, height: fullH))
            }
            lines = kept
        }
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

    /// İkinci güvenlik katmanı: kırpmadan kaçan adres çubuğu satırını ve üstündeki her şeyi at.
    /// Sınır hiç bulunamadıysa (kırpma yok ve adres satırı yok) `nil` döner: sonuç kullanılmaz.
    static func dropBrowserUI(_ lines: [RawLine], chromeCropped: Bool) -> [RawLine]? {
        let sorted = lines.sorted { $0.box.midY < $1.box.midY }
        guard let last = sorted.lastIndex(where: {
            let t = $0.text.lowercased()
            return t.contains("read.amazon") || t.contains("http://") || t.contains("https://")
        }) else { return chromeCropped ? sorted : nil }
        return Array(sorted[(last + 1)...])
    }
}

/// Tarayıcı penceresinde web içeriğinin başladığı satırı (piksel) bulur.
///
/// Yöntem: Kindle okuyucusunun alt kenarı her zaman sayfa arka planıdır. Pencerenin sol ve sağ
/// kenarından aşağıdan yukarı tarar. Renk sayfa arka planından ayrılan ilk bant tarayıcı arayüzüdür.
enum BrowserChromeDetector {
    static func contentTopRow(in image: CGImage, threshold: Int = 18) -> Int {
        let w = image.width, h = image.height
        guard w > 20, h > 20 else { return 0 }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let ok = pixels.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return 0 }

        // CGContext belleği üst satırdan başlar (row 0 = görüntünün üstü).
        func px(_ x: Int, _ y: Int) -> (Int, Int, Int) {
            let o = (y * w + x) * 4
            return (Int(pixels[o]), Int(pixels[o + 1]), Int(pixels[o + 2]))
        }
        func differs(_ a: (Int, Int, Int), _ b: (Int, Int, Int)) -> Bool {
            abs(a.0 - b.0) + abs(a.1 - b.1) + abs(a.2 - b.2) > threshold
        }

        let xs = [6, w - 7]
        let refRow = h - 6
        let refs = xs.map { px($0, refRow) }
        var run = 0
        var y = refRow
        while y > 0 {
            let changed = zip(xs, refs).allSatisfy { differs(px($0.0, y), $0.1) }
            run = changed ? run + 1 : 0
            if run >= 3 { return y + run }   // bandın hemen altı = içerik başlangıcı
            y -= 1
        }
        return 0
    }
}
