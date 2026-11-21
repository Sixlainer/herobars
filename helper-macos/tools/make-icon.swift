import AppKit

let size = 1024
let path = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

guard
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
    let context = NSGraphicsContext(bitmapImageRep: bitmap)
else { exit(1) }

NSGraphicsContext.current = context

let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let shape = NSBezierPath(roundedRect: tile, xRadius: 186, yRadius: 186)
NSGradient(
    starting: NSColor(calibratedRed: 0.13, green: 0.14, blue: 0.19, alpha: 1),
    ending: NSColor(calibratedRed: 0.05, green: 0.05, blue: 0.08, alpha: 1)
)?.draw(in: shape, angle: -90)

let bars: [(length: CGFloat, color: NSColor)] = [
    (520, NSColor(calibratedRed: 0.62, green: 0.36, blue: 0.96, alpha: 1)),
    (330, NSColor(calibratedRed: 0.30, green: 0.62, blue: 1.00, alpha: 1)),
    (440, NSColor(calibratedRed: 1.00, green: 0.78, blue: 0.22, alpha: 1)),
]
let height: CGFloat = 96
let gap: CGFloat = 76
let top = tile.midY + (height * 3 + gap * 2) / 2
for (index, bar) in bars.enumerated() {
    let y = top - height - CGFloat(index) * (height + gap)
    NSColor(calibratedWhite: 1, alpha: 0.07).setFill()
    NSBezierPath(roundedRect: NSRect(x: 252, y: y, width: 520, height: height), xRadius: 48, yRadius: 48).fill()
    bar.color.setFill()
    NSBezierPath(roundedRect: NSRect(x: 252, y: y, width: bar.length, height: height), xRadius: 48, yRadius: 48).fill()
}

context.flushGraphics()
guard let png = bitmap.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: path))
