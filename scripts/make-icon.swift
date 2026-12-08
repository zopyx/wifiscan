// make-icon.swift — AirScan app icon generator
//
// Renders every iconset slot natively (no NSImage.lockFocus, no rendering
// handlers): each size is drawn into an explicit CGContext at 4-6x supersample
// and resolved into an exact-pixel NSBitmapImageRep.
//
//   swift scripts/make-icon.swift
//
// Output: Artwork/AirScan.iconset/*.png, Artwork/AirScan-{1024,128,32}.png
// Then:   iconutil -c icns -o Artwork/AirScan.icns Artwork/AirScan.iconset

import AppKit
import CoreGraphics
import Foundation

// MARK: - Design constants (1024 pt design space, y-up)

let D: CGFloat = 1024          // design canvas
let BODY: CGFloat = 824        // squircle body (100 pt margin each side)
let SQUIRCLE_N: CGFloat = 4.0  // superellipse exponent (Big Sur-ish continuous corner)

// Palette
let navy: UInt32   = 0x0B1330  // slightly deeper than spec navy for Dock presence
let navy2: UInt32  = 0x0E1B3C
let indigo: UInt32 = 0x1E3A8A
let teal: UInt32   = 0x0E7490
let ice: UInt32    = 0xF4FBFF  // glyph near-white
let mint: UInt32   = 0x5FE7D2  // connection accent
let mintDeep: UInt32 = 0x2BB9A9
let cyan: UInt32   = 0x22D3EE  // glow

// Glyph geometry: three concentric arcs centred on the dot, opening downward.
let gcx: CGFloat = 512
let gcy: CGFloat = 360
let radii: [CGFloat] = [131, 222, 314]
let arcStart: CGFloat = 43
let arcEnd: CGFloat = 137

func color(_ hex: UInt32, _ alpha: CGFloat = 1.0) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha)
}

func makeGradient(_ stops: [(UInt32, CGFloat, CGFloat)]) -> CGGradient {
    let colors = stops.map { color($0.0, $0.1) } as CFArray
    let locs = stops.map { $0.2 }
    return CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                      colors: colors, locations: locs)!
}

// MARK: - Shapes

/// Superellipse (squircle) inscribed in `size`, centred at `center`.
func squirclePath(size: CGFloat, center: CGPoint, n: CGFloat = SQUIRCLE_N, steps: Int = 1440) -> CGPath {
    let a = size / 2
    var pts: [CGPoint] = []
    pts.reserveCapacity(steps)
    for i in 0..<steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let ct = cos(t), st = sin(t)
        let x = a * copysign(pow(abs(ct), 2 / n), ct)
        let y = a * copysign(pow(abs(st), 2 / n), st)
        pts.append(CGPoint(x: center.x + x, y: center.y + y))
    }
    let p = CGMutablePath()
    p.addLines(between: pts)
    p.closeSubpath()
    return p
}

/// Low-contrast noise tile used to break up 8-bit gradient banding.
func noiseImage(side: Int, amplitude: CGFloat) -> CGImage {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                        bytesPerRow: side * 4, space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    var seed: UInt64 = 0x9E3779B97F4A7C15
    for y in 0..<side {
        for x in 0..<side {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let r = CGFloat((seed >> 33) & 0xFFFF) / 65535.0
            let v = 0.5 + (r - 0.5) * amplitude
            ctx.setFillColor(CGColor(srgbRed: v, green: v, blue: v, alpha: 1))
            ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
        }
    }
    return ctx.makeImage()!
}

// MARK: - Glyph

/// Optical tuning: tiny sizes get slightly heavier strokes and no halo, so the
/// mark keeps its shape after the 6x downsample.
struct Optics {
    var stroke: CGFloat = 55
    var dot: CGFloat = 51
    var glow: CGFloat = 0.38
    var blur: CGFloat = 28
}

func optics(for px: Int) -> Optics {
    if px <= 32 { return Optics(stroke: 58, dot: 52, glow: 0.0, blur: 0) }
    if px <= 64 { return Optics(stroke: 57, dot: 52, glow: 0.30, blur: 26) }
    return Optics()
}

