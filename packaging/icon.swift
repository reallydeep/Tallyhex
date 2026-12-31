// icon.swift: draws the app icon. Run by scripts/build-app.sh as: swift packaging/icon.swift <output.iconset>
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// A hexagon with softly rounded corners, point at the top.
func hexagon(center: CGPoint, radius: CGFloat, corner: CGFloat) -> CGPath {
    let points = (0..<6).map { i -> CGPoint in
        let angle = CGFloat.pi / 2 - CGFloat(i) * .pi / 3
        return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
    }
    let path = CGMutablePath()
    path.move(to: CGPoint(x: (points[5].x + points[0].x) / 2, y: (points[5].y + points[0].y) / 2))
    for i in 0..<6 { path.addArc(tangent1End: points[i], tangent2End: points[(i + 1) % 6], radius: corner) }
    path.closeSubpath()
    return path
}

func draw(_ pixels: Int) -> CGImage {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    // Apple's icon grid: an 824-point tile centered in 1024.
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 22, color: color(0x000000, 0.3))
    context.addPath(tile); context.setFillColor(color(0x1D1D20)); context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(tile); context.clip()
    context.drawLinearGradient(CGGradient(colorsSpace: space, colors: [color(0x35333C), color(0x19191C)] as CFArray, locations: [0, 1])!,
                               start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    context.restoreGState()
    context.addPath(CGPath(roundedRect: CGRect(x: 102, y: 102, width: 820, height: 820), cornerWidth: 184, cornerHeight: 184, transform: nil))
    context.setStrokeColor(color(0xFFFFFF, 0.10)); context.setLineWidth(4); context.strokePath()

    // The gauge from the app: a hexagon ring.
    context.addPath(hexagon(center: CGPoint(x: 512, y: 512), radius: 282, corner: 34))
    context.setStrokeColor(color(0xA99BD0)); context.setLineWidth(46); context.strokePath()

    // Four tally marks and the stroke that makes five.
    context.setLineCap(.round)
    context.setLineWidth(34)
    context.setStrokeColor(color(0xF2F0F7))
    for i in 0..<4 {
        let x = 512 + (CGFloat(i) - 1.5) * 66
        context.move(to: CGPoint(x: x, y: 408)); context.addLine(to: CGPoint(x: x, y: 616))
    }
    context.strokePath()
    context.setStrokeColor(color(0xA99BD0))
    context.move(to: CGPoint(x: 366, y: 440)); context.addLine(to: CGPoint(x: 658, y: 584)); context.strokePath()
    return context.makeImage()!
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let data = NSBitmapImageRep(cgImage: draw(size * scale)).representation(using: .png, properties: [:])!
        try data.write(to: folder.appendingPathComponent("icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
    }
}
