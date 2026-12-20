// Renders the SiriMote Amp app icon programmatically with CoreGraphics and writes the PNGs of
// a macOS .iconset. No external assets, no trademarks — a stylized Siri Remote silhouette on a
// blue gradient, with sound/IR waves rising from it (the remote controlling the amp).
//
//   swift tools/make_icon.swift <output.iconset dir>
//   iconutil -c icns <output.iconset>            # -> <output>.icns
//
// Also writes menubar-template.png (a black-on-transparent remote glyph) next to the iconset,
// for a template menu-bar image.

import Cocoa
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

/// Draws the icon artwork into a context of side `S`. If `template` is true, draws only a flat
/// black silhouette on a transparent background (for a menu-bar template image).
func draw(_ ctx: CGContext, _ S: CGFloat, template: Bool) {
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)

    // Remote geometry (shared by both styles).
    let cx = S * 0.5
    let cy = S * 0.39
    let rw = S * 0.30
    let rh = S * 0.46
    let remote = CGRect(x: cx - rw/2, y: cy - rh/2, width: rw, height: rh)
    let rr = rw * 0.40
    let remotePath = CGPath(roundedRect: remote, cornerWidth: rr, cornerHeight: rr, transform: nil)
    let padR = rw * 0.30
    let padC = CGPoint(x: cx, y: cy + rh * 0.24)
    let btnC = CGPoint(x: cx, y: cy - rh * 0.26)
    let btnR = rw * 0.085

    if template {
        // Flat black glyph: remote body with the touchpad punched out, plus three waves.
        ctx.setFillColor(rgb(0, 0, 0, 1))
        let body = CGMutablePath()
        body.addPath(remotePath)
        body.addEllipse(in: CGRect(x: padC.x - padR, y: padC.y - padR, width: padR*2, height: padR*2))
        ctx.addPath(body)
        ctx.fillPath(using: .evenOdd)
        ctx.addArc(center: btnC, radius: btnR, startAngle: 0, endAngle: .pi*2, clockwise: false)
        ctx.fillPath()
        drawWaves(ctx, S: S, top: remote.maxY, cx: cx, color: rgb(0,0,0,1), width: S*0.03,
                  radii: [rw*0.40, rw*0.61, rw*0.82], alphas: [1, 1, 1])
        return
    }

    let cs = CGColorSpaceCreateDeviceRGB()

    // Background rounded square (Big Sur grid: ~0.8 of the canvas, centered, with a soft shadow).
    let m = S * 0.092
    let side = S - 2*m
    let bg = CGRect(x: m, y: m, width: side, height: side)
    let bgR = side * 0.2237
    let bgPath = CGPath(roundedRect: bg, cornerWidth: bgR, cornerHeight: bgR, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -S*0.012), blur: S*0.03, color: rgb(0,0,0,0.28))
    ctx.addPath(bgPath); ctx.setFillColor(rgb(0.15, 0.21, 0.52)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(bgPath); ctx.clip()
    let grad = CGGradient(colorsSpace: cs, colors: [rgb(0.38, 0.58, 0.97), rgb(0.13, 0.19, 0.50)] as CFArray,
                          locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: S), end: CGPoint(x: 0, y: 0), options: [])
    let sheen = CGGradient(colorsSpace: cs, colors: [rgb(1,1,1,0.20), rgb(1,1,1,0)] as CFArray,
                           locations: [0, 1])!
    ctx.drawLinearGradient(sheen, start: CGPoint(x: 0, y: S), end: CGPoint(x: 0, y: S*0.55), options: [])
    ctx.restoreGState()

    // Everything from here stays inside the rounded square.
    ctx.saveGState()
    ctx.addPath(bgPath); ctx.clip()

    // Sound / IR waves rising from the top of the remote (behind nothing; drawn first so the
    // remote's shadow sits over them a touch).
    drawWaves(ctx, S: S, top: remote.maxY + S*0.01, cx: cx, color: rgb(1.0, 0.80, 0.35), width: S*0.024,
              radii: [rw*0.40, rw*0.61, rw*0.82], alphas: [0.95, 0.70, 0.45])

    // Remote body with a soft shadow and a faint top-to-bottom sheen.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -S*0.010), blur: S*0.028, color: rgb(0,0,0,0.30))
    ctx.addPath(remotePath); ctx.setFillColor(rgb(0.96, 0.97, 0.99)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(remotePath); ctx.clip()
    let bodyGrad = CGGradient(colorsSpace: cs, colors: [rgb(1,1,1,1), rgb(0.88, 0.90, 0.94)] as CFArray,
                              locations: [0, 1])!
    ctx.drawLinearGradient(bodyGrad, start: CGPoint(x: 0, y: remote.maxY), end: CGPoint(x: 0, y: remote.minY), options: [])
    ctx.restoreGState()

    // Touchpad: a subtly recessed circle with a thin ring.
    ctx.saveGState()
    let padRect = CGRect(x: padC.x - padR, y: padC.y - padR, width: padR*2, height: padR*2)
    let padGrad = CGGradient(colorsSpace: cs, colors: [rgb(0.82, 0.85, 0.90), rgb(0.90, 0.92, 0.95)] as CFArray,
                             locations: [0, 1])!
    ctx.addEllipse(in: padRect); ctx.clip()
    ctx.drawLinearGradient(padGrad, start: CGPoint(x: 0, y: padC.y + padR), end: CGPoint(x: 0, y: padC.y - padR), options: [])
    ctx.restoreGState()
    ctx.setStrokeColor(rgb(0.72, 0.76, 0.83)); ctx.setLineWidth(S*0.008)
    ctx.addEllipse(in: padRect.insetBy(dx: S*0.004, dy: S*0.004)); ctx.strokePath()

    // A small accent button below the pad (power/mic) in the amp's warm accent.
    ctx.setFillColor(rgb(0.20, 0.26, 0.42))
    ctx.addArc(center: btnC, radius: btnR, startAngle: 0, endAngle: .pi*2, clockwise: false)
    ctx.fillPath()

    ctx.restoreGState()
}

