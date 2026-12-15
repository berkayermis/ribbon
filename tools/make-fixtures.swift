// Test sayfalarını üretir: Kindle for Mac görünümünde, metni bu proje için yazılmış iki sayfa.
// Gerçek bir kitaptan alıntı yoktur. Kullanım: swift tools/make-fixtures.swift fixtures
// Çıktılar: sample-page.png (1911×965) ve sample-chart.png (2046×1582).
// Ayrıca testlerin beklediği bazı kelime konumlarını yazdırır.
import AppKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "fixtures"

func canvas(_ w: Int, _ h: Int, _ draw: () -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: w, height: h)
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    // Üstten aşağı koordinat (y = 0 en üst), ölçümler ekran pikseliyle aynı olsun.
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx.cgContext, flipped: true)
    ctx.cgContext.translateBy(x: 0, y: CGFloat(h))
    ctx.cgContext.scaleBy(x: 1, y: -1)
    draw()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func save(_ rep: NSBitmapImageRep, _ name: String) {
    let url = URL(fileURLWithPath: outDir).appendingPathComponent(name)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
    print("wrote \(url.path)")
}

func attrs(_ font: NSFont, _ gray: CGFloat) -> [NSAttributedString.Key: Any] {
    [.font: font, .foregroundColor: NSColor(white: gray, alpha: 1)]
}

func width(_ s: String, _ a: [NSAttributedString.Key: Any]) -> CGFloat { (s as NSString).size(withAttributes: a).width }

// MARK: - Kitap sayfası

/// Paragraflar satır satır. Her paragrafın son satırı sola dayalı, öbürleri iki yana yaslı.
/// Sayfanın son satırı bir cümlenin ortasında biter, gerçek bir Kindle sayfası gibi.
let paragraphs: [[String]] = [
    [
        "more time at the tables than in the library. Most of what I know about risk I learned from people who never wrote any of it down,",
        "and this book is my attempt to write it down for them.",
    ],
    [
        "Over three years I spoke with gamblers, traders, founders and a few professors, and I kept notes on every conversation. The",
        "pattern became a joke among my friends: every trip to Las Vegas, South Florida or the Bahamas was strictly for research. Some",
        "of it really was research, though not the kind a university would recognize, and most of it happened far from the River itself.",
        "The people I met there spoke a common language, and learning it took far longer than learning the rules of any single game.",
    ],
    [
        "I also played. I entered tournaments until I ranked inside the top few hundred on the Global Poker Index, and one summer I lasted",
        "deep into the main event of the World Series of Poker before a bad river card sent me home. I bet on sports as well, carefully at",
        "first and then less carefully, until DraftKings and two other books limited my account to a few dollars a game. Being banned by the",
        "house is a strange kind of compliment: it means the house thinks you know something, and the house is rarely wrong about that.",
        "I took it as a sign that the notes were worth turning into a book.",
    ],
    [
        "This is not a book about how to win. It is a guide to a way of thinking, and to the people who think that way for a living. I",
        "belong to that group, so I can describe it from the inside, but I will try to be honest about where its habits fail.",
    ],
    [
        "Casinos, card rooms and betting apps are only the visible part. The same instincts run through trading desks, venture firms,",
        "crypto exchanges and research labs. A hedge fund manager who plays poker on weekends and a founder who raises money on a",
        "slide deck are doing versions of the same thing: putting a price on uncertainty and acting before the uncertainty goes away.",
        "Many of them also read the same books and quote the same thinkers, from economists to a circle of young Oxford",
        "philosophers who argue that moral questions should be answered with numbers, as if every choice were a careful wager.",
    ],
    [
        "The shared toolkit is small. It includes game theory and Nash equilibria, expected value and marginal utility, and the habit of",
        "asking what the other side knows that you do not. None of these ideas is hard to state, but each one is hard to apply when the",
        "money is real and the clock is running. The chapters that follow take them one at a time, through the people who use them best.",
    ],
    [
        "Some of those people are famous and some would rather stay unknown. A few of them made fortunes, and a few lost everything they",
        "had, sometimes in the same year. What they share is a willingness to be wrong in public, which turns out to be rarer than talent",
        "and more useful than luck. That willingness is where the story starts, and it is also, as you will see, where most of the",
    ],
]

