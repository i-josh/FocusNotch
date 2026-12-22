// Draws the app icon and writes Resources/AppIcon.icns.
// Run from the project folder: swift Tools/make-icon.swift
import AppKit

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

/// Everything is laid out on Apple's 1024-point grid, where the tile is 824 points wide.
func draw(_ c: CGContext) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.35))
    c.addPath(shape); c.setFillColor(color(0x20222B)); c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(shape); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [color(0x4A4F66), color(0x1B1D26)] as CFArray, locations: [0, 1])!,
                         start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // The notch, flaring into the top edge like the app's own shape.
    let top: CGFloat = 924, bottom: CGFloat = 790, left: CGFloat = 322, right: CGFloat = 702, flare: CGFloat = 34, r: CGFloat = 56
    let n = CGMutablePath()
    n.move(to: CGPoint(x: left - flare, y: top))
    n.addQuadCurve(to: CGPoint(x: left, y: top - flare), control: CGPoint(x: left, y: top))
    n.addLine(to: CGPoint(x: left, y: bottom + r))
    n.addQuadCurve(to: CGPoint(x: left + r, y: bottom), control: CGPoint(x: left, y: bottom))
    n.addLine(to: CGPoint(x: right - r, y: bottom))
    n.addQuadCurve(to: CGPoint(x: right, y: bottom + r), control: CGPoint(x: right, y: bottom))
    n.addLine(to: CGPoint(x: right, y: top - flare))
    n.addQuadCurve(to: CGPoint(x: right + flare, y: top), control: CGPoint(x: right, y: top))
    n.closeSubpath()
    c.addPath(n); c.setFillColor(color(0x000000)); c.fillPath()

    // The timer ring, three quarters left.
    let center = CGPoint(x: 512, y: 446), radius: CGFloat = 214
    c.setLineWidth(68); c.setLineCap(.round)
    c.setStrokeColor(color(0xFF9F2E, 0.2))
    c.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    c.saveGState()
    c.addArc(center: center, radius: radius, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
    c.replacePathWithStrokedPath(); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [color(0xFFC24B), color(0xFF7A1F)] as CFArray, locations: [0, 1])!,
                         start: CGPoint(x: 700, y: 700), end: CGPoint(x: 330, y: 200), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()

    // Sound bars in the middle.
    c.setFillColor(color(0xFFFFFF))
    for (x, h) in [(-74, 84), (0, 168), (74, 112)] as [(CGFloat, CGFloat)] {
        c.addPath(CGPath(roundedRect: CGRect(x: center.x + x - 21, y: center.y - h / 2, width: 42, height: h), cornerWidth: 21, cornerHeight: 21, transform: nil))
    }
    c.fillPath()
    c.restoreGState()

    // A faint light edge so the tile holds up on dark backgrounds.
    c.addPath(CGPath(roundedRect: tile.insetBy(dx: 2, dy: 2), cornerWidth: 184, cornerHeight: 184, transform: nil))
    c.setStrokeColor(color(0xFFFFFF, 0.14)); c.setLineWidth(4); c.strokePath()
}

let set = FileManager.default.temporaryDirectory.appendingPathComponent("FocusNotch-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = points * scale
        let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .high
        c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
        draw(c)
        let png = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
        try png.write(to: set.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"]
try p.run(); p.waitUntilExit()
try? FileManager.default.removeItem(at: set)
print(p.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
exit(p.terminationStatus)