func drawGlyph(_ ctx: CGContext, o: Optics) {
    ctx.saveGState()

    // Single soft bloom around the whole mark, applied to the composited layer
    // so arcs and dot share one glow instead of stacking two.
    if o.glow > 0 {
        ctx.setShadow(offset: .zero, blur: o.blur, color: color(cyan, o.glow))
    }
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)

    // Arcs: build each stroked outline as its own path (a shared path would
    // connect the arcs with straight lines), then fill the union with a
    // subtle vertical gradient so the mark has depth without looking shaded.
    let union = CGMutablePath()
    for r in radii {
        let p = CGMutablePath()
        p.addArc(center: CGPoint(x: gcx, y: gcy), radius: r,
                 startAngle: arcStart * .pi / 180, endAngle: arcEnd * .pi / 180,
                 clockwise: false)
        union.addPath(p.copy(strokingWithWidth: o.stroke, lineCap: .round,
                             lineJoin: .round, miterLimit: 10, transform: .identity))
    }
    ctx.saveGState()
    ctx.addPath(union)
    ctx.clip()
    let gg = makeGradient([(ice, 1.0, 0.0), (0xE9F7FE, 1.0, 1.0)])
    ctx.drawLinearGradient(gg, start: CGPoint(x: gcx, y: 710), end: CGPoint(x: gcx, y: 280), options: [])
    ctx.restoreGState()

    // Dot: mint "connected" accent with a hint of sphere shading.
    let dg = makeGradient([(0x8DEFE2, 1.0, 0.0), (mint, 1.0, 0.5), (mintDeep, 1.0, 1.0)])
    ctx.saveGState()
    let dr = o.dot
    let dotRect = CGRect(x: gcx - dr, y: gcy - dr, width: dr * 2, height: dr * 2)
    ctx.addEllipse(in: dotRect)
    ctx.clip()
    ctx.drawLinearGradient(dg, start: CGPoint(x: gcx - dr * 0.4, y: gcy + dr),
                           end: CGPoint(x: gcx + dr * 0.5, y: gcy - dr), options: [])
    ctx.restoreGState()

    ctx.endTransparencyLayer()
    ctx.restoreGState()
}

// MARK: - Icon