let pageW = 1911, pageH = 965
let left: CGFloat = 299, right: CGFloat = 1603, indent: CGFloat = 33
let firstBaselineMid: CGFloat = 73, lineStep: CGFloat = 33
var probes: [String: (minX: CGFloat, midY: CGFloat, width: CGFloat)] = [:]

let page = canvas(pageW, pageH) {
    NSColor.black.setFill()
    NSRect(x: 0, y: 0, width: pageW, height: pageH).fill()

    // Gövde yazısının boyutu: en uzun satır sütuna sığana kadar küçült.
    var size: CGFloat = 21
    let serif = { (s: CGFloat) in NSFont(name: "Georgia", size: s)! }
    let allLines = paragraphs.enumerated().flatMap { p, lines in lines.enumerated().map { (p, $0.offset, $0.element) } }
    while allLines.contains(where: { p, i, t in
        width(t, attrs(serif(size), 0.8)) + (i == 0 && p > 0 ? indent : 0) > (right - left) - 6
    }) { size -= 0.25 }
    let body = attrs(serif(size), 0.8)
    let lineHeight = serif(size).ascender - serif(size).descender

    var row = 0
    for (p, lines) in paragraphs.enumerated() {
        for (i, text) in lines.enumerated() {
            let x0 = left + (i == 0 && p > 0 ? indent : 0)
            let midY = firstBaselineMid + CGFloat(row) * lineStep
            let top = midY - lineHeight / 2
            let words = text.split(separator: " ").map(String.init)
            let isLastOfParagraph = i == lines.count - 1 && p < paragraphs.count - 1
            let natural = words.map { width($0, body) }
            let space = width(" ", body)
            let gap = isLastOfParagraph || words.count < 2
                ? space
                : ((right - x0) - natural.reduce(0, +)) / CGFloat(words.count - 1)
            var x = x0
            for (k, w) in words.enumerated() {
                (w as NSString).draw(at: NSPoint(x: x, y: top), withAttributes: body)
                for key in ["more", "DraftKings", "Nash"] where w.hasPrefix(key) && probes[key] == nil {
                    probes[key] = (x, midY, natural[k])
                }
                x += natural[k] + gap
            }
            row += 1
        }
    }

    // Üst başlık ve alt bilgi (Kindle for Mac düzeni).
    let header = attrs(NSFont.systemFont(ofSize: 17), 0.75)
    let title = "THE LONG BET"
    (title as NSString).draw(at: NSPoint(x: (CGFloat(pageW) - width(title, header)) / 2, y: 16), withAttributes: header)
    let footer = attrs(NSFont.systemFont(ofSize: 13), 0.75)
    ("2 mins left in chapter" as NSString).draw(at: NSPoint(x: 183, y: 934), withAttributes: footer)
    let center = "Page 2 of 560  •  0%"
    (center as NSString).draw(at: NSPoint(x: (CGFloat(pageW) - width(center, footer)) / 2, y: 934), withAttributes: footer)
    let rightText = "9 hrs 10 mins left in book"
    (rightText as NSString).draw(at: NSPoint(x: 1719 - width(rightText, footer), y: 934), withAttributes: footer)

    // Sol kenardaki "önceki sayfa" düğmesi.
    let ring = NSBezierPath(ovalIn: NSRect(x: 111, y: 457, width: 48, height: 48))
    NSColor(white: 0.45, alpha: 1).setStroke()
    ring.lineWidth = 1.5
    ring.stroke()
    let chevron = NSBezierPath()
    chevron.move(to: NSPoint(x: 139, y: 472)); chevron.line(to: NSPoint(x: 130, y: 481)); chevron.line(to: NSPoint(x: 139, y: 490))
    chevron.lineWidth = 1.5
    chevron.stroke()
}
save(page, "sample-page.png")
for (k, v) in probes.sorted(by: { $0.key < $1.key }) {
    print("probe \(k): minX=\(Int(v.minX.rounded())) midY=\(Int(v.midY.rounded())) width=\(Int(v.width.rounded()))")
}

// MARK: - Grafik sayfası (yıl ekseni kart numarasına benzer: 2000 2005 2010 2015 2020)