/// Concentric upward-opening arcs centered at (cx, top), like a signal radiating from the remote.
func drawWaves(_ ctx: CGContext, S: CGFloat, top: CGFloat, cx: CGFloat, color: CGColor,
               width: CGFloat, radii: [CGFloat], alphas: [CGFloat]) {
    ctx.saveGState()
    ctx.setLineCap(.round)
    ctx.setLineWidth(width)
    let center = CGPoint(x: cx, y: top)
    for (i, r) in radii.enumerated() {
        let a = alphas[min(i, alphas.count - 1)]
        ctx.setStrokeColor(color.copy(alpha: a) ?? color)
        ctx.addArc(center: center, radius: r, startAngle: .pi * 0.18, endAngle: .pi * 0.82, clockwise: false)
        ctx.strokePath()
    }
    ctx.restoreGState()
}

func makePNG(size S: Int, template: Bool) -> Data {
    let cs = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data: nil, width: S, height: S, bitsPerComponent: 8, bytesPerRow: 0,
                        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(ctx, CGFloat(S), template: template)
    let img = ctx.makeImage()!
    let out = NSMutableData()
    let dst = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, img, nil)
    CGImageDestinationFinalize(dst)
    return out as Data
}

// --- main ---
let args = CommandLine.arguments
guard args.count >= 2 else { FileHandle.standardError.write("usage: make_icon.swift <out.iconset>\n".data(using: .utf8)!); exit(2) }
let iconset = args[1]
let fm = FileManager.default
try? fm.createDirectory(atPath: iconset, withIntermediateDirectories: true)

let variants: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in variants {
    let data = makePNG(size: px, template: false)
    try! data.write(to: URL(fileURLWithPath: "\(iconset)/\(name).png"))
}
// Menu-bar template images (1x/2x), written beside the iconset.
let parent = (iconset as NSString).deletingLastPathComponent
try! makePNG(size: 18, template: true).write(to: URL(fileURLWithPath: "\(parent)/menubar-template.png"))
try! makePNG(size: 36, template: true).write(to: URL(fileURLWithPath: "\(parent)/menubar-template@2x.png"))
print("wrote \(variants.count) icon PNGs to \(iconset) and menu-bar template to \(parent)")
