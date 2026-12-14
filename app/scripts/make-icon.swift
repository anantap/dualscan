// Draws the Dual Scan app icon in Ukur's language: a black macOS tile with the corners of a
// 3:2 film frame in off-white pixels around one blue square, the frame being scanned.
// Pixels sit on a 20-cell grid (the tile spans cells 2–18), like Ukur's own icon.
// Each size is drawn on its own, with every pixel snapped, so small sizes stay sharp.
// Usage: swift app/scripts/make-icon.swift <AppIcon.appiconset dir>
import AppKit

let dir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
let white: UInt32 = 0xF2F2F2, blue: UInt32 = 0x7C7CFF

/// Pixels in grid cells (x, y from the top left, w, h).
let frameCorners: [(CGFloat, CGFloat, CGFloat, CGFloat)] = {
    let x0: CGFloat = 5.5, y0: CGFloat = 7, x1: CGFloat = 14.5, y1: CGFloat = 13
    var r: [(CGFloat, CGFloat, CGFloat, CGFloat)] = []
    for (cx, dx) in [(x0, CGFloat(1)), (x1 - 1, -1)] {
        for (cy, dy) in [(y0, CGFloat(1)), (y1 - 1, -1)] {
            r.append((min(cx, cx + dx), cy, 2, 1))       // arm along the top / bottom
            r.append((cx, min(cy, cy + dy), 1, 2))       // arm along the side
        }
    }
    return r
}()
let spot: (CGFloat, CGFloat, CGFloat, CGFloat) = (9, 9, 2, 2)

func draw(size S: Int) -> Data {
    let s = CGFloat(S), k = s / 1024
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

    // The macOS tile: 824 of 1024, with Apple's corner.
    let tile = CGRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 186 * k, cornerHeight: 186 * k, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: color(0x000000, 0.4))
    ctx.addPath(tilePath); ctx.setFillColor(color(0x000000)); ctx.fillPath()
    ctx.restoreGState()

    // Hairline round the tile so it holds on a dark Dock.
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    ctx.addPath(tilePath)
    ctx.setStrokeColor(color(0xFFFFFF, 0.14)); ctx.setLineWidth(max(1, 6 * k)); ctx.strokePath()
    ctx.restoreGState()

    // Pixels, snapped to whole device pixels.
    let cell = 824 * k / 16, origin = 100 * k - 2 * cell
    ctx.setShouldAntialias(false)
    func px(_ r: (CGFloat, CGFloat, CGFloat, CGFloat), _ hex: UInt32) {
        let x = (origin + r.0 * cell).rounded(), y = (origin + r.1 * cell).rounded()
        let x2 = (origin + (r.0 + r.2) * cell).rounded(), y2 = (origin + (r.1 + r.3) * cell).rounded()
        ctx.setFillColor(color(hex))
        ctx.fill(CGRect(x: x, y: s - y2, width: max(1, x2 - x), height: max(1, y2 - y)))
    }
    frameCorners.forEach { px($0, white) }
    px(spot, blue)

    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base).png" : "icon_\(base)@2x.png"
        try! draw(size: base * scale).write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
        print("wrote \(name)")
    }
}