let chartW = 2046, chartH = 1582
let chart = canvas(chartW, chartH) {
    NSColor.black.setFill()
    NSRect(x: 0, y: 0, width: chartW, height: chartH).fill()
    let caption = attrs(NSFont.systemFont(ofSize: 30, weight: .medium), 0.8)
    let titleText = "Average Poker Room Rake Kept Climbing"
    (titleText as NSString).draw(at: NSPoint(x: (CGFloat(chartW) - width(titleText, caption)) / 2, y: 162), withAttributes: caption)

    let plot = NSRect(x: 152, y: 232, width: 1744, height: 1312)
    NSColor.white.setFill()
    plot.fill()

    let x0: CGFloat = 327, x1: CGFloat = 1893, yTop: CGFloat = 258, yBottom: CGFloat = 1403
    let label = attrs(NSFont.systemFont(ofSize: 34), 0.1)
    NSColor(white: 0.78, alpha: 1).setStroke()
    for i in 0...7 {
        let y = yBottom - CGFloat(i) * (yBottom - yTop) / 7
        let grid = NSBezierPath(); grid.move(to: NSPoint(x: x0, y: y)); grid.line(to: NSPoint(x: x1, y: y)); grid.lineWidth = 2; grid.stroke()
        let text = i == 0 ? "$0" : "$\(i)00M"
        (text as NSString).draw(at: NSPoint(x: x0 - 16 - width(text, label), y: y - 22), withAttributes: label)
    }
    for (i, year) in [2000, 2005, 2010, 2015, 2020].enumerated() {
        let x = x0 + CGFloat(i) * 356
        if i > 0 {
            let grid = NSBezierPath(); grid.move(to: NSPoint(x: x, y: yTop)); grid.line(to: NSPoint(x: x, y: yBottom)); grid.lineWidth = 2; grid.stroke()
        }
        let text = String(year)
        (text as NSString).draw(at: NSPoint(x: x - width(text, label) / 2, y: yBottom + 18), withAttributes: label)
    }
    let axis = NSBezierPath(); axis.move(to: NSPoint(x: x0, y: yTop)); axis.line(to: NSPoint(x: x0, y: yBottom)); axis.line(to: NSPoint(x: x1, y: yBottom))
    NSColor(white: 0.3, alpha: 1).setStroke(); axis.lineWidth = 2; axis.stroke()

    // İki seri: düz ve noktalı.
    let solid: [CGFloat] = [3.1, 3.3, 3.2, 3.6, 3.9, 4.2, 4.0, 3.8, 3.9, 4.3, 4.6, 4.5, 4.8, 5.0, 5.1, 5.3, 5.2, 5.5, 5.6, 5.8, 3.9, 5.9]
    let dotted: [CGFloat] = [1.9, 2.0, 2.1, 2.3, 2.5, 2.8, 2.9, 2.7, 2.8, 3.1, 3.3, 3.4, 3.6, 3.8, 3.9, 4.1, 4.2, 4.4, 4.5, 4.7, 3.0, 5.4]
    func series(_ v: [CGFloat], dashed: Bool) {
        let path = NSBezierPath()
        for (i, value) in v.enumerated() {
            let p = NSPoint(x: x0 + 70 + CGFloat(i) * 71, y: yBottom - value * (yBottom - yTop) / 7)
            i == 0 ? path.move(to: p) : path.line(to: p)
        }
        path.lineWidth = dashed ? 5 : 5
        if dashed { path.setLineDash([2, 10], count: 2, phase: 0); path.lineCapStyle = .round }
        NSColor(white: 0.1, alpha: 1).setStroke()
        path.stroke()
    }
    series(solid, dashed: false)
    series(dotted, dashed: true)

    let legend = attrs(NSFont.systemFont(ofSize: 34), 0.1)
    ("Online" as NSString).draw(at: NSPoint(x: 876, y: 1505), withAttributes: legend)
    ("Live Rooms" as NSString).draw(at: NSPoint(x: 1171, y: 1505), withAttributes: legend)

    // Dikey eksen başlığı.
    let yTitle = attrs(NSFont.systemFont(ofSize: 40, weight: .semibold), 0.1)
    let g = NSGraphicsContext.current!.cgContext
    g.saveGState()
    g.translateBy(x: 100, y: 1150)
    g.rotate(by: -.pi / 2)
    ("Monthly Rake Collected" as NSString).draw(at: .zero, withAttributes: yTitle)
    g.restoreGState()
}
save(chart, "sample-chart.png")
