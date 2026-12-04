import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let mediaRoot = URL(fileURLWithPath: "demo-media", isDirectory: true)
let frameRoot = URL(fileURLWithPath: "/tmp/sable-frames", isDirectory: true)
let gifRoot = URL(fileURLWithPath: "/tmp/sable-gif", isDirectory: true)
try? FileManager.default.createDirectory(at: mediaRoot, withIntermediateDirectories: true)
try? FileManager.default.createDirectory(at: frameRoot, withIntermediateDirectories: true)
try? FileManager.default.createDirectory(at: gifRoot, withIntermediateDirectories: true)

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

func writePNG(_ image: CGImage, to url: URL) {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
}

func canvas(_ width: Int, _ height: Int, _ draw: (CGContext, CGSize) -> Void) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    let size = CGSize(width: width, height: height)
    ctx.translateBy(x: 0, y: size.height)
    ctx.scaleBy(x: 1, y: -1)
    draw(ctx, size)
    return ctx.makeImage()!
}

func fill(_ ctx: CGContext, _ rect: CGRect, _ paint: CGColor) {
    ctx.setFillColor(paint)
    ctx.fill(rect)
}

func disc(_ ctx: CGContext, _ rect: CGRect, _ paint: CGColor) {
    ctx.setFillColor(paint)
    ctx.fillEllipse(in: rect)
}

func round(_ ctx: CGContext, _ rect: CGRect, _ radius: CGFloat, _ paint: CGColor) {
    ctx.setFillColor(paint)
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    ctx.fillPath()
}

func linear(_ ctx: CGContext, _ colors: [CGColor], _ rect: CGRect, vertical: Bool) {
    guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil) else { return }
    ctx.saveGState()
    ctx.clip(to: rect)
    if vertical {
        ctx.drawLinearGradient(gradient, start: CGPoint(x: rect.midX, y: rect.minY), end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
    } else {
        ctx.drawLinearGradient(gradient, start: CGPoint(x: rect.minX, y: rect.midY), end: CGPoint(x: rect.maxX, y: rect.midY), options: [])
    }
    ctx.restoreGState()
}

func radial(_ ctx: CGContext, _ colors: [CGColor], center: CGPoint, radius: CGFloat) {
    guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil) else { return }
    ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
}

func stamp(_ url: URL, hoursAgo: Double) {
    let date = Date().addingTimeInterval(-hoursAgo * 3600)
    try? FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
}

func save(_ name: String, hoursAgo: Double, _ image: CGImage) {
    let url = mediaRoot.appendingPathComponent(name)
    writePNG(image, to: url)
    stamp(url, hoursAgo: hoursAgo)
}

let window = canvas(1100, 1480) { ctx, size in
    fill(ctx, CGRect(origin: .zero, size: size), color(0.05, 0.045, 0.04))
    radial(ctx, [color(0.91, 0.62, 0.28, 0.55), color(0.91, 0.62, 0.28, 0)], center: CGPoint(x: 390, y: 620), radius: 760)
    linear(ctx, [color(1, 0.86, 0.62), color(0.78, 0.42, 0.16)], CGRect(x: 250, y: 180, width: 250, height: 920), vertical: true)
    fill(ctx, CGRect(x: 180, y: 1120, width: 740, height: 10), color(0.16, 0.13, 0.1))
}

let tea = canvas(1400, 1400) { ctx, size in
    linear(ctx, [color(0.93, 0.86, 0.74), color(0.72, 0.6, 0.44)], CGRect(origin: .zero, size: size), vertical: true)
    disc(ctx, CGRect(x: 390, y: 390, width: 620, height: 620), color(0.22, 0.13, 0.08))
    disc(ctx, CGRect(x: 430, y: 430, width: 540, height: 540), color(0.55, 0.32, 0.14))
    disc(ctx, CGRect(x: 560, y: 500, width: 180, height: 110), color(1, 0.92, 0.78, 0.28))
    ctx.setStrokeColor(color(0.91, 0.66, 0.32))
    ctx.setLineWidth(8)
    ctx.strokeEllipse(in: CGRect(x: 370, y: 370, width: 660, height: 660))
}

let sea = canvas(1800, 1160) { ctx, size in
    linear(ctx, [color(0.05, 0.08, 0.14), color(0.10, 0.18, 0.28), color(0.55, 0.42, 0.28)], CGRect(origin: .zero, size: size), vertical: true)
    fill(ctx, CGRect(x: 0, y: 690, width: size.width, height: 2), color(0.95, 0.9, 0.8, 0.35))
    disc(ctx, CGRect(x: 1360, y: 180, width: 92, height: 92), color(0.96, 0.91, 0.78))
    fill(ctx, CGRect(x: 1394, y: 300, width: 2, height: 360), color(0.96, 0.91, 0.78, 0.25))
}

let lantern = canvas(1200, 1560) { ctx, size in
    fill(ctx, CGRect(origin: .zero, size: size), color(0.08, 0.03, 0.03))
    radial(ctx, [color(0.95, 0.42, 0.16, 0.95), color(0.45, 0.08, 0.05, 0.4), color(0.08, 0.03, 0.03, 0)], center: CGPoint(x: 600, y: 700), radius: 620)
    ctx.setStrokeColor(color(0.91, 0.66, 0.38, 0.8))
    ctx.setLineWidth(3)
    ctx.strokeEllipse(in: CGRect(x: 430, y: 520, width: 340, height: 340))
}

