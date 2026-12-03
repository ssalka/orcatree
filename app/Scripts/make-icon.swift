// Draws the app icon and writes it as an .icns file. build.sh runs it:
//
//   swift app/Scripts/make-icon.swift <output.icns>
//
// The icon is the app in small: a grey body, a black screen showing a tree whose branches end in
// the four channel colours, and a row of keys with the orange run key last.

import AppKit

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// Draws the icon into a square of `size` pixels. Every measure is in units of a 1024 canvas.
func draw(in context: CGContext, size: CGFloat) {
    context.scaleBy(x: size / 1024, y: size / 1024)

    // The body, in the shape and at the size macOS icons have, with a soft shadow under it.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, alpha: 0.28))
    context.addPath(bodyPath)
    context.setFillColor(color(0xE5E4E0))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(bodyPath)
    context.clip()
    let shade = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [color(0xF1F0EC), color(0xD9D8D3)] as CFArray, locations: [0, 1])!
    context.drawLinearGradient(
        shade, start: CGPoint(x: 0, y: body.maxY), end: CGPoint(x: 0, y: body.minY), options: [])
    context.restoreGState()

    // The screen.
    let screen = CGRect(x: 176, y: 372, width: 672, height: 476)
    context.addPath(CGPath(roundedRect: screen, cornerWidth: 52, cornerHeight: 52, transform: nil))
    context.setFillColor(color(0x0D0D0C))
    context.fillPath()

    // The tree: a trunk, and four branches that each end in a channel's colour.
    let root = CGPoint(x: 512, y: 430)
    let fork = CGPoint(x: 512, y: 560)
    let leaves: [(CGPoint, UInt32)] = [
        (CGPoint(x: 300, y: 742), 0x3BA4FF), (CGPoint(x: 442, y: 772), 0x35D98A),
        (CGPoint(x: 582, y: 772), 0xF0EFEA), (CGPoint(x: 724, y: 742), 0xFF5A1F),
    ]
    context.setStrokeColor(color(0x8D8C86))
    context.setLineWidth(18)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.move(to: root)
    context.addLine(to: fork)
    context.strokePath()
    for (leaf, _) in leaves {
        context.move(to: fork)
        // Each branch leaves the trunk level, then rises straight to its leaf.
        context.addCurve(
            to: leaf, control1: CGPoint(x: leaf.x, y: fork.y), control2: CGPoint(x: leaf.x, y: fork.y + 60))
        context.strokePath()
    }
    for (leaf, hex) in leaves {
        context.setFillColor(color(hex))
        context.fillEllipse(in: CGRect(x: leaf.x - 34, y: leaf.y - 34, width: 68, height: 68))
    }
    context.setFillColor(color(0x8D8C86))
    context.fillEllipse(in: CGRect(x: root.x - 22, y: root.y - 22, width: 44, height: 44))

    // The keys.
    let keyWidth: CGFloat = 150
    let gap: CGFloat = 24
    for index in 0..<4 {
        let key = CGRect(x: 176 + CGFloat(index) * (keyWidth + gap), y: 180, width: keyWidth, height: 132)
        let path = CGPath(roundedRect: key, cornerWidth: 30, cornerHeight: 30, transform: nil)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -5), blur: 8, color: color(0x000000, alpha: 0.22))
        context.addPath(path)
        context.setFillColor(color(index == 3 ? 0xFF4F00 : 0xF7F6F2))
        context.fillPath()
        context.restoreGState()
    }
}

func png(size: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let graphics = NSGraphicsContext(bitmapImageRep: bitmap)!
    draw(in: graphics.cgContext, size: CGFloat(size))
    graphics.flushGraphics()
    return bitmap.representation(using: .png, properties: [:])!
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <output.icns>\n".utf8))
    exit(2)
}
let output = URL(fileURLWithPath: CommandLine.arguments[1])
let iconset = FileManager.default.temporaryDirectory
    .appendingPathComponent("orcatree-\(ProcessInfo.processInfo.processIdentifier).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

for points in [16, 32, 128, 256, 512] {
    try png(size: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try png(size: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
