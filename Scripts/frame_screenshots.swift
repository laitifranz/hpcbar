// Puts screenshots of the menu in the frame the website draws around them (`.shot-stage` in
// docs/site/index.html): a soft wall, a strip of menu bar with HPCBar's dots, and the menu hanging
// below it with a shadow. The README cannot style an image, so the frame is drawn into the file.
//
//   swift Scripts/frame_screenshots.swift <folder> <menu.png>:<dots> [<menu.png>:<dots> ...]
//
// <dots> is the menu bar item, one word per cluster: ok, maintenance, degraded, major, down or
// none, joined by commas. Every picture gets the height of the tallest, so they line up in a row.
// The screenshots are taken at 2x, as `--snapshot` writes them on a Retina display.
import AppKit

let scale: CGFloat = 2
let side: CGFloat = 40
let top: CGFloat = 46
let bottom: CGFloat = 40
let barHeight: CGFloat = 26

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    CGColor(
        red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let dotColors: [String: CGColor] = [
    "ok": color(0x34C759), "maintenance": color(0x0A84FF), "degraded": color(0xFFCC00),
    "major": color(0xFF9500), "down": color(0xFF3B30), "none": color(0x8E8E93),
]

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("frame_screenshots: \(message)\n".utf8))
    exit(1)
}

struct Shot {
    var url: URL
    var image: CGImage
    var dots: [CGColor]
    /// In points.
    var size: CGSize { CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale) }
}

let arguments = CommandLine.arguments.dropFirst()
guard arguments.count >= 2, let folder = arguments.first else {
    fail("usage: frame_screenshots.swift <folder> <menu.png>:<dots> ...")
}
let shots: [Shot] = arguments.dropFirst().map { argument in
    let parts = argument.split(separator: ":", maxSplits: 1).map(String.init)
    guard parts.count == 2 else { fail("\(argument): give the dots after a colon, such as menu.png:ok,down") }
    let url = URL(fileURLWithPath: parts[0])
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { fail("\(parts[0]) is not a picture") }
    let dots = parts[1].split(separator: ",").map { word in
        guard let color = dotColors[String(word)] else { fail("\(word) is not a kind of dot") }
        return color
    }
    return Shot(url: url, image: image, dots: dots)
}
let tallest = shots.map(\.size.height).max() ?? 0

func draw(_ shot: Shot) -> CGImage? {
    let size = CGSize(width: shot.size.width + 2 * side, height: top + tallest + bottom)
    guard
        let context = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    // Points from the top left, as in the stylesheet.
    context.translateBy(x: 0, y: size.height * scale)
    context.scaleBy(x: scale, y: -scale)

    let stage = CGRect(origin: .zero, size: size)
    context.addPath(CGPath(roundedRect: stage, cornerWidth: 24, cornerHeight: 24, transform: nil))
    context.clip()

    // linear-gradient(165deg, …): towards the bottom, leaning right.
    let angle = 165 * CGFloat.pi / 180
    let direction = CGPoint(x: sin(angle), y: -cos(angle))
    let half = (abs(size.width * direction.x) + abs(size.height * direction.y)) / 2
    let wall = CGGradient(
        colorsSpace: nil, colors: [color(0xD6E1E0), color(0xC3CFDD), color(0xB4BDD2)] as CFArray,
        locations: [0, 0.55, 1])
    if let wall {
        context.drawLinearGradient(
            wall,
            start: CGPoint(x: stage.midX - direction.x * half, y: stage.midY - direction.y * half),
            end: CGPoint(x: stage.midX + direction.x * half, y: stage.midY + direction.y * half),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    // The strip of menu bar, with the dots in their pill at its right end.
    context.setFillColor(color(0xFFFFFF, alpha: 0.34))
    context.fill(CGRect(x: 0, y: 0, width: size.width, height: barHeight))
    let dot: CGFloat = 7
    let gap: CGFloat = 4
    let count = CGFloat(shot.dots.count)
    let pill = CGRect(
        x: size.width - 14 - (count * dot + (count - 1) * gap + 14), y: (barHeight - dot - 6) / 2,
        width: count * dot + (count - 1) * gap + 14, height: dot + 6)
    context.addPath(
        CGPath(roundedRect: pill, cornerWidth: pill.height / 2, cornerHeight: pill.height / 2, transform: nil))
    context.setFillColor(color(0xFFFFFF, alpha: 0.45))
    context.fillPath()
    for (index, fill) in shot.dots.enumerated() {
        context.setFillColor(fill)
        context.fillEllipse(
            in: CGRect(x: pill.minX + 7 + CGFloat(index) * (dot + gap), y: pill.minY + 3, width: dot, height: dot))
    }

    // box-shadow: 0 30px 60px -24px, cast by a smaller shape that the menu then covers.
    let menu = CGRect(origin: CGPoint(x: side, y: top), size: shot.size)
    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -30 * scale), blur: 60 * scale, color: color(0x0A1428, alpha: 0.55))
    context.addPath(
        CGPath(roundedRect: menu.insetBy(dx: 24, dy: 24), cornerWidth: 12, cornerHeight: 12, transform: nil))
    context.setFillColor(color(0x0A1428))
    context.fillPath()
    context.restoreGState()

    let outline = CGPath(roundedRect: menu, cornerWidth: 12, cornerHeight: 12, transform: nil)
    context.saveGState()
    context.addPath(outline)
    context.clip()
    // An image is drawn from its bottom left, so turn this one the right way up again.
    context.translateBy(x: menu.minX, y: menu.maxY)
    context.scaleBy(x: 1, y: -1)
    context.draw(shot.image, in: CGRect(origin: .zero, size: menu.size))
    context.restoreGState()
    context.addPath(outline)
    context.setStrokeColor(color(0x000000, alpha: 0.18))
    context.setLineWidth(0.5)
    context.strokePath()

    // box-shadow: inset 0 0 0 1px.
    context.addPath(
        CGPath(roundedRect: stage.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 23.5, cornerHeight: 23.5, transform: nil))
    context.setStrokeColor(color(0x000000, alpha: 0.06))
    context.setLineWidth(1)
    context.strokePath()
    return context.makeImage()
}

let output = URL(fileURLWithPath: folder, isDirectory: true)
try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for shot in shots {
    let url = output.appending(path: shot.url.lastPathComponent)
    guard let framed = draw(shot),
        let data = NSBitmapImageRep(cgImage: framed).representation(using: .png, properties: [:])
    else { fail("could not draw \(shot.url.lastPathComponent)") }
    do {
        try data.write(to: url)
        print("Wrote \(url.path)")
    } catch {
        fail("could not write \(url.path): \(error.localizedDescription)")
    }
}
