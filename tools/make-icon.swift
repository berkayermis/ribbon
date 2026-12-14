// Ribbon uygulama simgesini üretir: koyu zemin, üstte çentik, çentikten sarkan sarı ayraç.
// Kullanım: swift tools/make-icon.swift Ribbon/Assets.xcassets/AppIcon.appiconset
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let u = s / 1024  // Apple'ın 1024'lük şablonu: gövde 824, köşe 185

    // Gölge + gövde
    let body = CGRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 185 * u, cornerHeight: 185 * u, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * u), blur: 28 * u,
                  color: NSColor.black.withAlphaComponent(0.35).cgColor)
    ctx.addPath(bodyPath)
    ctx.setFillColor(NSColor(red: 0.105, green: 0.102, blue: 0.098, alpha: 1).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    // Hafif sıcak ışık
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [NSColor(red: 0.2, green: 0.185, blue: 0.16, alpha: 1).cgColor,
                                   NSColor(red: 0.08, green: 0.078, blue: 0.075, alpha: 1).cgColor] as CFArray,
                          locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])

    // Çentik (üst orta, siyah)
    let notchW = 330 * u, notchH = 92 * u, r = 40 * u
    let nx = body.midX - notchW / 2, ny = body.maxY - notchH
    let notch = CGMutablePath()
    notch.move(to: CGPoint(x: nx, y: body.maxY))
    notch.addLine(to: CGPoint(x: nx + notchW, y: body.maxY))
    notch.addLine(to: CGPoint(x: nx + notchW, y: ny + r))
    notch.addQuadCurve(to: CGPoint(x: nx + notchW - r, y: ny), control: CGPoint(x: nx + notchW, y: ny))
    notch.addLine(to: CGPoint(x: nx + r, y: ny))
    notch.addQuadCurve(to: CGPoint(x: nx, y: ny + r), control: CGPoint(x: nx, y: ny))
    notch.closeSubpath()

    // Ayraç (sarı, V kesikli), çentiğin altından sarkar
    let rw = 190 * u, top = ny + 4 * u, bottom = body.minY + 205 * u, tail = 78 * u
    let rx = body.midX - rw / 2
    let ribbon = CGMutablePath()
    ribbon.move(to: CGPoint(x: rx, y: top))
    ribbon.addLine(to: CGPoint(x: rx + rw, y: top))
    ribbon.addLine(to: CGPoint(x: rx + rw, y: bottom))
    ribbon.addLine(to: CGPoint(x: body.midX, y: bottom + tail))
    ribbon.addLine(to: CGPoint(x: rx, y: bottom))
    ribbon.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8 * u), blur: 22 * u,
                  color: NSColor.black.withAlphaComponent(0.45).cgColor)
    ctx.addPath(ribbon)
    ctx.setFillColor(NSColor(red: 1, green: 0.847, blue: 0.302, alpha: 1).cgColor)
    ctx.fillPath()
    ctx.restoreGState()
    // Ayracın sol kenarında ince ışık
    ctx.addPath(ribbon)
    ctx.clip()
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.18).cgColor)
    ctx.fill(CGRect(x: rx, y: bottom - 10 * u, width: 22 * u, height: top - bottom + 10 * u))
    ctx.resetClip()
    ctx.addPath(bodyPath)
    ctx.clip()

    ctx.addPath(notch)
    ctx.setFillColor(NSColor.black.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
        try render(base * scale).write(to: out.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(base)x\(base)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: out.appendingPathComponent("Contents.json"))
print("ok")
