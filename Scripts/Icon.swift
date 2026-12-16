import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let width = points * scale
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: width,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.cgContext.scaleBy(x: CGFloat(width) / 100, y: CGFloat(width) / 100)
        NSColor(white: 0.06, alpha: 1).setFill()
        NSBezierPath(roundedRect: CGRect(x: 8, y: 8, width: 84, height: 84), xRadius: 19, yRadius: 19).fill()
        let loop = NSBezierPath(ovalIn: CGRect(x: 22, y: 32, width: 56, height: 36))
        loop.lineWidth = 6
        NSColor(red: 0.69, green: 0.91, blue: 0.91, alpha: 1).setStroke()
        loop.stroke()
        NSGraphicsContext.current = nil
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
