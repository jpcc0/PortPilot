// Render each icon size at its own pixel scale. A USB-C receptacle and a
// single routed cable form the letter P, with fewer details at menu sizes.
import AppKit

func paint(_ context: CGContext, pixels: Int) {
    let scale = CGFloat(pixels) / 1024
    context.scaleBy(x: scale, y: scale)
    let small = pixels <= 32
    func color(_ hex: Int, alpha: CGFloat = 1) -> CGColor {
        return CGColor(red: CGFloat((hex >> 16) & 255) / 255,
                       green: CGFloat((hex >> 8) & 255) / 255,
                       blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    func inset(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
               _ radius: CGFloat, _ top: Int, _ bottom: Int) {
        context.saveGState()
        context.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height),
                               cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.clip()
        let gradient = CGGradient(colorsSpace: nil, colors: [color(top), color(bottom)] as CFArray,
                                  locations: [0, 1])!
        context.drawLinearGradient(gradient, start: CGPoint(x: x, y: y + height),
                                   end: CGPoint(x: x, y: y), options: [])
        context.restoreGState()
    }

    inset(100, 100, 824, 824, 184, 0x7bcfff, 0x063997)
    inset(104, 106, 816, 810, 180, 0x2894f7, 0x0944bf)

    context.saveGState()
    if !small {
        context.setShadow(offset: CGSize(width: 0, height: -10 * scale),
                          blur: 16 * scale, color: color(0x00206a, alpha: 0.45))
    }
    context.setLineWidth(small ? 84 : 70)
    context.setLineCap(.round)
    context.setStrokeColor(color(0xeef9ff))
    context.move(to: CGPoint(x: 324, y: 512))
    context.addLine(to: CGPoint(x: 324, y: 382))
    context.addCurve(to: CGPoint(x: 444, y: 262), control1: CGPoint(x: 324, y: 313),
                     control2: CGPoint(x: 375, y: 262))
    context.addLine(to: CGPoint(x: 548, y: 262))
    context.addCurve(to: CGPoint(x: 654, y: 348), control1: CGPoint(x: 608, y: 262),
                     control2: CGPoint(x: 642, y: 294))
    context.strokePath()
    context.setFillColor(color(0x91ffed))
    context.fillEllipse(in: CGRect(x: 585, y: 280, width: 144, height: 144))
    context.restoreGState()

    inset(215, 460, 594, 320, 160, 0xffffff, 0xc3e4ff)
    inset(270, 515, 484, 210, 105, 0x001e55, 0x133c76)
    inset(331, 588, 362, 64, 32, 0xbbfffa, 0x50e5eb)
    if !small {
        for x in stride(from: 412, through: 592, by: 36) {
            inset(CGFloat(x), 591, 20, 31, 5, 0x139fb9, 0x017892)
        }
    }
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let width = size * scale
        let canvas = CGContext(data: nil, width: width, height: width, bitsPerComponent: 8,
                               bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        paint(canvas, pixels: width)
        let bitmap = NSBitmapImageRep(cgImage: canvas.makeImage()!)
        let suffix = scale == 2 ? "@2x" : ""
        let file = directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: file)
    }
}
