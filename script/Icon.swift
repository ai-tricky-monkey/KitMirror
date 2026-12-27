import AppKit

// A pair of folded arrows. Draw at icon size for consistent light and dark Dock previews.
let size = CGFloat(1024)
let canvas = NSImage(size: NSSize(width: size, height: size))
canvas.lockFocus()
let rect = NSRect(x: 72, y: 73, width: 880, height: 880)
let tile = NSBezierPath(roundedRect: rect, xRadius: 199, yRadius: 199)
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}
func cast(_ blur: CGFloat, _ dy: CGFloat, _ color: NSColor, _ body: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = blur
    shadow.shadowOffset = NSSize(width: 0, height: dy)
    shadow.shadowColor = color
    shadow.set()
    body()
    NSGraphicsContext.restoreGraphicsState()
}
cast(27, -17, color(4, 30, 96, 0.34)) { color(16, 55, 168).setFill(); tile.fill() }
NSGraphicsContext.saveGraphicsState()
tile.addClip()
NSGradient(colors: [color(27, 45, 181), color(19, 99, 233), color(46, 180, 250)])!
    .draw(in: rect, angle: 65)
NSGradient(starting: color(105, 247, 244, 0.58), ending: color(108, 250, 244, 0))!
    .draw(fromCenter: NSPoint(x: 240, y: 956), radius: 0, toCenter: NSPoint(x: 240, y: 956), radius: 628,
          options: [.drawsBeforeStartingLocation])
let bevel = NSBezierPath(roundedRect: rect.insetBy(dx: 4, dy: 4), xRadius: 195, yRadius: 195)
color(255, 255, 255, 0.26).setStroke()
bevel.lineWidth = 8
bevel.stroke()
let highlight = NSBezierPath()
highlight.move(to: NSPoint(x: 78, y: 502))
highlight.curve(to: NSPoint(x: 955, y: 632), controlPoint1: NSPoint(x: 372, y: 691), controlPoint2: NSPoint(x: 700, y: 492))
highlight.line(to: NSPoint(x: 970, y: 990))
highlight.line(to: NSPoint(x: 65, y: 990))
highlight.close()
NSGradient(starting: color(255, 255, 255, 0.005), ending: color(255, 255, 255, 0.115))!.draw(in: highlight, angle: -90)

func relayArrow(_ from: NSColor, _ to: NSColor) {
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 207, y: 479))
    arrow.curve(to: NSPoint(x: 452, y: 714), controlPoint1: NSPoint(x: 207, y: 608), controlPoint2: NSPoint(x: 306, y: 714))
    arrow.line(to: NSPoint(x: 577, y: 714))
    arrow.line(to: NSPoint(x: 577, y: 786))
    arrow.curve(to: NSPoint(x: 622, y: 808), controlPoint1: NSPoint(x: 577, y: 812), controlPoint2: NSPoint(x: 600, y: 824))
    arrow.line(to: NSPoint(x: 807, y: 670))
    arrow.curve(to: NSPoint(x: 807, y: 622), controlPoint1: NSPoint(x: 826, y: 656), controlPoint2: NSPoint(x: 826, y: 636))
    arrow.line(to: NSPoint(x: 622, y: 487))
    arrow.curve(to: NSPoint(x: 577, y: 508), controlPoint1: NSPoint(x: 601, y: 472), controlPoint2: NSPoint(x: 577, y: 483))
    arrow.line(to: NSPoint(x: 577, y: 580))
    arrow.line(to: NSPoint(x: 454, y: 580))
    arrow.curve(to: NSPoint(x: 297, y: 453), controlPoint1: NSPoint(x: 363, y: 580), controlPoint2: NSPoint(x: 334, y: 531))
    arrow.curve(to: NSPoint(x: 207, y: 479), controlPoint1: NSPoint(x: 269, y: 397), controlPoint2: NSPoint(x: 207, y: 418))
    arrow.close()
    cast(24, -13, color(0, 37, 141, 0.32)) { from.setFill(); arrow.fill() }
    NSGradient(starting: from, ending: to)!.draw(in: arrow, angle: 73)
    color(255, 255, 255, 0.55).setStroke()
    arrow.lineWidth = 3
    arrow.stroke()
}
relayArrow(color(200, 237, 255), .white)
let turn = NSAffineTransform()
turn.translateX(by: 1024, yBy: 1024)
turn.rotate(byDegrees: 180)
turn.concat()
relayArrow(color(69, 228, 234), color(189, 255, 249))
NSGraphicsContext.restoreGraphicsState()
canvas.unlockFocus()
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = base * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current?.imageInterpolation = .high
        canvas.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("icon_\(base)x\(base)\(suffix).png"))
    }
}