func draw(_ ctx: CGContext, designScale s: CGFloat, o: Optics) {
    ctx.scaleBy(x: s, y: s)          // work in 1024-pt design coordinates
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    let center = CGPoint(x: D / 2, y: D / 2)
    let body = squirclePath(size: BODY, center: center)

    // 1. Drop shadow under the body, drawn inside the 1024 canvas so the
    //    squircle still occupies exactly 824 pt.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 30,
                  color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.25))
    ctx.setFillColor(color(navy))
    ctx.addPath(body)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(body)
    ctx.clip()

    // 2. Body gradient: navy -> indigo -> teal, top-left to bottom-right.
    let g = makeGradient([(navy, 1.0, 0.0), (navy2, 1.0, 0.26), (0x152657, 1.0, 0.46),
                          (0x1A3173, 1.0, 0.62), (0x1B3B80, 1.0, 0.72), (indigo, 1.0, 0.80),
                          (0x16578D, 1.0, 0.88), (0x10628F, 1.0, 0.94), (teal, 1.0, 1.0)])
    let gs = CGPoint(x: 250, y: 980), ge = CGPoint(x: 800, y: 20)
    ctx.drawLinearGradient(g, start: gs, end: ge, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

    // 3. Soft inner top highlight (white 9% -> clear).
    let h = makeGradient([(0xFFFFFF, 0.09, 0.0), (0xFFFFFF, 0.0, 1.0)])
    ctx.drawLinearGradient(h, start: CGPoint(x: 512, y: 960), end: CGPoint(x: 512, y: 600), options: [])

    // 4. Restrained gloss at the upper-left.
    let sheen = makeGradient([(0xFFFFFF, 0.055, 0.0), (0xFFFFFF, 0.0, 1.0)])
    ctx.drawRadialGradient(sheen, startCenter: CGPoint(x: 340, y: 820), startRadius: 0,
                           endCenter: CGPoint(x: 340, y: 820), endRadius: 400, options: [])

    // 5. Cyan bloom behind the glyph so the mark lifts off the navy.
    let bloom = makeGradient([(cyan, 0.14, 0.0), (cyan, 0.05, 0.5), (cyan, 0.0, 1.0)])
    ctx.drawRadialGradient(bloom, startCenter: CGPoint(x: gcx, y: gcy + 170), startRadius: 0,
                           endCenter: CGPoint(x: gcx, y: gcy + 170), endRadius: 400, options: [])

    // 6. Dither to kill gradient banding.
    let n = noiseImage(side: 160, amplitude: 1.0)
    ctx.saveGState()
    ctx.setBlendMode(.overlay)
    ctx.setAlpha(0.05)
    var y: CGFloat = 96
    while y < 928 {
        var x: CGFloat = 96
        while x < 928 {
            ctx.draw(n, in: CGRect(x: x, y: y, width: 208, height: 208))
            x += 208
        }
        y += 208
    }
    ctx.restoreGState()

    // 7. Glyph.
    drawGlyph(ctx, o: o)

    // 8. Vignette: settles the corners so the icon reads deep, not flat.
    let vg = makeGradient([(0x000000, 0.0, 0.0), (0x000000, 0.16, 1.0)])
    ctx.drawRadialGradient(vg, startCenter: center, startRadius: 250,
                           endCenter: center, endRadius: 620, options: [])

    // 9. Bottom inner shade.
    let shade = makeGradient([(0x000000, 0.0, 0.0), (0x000000, 0.09, 1.0)])
    ctx.drawLinearGradient(shade, start: CGPoint(x: 512, y: 440), end: CGPoint(x: 512, y: 104), options: [])

    // 10. Light rim, 2 pt wide, inset 1 pt: separates the body from a dark Dock.
    ctx.setLineWidth(2.0)
    ctx.setStrokeColor(color(0xFFFFFF, 0.24))
    ctx.addPath(squirclePath(size: BODY - 2, center: center))
    ctx.strokePath()

    ctx.restoreGState()
}

// MARK: - Render pipeline

func makeContext(_ px: Int) -> CGContext {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: cs,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.clear(CGRect(x: 0, y: 0, width: px, height: px))
    return ctx
}

func render(px: Int) -> NSBitmapImageRep {
    // Supersample, then resolve to the exact pixel size.
    let ss = px <= 64 ? 6 : (px <= 256 ? 5 : (px <= 512 ? 3 : 2))
    let hi = px * ss
    let hctx = makeContext(hi)
    draw(hctx, designScale: CGFloat(hi) / D, o: optics(for: px))
    let hiImg = hctx.makeImage()!

    let fctx = makeContext(px)
    fctx.interpolationQuality = .high
    fctx.draw(hiImg, in: CGRect(x: 0, y: 0, width: px, height: px))
    let final = fctx.makeImage()!

    let rep = NSBitmapImageRep(cgImage: final)
    rep.size = NSSize(width: px, height: px)
    return rep
}

func writePNG(_ px: Int, to url: URL) throws {
    let rep = render(px: px)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "icon", code: 1, userInfo: [NSLocalizedDescriptionKey: "png encode failed"])
    }
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                            withIntermediateDirectories: true)
    try data.write(to: url)
    print("  \(url.lastPathComponent)  \(rep.pixelsWide)x\(rep.pixelsHigh)  \(data.count) bytes")
}

// MARK: - Main

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let art = root.appendingPathComponent("Artwork")
let set = art.appendingPathComponent("AirScan.iconset")

let slots: [(String, Int)] = [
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

print("Rendering iconset into \(set.path)")
for (name, px) in slots {
    try writePNG(px, to: set.appendingPathComponent(name))
}

print("Rendering previews")
for px in [1024, 128, 32] {
    try writePNG(px, to: art.appendingPathComponent("AirScan-\(px).png"))
}
print("done")