let keys = canvas(1800, 1100) { ctx, size in
    fill(ctx, CGRect(origin: .zero, size: size), color(0.07, 0.065, 0.06))
    let count = 13
    let width = (size.width - 80) / CGFloat(count)
    for index in 0..<count {
        let rect = CGRect(x: 40 + CGFloat(index) * width + 6, y: 80, width: width - 12, height: 900)
        let paint = index == 5 ? color(0.91, 0.66, 0.38) : color(0.94, 0.92, 0.88)
        round(ctx, rect, 10, paint)
    }
    for index in [0, 1, 3, 4, 6, 7, 8, 10, 11] {
        let rect = CGRect(x: 40 + CGFloat(index) * width + width * 0.62, y: 80, width: width * 0.52, height: 540)
        round(ctx, rect, 8, color(0.08, 0.07, 0.06))
    }
}

let paper = canvas(1240, 1600) { ctx, size in
    fill(ctx, CGRect(origin: .zero, size: size), color(0.33, 0.29, 0.24))
    round(ctx, CGRect(x: 140, y: 120, width: 960, height: 1360), 8, color(0.95, 0.91, 0.84))
    fill(ctx, CGRect(x: 230, y: 760, width: 520, height: 4), color(0.75, 0.48, 0.22))
    disc(ctx, CGRect(x: 230, y: 420, width: 70, height: 70), color(0.18, 0.14, 0.1))
}

let grove = canvas(1300, 1720) { ctx, size in
    linear(ctx, [color(0.16, 0.22, 0.16), color(0.05, 0.06, 0.05)], CGRect(origin: .zero, size: size), vertical: true)
    let trunks: [(CGFloat, CGFloat, CGFloat)] = [
        (80, 220, 70), (210, 80, 46), (320, 260, 90), (470, 140, 54),
        (620, 40, 80), (780, 180, 60), (920, 90, 110), (1100, 240, 48),
    ]
    for trunk in trunks {
        round(ctx, CGRect(x: trunk.0, y: trunk.1, width: trunk.2, height: size.height - trunk.1 + 40), 18, color(0.07, 0.08, 0.06))
    }
}

let platform = canvas(1800, 1200) { ctx, size in
    fill(ctx, CGRect(origin: .zero, size: size), color(0.05, 0.05, 0.055))
    ctx.setFillColor(color(0.91, 0.62, 0.28, 0.9))
    ctx.beginPath()
    ctx.move(to: CGPoint(x: 180, y: 980))
    ctx.addLine(to: CGPoint(x: 1620, y: 980))
    ctx.addLine(to: CGPoint(x: 1280, y: 620))
    ctx.addLine(to: CGPoint(x: 520, y: 620))
    ctx.closePath()
    ctx.fillPath()
    disc(ctx, CGRect(x: 860, y: 250, width: 28, height: 28), color(0.96, 0.9, 0.75))
    fill(ctx, CGRect(x: 872, y: 278, width: 3, height: 340), color(0.2, 0.18, 0.16))
}

save("窗光.png", hoursAgo: 2, window)
save("茶.png", hoursAgo: 5, tea)
save("夜海.png", hoursAgo: 9, sea)
save("灯.png", hoursAgo: 14, lantern)
save("键盘.png", hoursAgo: 20, keys)
save("纸.png", hoursAgo: 30, paper)
save("林子.png", hoursAgo: 48, grove)
save("站台.png", hoursAgo: 70, platform)

for index in 1...24 {
    let slide = CGFloat(index - 1) / 23
    let frame = canvas(1280, 720) { ctx, size in
        fill(ctx, CGRect(origin: .zero, size: size), color(0.05, 0.045, 0.04))
        let center = CGPoint(x: 280 + slide * 720, y: 360)
        radial(ctx, [color(0.95, 0.7, 0.35, 0.45), color(0.95, 0.7, 0.35, 0)], center: center, radius: 280)
        ctx.setStrokeColor(color(0.91, 0.66, 0.38, 0.85))
        ctx.setLineWidth(2)
        ctx.strokeEllipse(in: CGRect(x: center.x - 150, y: center.y - 150, width: 300, height: 300))
        round(ctx, CGRect(x: center.x - 7, y: center.y - 110, width: 14, height: 220), 4, color(1, 0.82, 0.5))
    }
    writePNG(frame, to: frameRoot.appendingPathComponent(String(format: "%02d.png", index)))
}

for index in 1...16 {
    let pulse = 0.75 + 0.25 * sin(Double(index) / 16 * .pi * 2)
    let gif = canvas(480, 480) { ctx, size in
        fill(ctx, CGRect(origin: .zero, size: size), color(0.07, 0.03, 0.025))
        radial(
            ctx,
            [color(0.95, 0.45, 0.16, 0.95), color(0.4, 0.08, 0.04, 0)],
            center: CGPoint(x: 240, y: 240),
            radius: 150 * pulse
        )
    }
    writePNG(gif, to: gifRoot.appendingPathComponent(String(format: "%02d.png", index)))
}

print("stills ready")
