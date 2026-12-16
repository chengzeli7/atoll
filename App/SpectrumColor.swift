import CoreGraphics
import Foundation

// Sample a small sRGB grid. Weight chromatic pixels so white margins and black
// backgrounds don't wash out the hue of the subject.
enum SpectrumColor {
    static func accent(_ image: CGImage) -> CGColor {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard
            let grid = CGContext(
                data: nil, width: 16, height: 16, bitsPerComponent: 8,
                bytesPerRow: 64, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let pixels = grid.data?.assumingMemoryBound(to: UInt8.self)
        else { return normalized(hue: 196) }
        grid.interpolationQuality = .high
        grid.draw(image, in: CGRect(x: 0, y: 0, width: 16, height: 16))
        var x = 0.0
        var y = 0.0
        func linear(_ byte: UInt8) -> Double {
            let c = Double(byte) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        for offset in stride(from: 0, to: 1024, by: 4) where pixels[offset + 3] > 128 {
            let r = linear(pixels[offset])
            let g = linear(pixels[offset + 1])
            let b = linear(pixels[offset + 2])
            let l = cbrt(0.41222147 * r + 0.53633254 * g + 0.05144599 * b)
            let m = cbrt(0.21190350 * r + 0.68069955 * g + 0.10739695 * b)
            let s = cbrt(0.08830246 * r + 0.28171884 * g + 0.62997870 * b)
            let a = 1.97799850 * l - 2.42859221 * m + 0.45059371 * s
            let blue = 0.02590404 * l + 0.78277177 * m - 0.80867577 * s
            let chroma = hypot(a, blue)
            if chroma < 0.024 { continue }
            x += a * chroma
            y += blue * chroma
        }
        return normalized(hue: hypot(x, y) < 0.001 ? 196 : atan2(y, x) * 180 / .pi)
    }

    static func normalized(hue: Double) -> CGColor {
        let radians = hue * .pi / 180
        let a = 0.085 * cos(radians)
        let b = 0.085 * sin(radians)
        let l = pow(0.84 + 0.39633778 * a + 0.21580376 * b, 3.0)
        let m = pow(0.84 - 0.10556135 * a - 0.06385417 * b, 3.0)
        let s = pow(0.84 - 0.08948418 * a - 1.29148555 * b, 3.0)
        func encoded(_ v: Double) -> CGFloat {
            let c = min(1, max(0, v))
            return c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055
        }
        return CGColor(
            srgbRed: encoded(4.07674166 * l - 3.30771159 * m + 0.23096993 * s),
            green: encoded(-1.268438 * l + 2.6097574 * m - 0.3413194 * s),
            blue: encoded(-0.00419609 * l - 0.70341861 * m + 1.70761470 * s), alpha: 1)
    }
}
