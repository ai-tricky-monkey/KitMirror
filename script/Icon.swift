import AppKit

let size = CGFloat(1024)
let canvas = NSImage(size: NSSize(width: size, height: size))
canvas.lockFocus()
let shape = NSBezierPath(roundedRect: NSRect(x: 65,y: 65,width: 894,height: 894),
                         xRadius: 206, yRadius: 206)
let blue = NSColor(srgbRed: 0.13, green: 0.35, blue: 0.96, alpha: 1)
let navy = NSColor(srgbRed: 0.12, green: 0.13, blue: 0.43, alpha: 1)
NSGradient(starting: navy, ending: blue)!.draw(in: shape, angle: 58)
for (index, y) in [315, 476, 637].enumerated() {
    let tile = NSBezierPath()
    let center = CGFloat(y)
    tile.move(to: CGPoint(x: 512, y: center + 133))
    tile.line(to: CGPoint(x: 817, y: center))
    tile.line(to: CGPoint(x: 512, y: center - 133))
    tile.line(to: CGPoint(x: 207, y: center))
    tile.close()
    let color = [NSColor.systemMint, NSColor.cyan, NSColor.white][index]
    tile.lineWidth = 32
    tile.lineJoinStyle = .round
    color.setFill()
    color.setStroke()
    tile.fill()
    tile.stroke()
}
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
