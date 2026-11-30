import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: generate-icon <output.iconset>\n", stderr)
    exit(64)
}

let outDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

func renderIcon(px: Int) -> Data {
    let size = NSSize(width: px, height: px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = size

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let inset = CGFloat(px) * 0.08
    let rect = NSRect(x: inset, y: inset, width: CGFloat(px) - inset * 2, height: CGFloat(px) - inset * 2)
    let radius = rect.width * 0.225
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.06, green: 0.52, blue: 0.99, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.14, green: 0.27, blue: 0.86, alpha: 1.0)
    )!
    gradient.draw(in: bgPath, angle: -90)

    // Subtle glossy rim
    NSColor.white.withAlphaComponent(0.20).setStroke()
    bgPath.lineWidth = max(1, CGFloat(px) * 0.012)
    bgPath.stroke()

    // Draw crisp white SF Symbol `bag.fill` with small switch badge
    let symbolConfig = NSImage.SymbolConfiguration(pointSize: CGFloat(px) * 0.44, weight: .semibold)
        .applying(.init(paletteColors: [.white]))
    if let sym = NSImage(systemSymbolName: "bag.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(symbolConfig) {
        let symSize = sym.size
        let targetW = min(CGFloat(px) * 0.50, symSize.width)
        let scale = targetW / max(symSize.width, 1)
        let drawSize = NSSize(width: symSize.width * scale, height: symSize.height * scale)
        let drawOrigin = NSPoint(
            x: (CGFloat(px) - drawSize.width) / 2,
            y: (CGFloat(px) - drawSize.height) / 2 + CGFloat(px) * 0.02
        )
        sym.draw(in: NSRect(origin: drawOrigin, size: drawSize))
    }

    // Small golden-orange corner badge for multi-account switch
    let badgeSize = CGFloat(px) * 0.25
    let badgeRect = NSRect(
        x: rect.maxX - badgeSize * 1.15,
        y: rect.minY + badgeSize * 0.15,
        width: badgeSize,
        height: badgeSize
    )
    let badgePath = NSBezierPath(ovalIn: badgeRect)
    NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.12, alpha: 1.0).setFill()
    badgePath.fill()

    let arrowCfg = NSImage.SymbolConfiguration(pointSize: badgeSize * 0.56, weight: .bold)
        .applying(.init(paletteColors: [.white]))
    if let arrow = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: nil)?
        .withSymbolConfiguration(arrowCfg) {
        let asz = arrow.size
        let aw = badgeSize * 0.62
        let asc = aw / max(asz.width, 1)
        let dsz = NSSize(width: asz.width * asc, height: asz.height * asc)
        let orig = NSPoint(
            x: badgeRect.midX - dsz.width / 2,
            y: badgeRect.midY - dsz.height / 2
        )
        arrow.draw(in: NSRect(origin: orig, size: dsz))
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (name, px) in specs {
    let data = renderIcon(px: px)
    try data.write(to: outDir.appendingPathComponent(name))
}
