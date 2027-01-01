import CoreGraphics
import Foundation
import ImageIO

// Generates the CrediSafe App Store icon deterministically on macOS.
// The asset catalog requires a valid, opaque 1024 × 1024 PNG.
let size = 1024
let outputURL = URL(fileURLWithPath: "CrediSafe/Assets.xcassets/AppIcon.appiconset/AppIcon.png")

// The App Store's large iOS icon must be fully opaque and should not
// carry an alpha channel. Use the supported 32-bit RGBX format, where the
// final byte is padding rather than an alpha component.
guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
    fatalError("Unable to create sRGB color space")
}
let bitmapInfo = CGBitmapInfo.byteOrder32Big.union(
    CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)
)
guard let context = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: size * 4,
    space: colorSpace,
    bitmapInfo: bitmapInfo
) else {
    fatalError("Unable to create opaque RGBX icon context")
}

func color(_ hex: UInt32) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
        green: CGFloat((hex >> 8) & 0xff) / 255,
        blue: CGFloat(hex & 0xff) / 255,
        alpha: 1
    )
}

context.setFillColor(color(0xF6FAF7))
context.fill(CGRect(x: 0, y: 0, width: size, height: size))
context.setLineCap(.round)
context.setLineJoin(.round)
context.interpolationQuality = .high

// Shield silhouette.
let shield = CGMutablePath()
shield.move(to: CGPoint(x: 512, y: 890))
shield.addCurve(
    to: CGPoint(x: 798, y: 754),
    control1: CGPoint(x: 650, y: 858),
    control2: CGPoint(x: 798, y: 820)
)
shield.addLine(to: CGPoint(x: 798, y: 480))
shield.addCurve(
    to: CGPoint(x: 512, y: 145),
    control1: CGPoint(x: 798, y: 315),
    control2: CGPoint(x: 700, y: 185)
)
shield.addCurve(
    to: CGPoint(x: 226, y: 480),
    control1: CGPoint(x: 324, y: 185),
    control2: CGPoint(x: 226, y: 315)
)
shield.addLine(to: CGPoint(x: 226, y: 754))
shield.addCurve(
    to: CGPoint(x: 512, y: 890),
    control1: CGPoint(x: 226, y: 820),
    control2: CGPoint(x: 374, y: 858)
)
shield.closeSubpath()

context.addPath(shield)
context.setFillColor(color(0xEAF4EE))
context.fillPath()
context.addPath(shield)
context.setStrokeColor(color(0x087A52))
context.setLineWidth(34)
context.strokePath()

// A winding road represents a journey, with a broken centre line.
let road = CGMutablePath()
road.move(to: CGPoint(x: 474, y: 225))
road.addCurve(
    to: CGPoint(x: 590, y: 790),
    control1: CGPoint(x: 596, y: 390),
    control2: CGPoint(x: 425, y: 610)
)
context.addPath(road)
context.setStrokeColor(color(0x172B3B))
context.setLineWidth(126)
context.strokePath()

context.addPath(road)
context.setStrokeColor(color(0xFFFFFF))
context.setLineWidth(12)
context.setLineDash(phase: 0, lengths: [34, 28])
context.strokePath()
context.setLineDash(phase: 0, lengths: [])

// A restrained gold star signals the rewards element.
let center = CGPoint(x: 694, y: 692)
let star = CGMutablePath()
for index in 0..<10 {
    let angle = -CGFloat.pi / 2 + CGFloat(index) * CGFloat.pi / 5
    let radius: CGFloat = index.isMultiple(of: 2) ? 49 : 22
    let point = CGPoint(
        x: center.x + cos(angle) * radius,
        y: center.y + sin(angle) * radius
    )
    if index == 0 {
        star.move(to: point)
    } else {
        star.addLine(to: point)
    }
}
star.closeSubpath()
context.addPath(star)
context.setFillColor(color(0xD9A441))
context.fillPath()

guard let image = context.makeImage(),
      image.alphaInfo == .noneSkipLast || image.alphaInfo == .none,
      let destination = CGImageDestinationCreateWithURL(
        outputURL as CFURL,
        "public.png" as CFString,
        1,
        nil
      ) else {
    fatalError("Unable to create app icon PNG without an alpha component")
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else {
    fatalError("Unable to finalize opaque app icon PNG")
}
let attributes = try FileManager.default.attributesOfItem(atPath: outputURL.path)
let byteCount = attributes[.size] as? Int ?? 0
print("Generated \(outputURL.path) (\(byteCount) bytes, 1024 × 1024 RGB)")
