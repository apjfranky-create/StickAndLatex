import AppKit
import Foundation

let dir = URL(fileURLWithPath: "AppIcon.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let pixels = s * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = g
    let k = CGFloat(pixels) / 1024
    g.cgContext.scaleBy(x: k, y: k)
    let bg = NSBezierPath(
      roundedRect: NSRect(x: 94, y: 94, width: 836, height: 836), xRadius: 190, yRadius: 190)
    NSGradient(colors: [
      NSColor(srgbRed: 0.09, green: 0.13, blue: 0.62, alpha: 1),
      NSColor(srgbRed: 0.01, green: 0.36, blue: 0.91, alpha: 1),
      NSColor(srgbRed: 0.015, green: 0.64, blue: 0.98, alpha: 1),
    ])!.draw(in: bg, angle: 112)
    g.cgContext.translateBy(x: 512, y: 512)
    g.cgContext.scaleBy(x: 0.88, y: 0.88)
    g.cgContext.translateBy(x: -512, y: -512)
    let corners = NSBezierPath()
    for x in [-1.0, 1.0] {
      for y in [-1.0, 1.0] {
        func p(_ a: Double, _ b: Double) -> NSPoint { NSPoint(x: 512 + x * a, y: 512 + y * b) }
        corners.move(to: p(150, 298))
        corners.line(to: p(233, 298))
        corners.curve(to: p(298, 233), controlPoint1: p(274, 298), controlPoint2: p(298, 274))
        corners.line(to: p(298, 150))
      }
    }
    NSColor(srgbRed: 0.56, green: 0.98, blue: 1, alpha: 1).setStroke()
    corners.lineWidth = pixels <= 32 ? 70 : 55
    corners.lineCapStyle = .round
    corners.stroke()
    let sigma = NSBezierPath()
    sigma.move(to: NSPoint(x: 665, y: 656))
    sigma.line(to: NSPoint(x: 665, y: 701))
    sigma.line(to: NSPoint(x: 360, y: 701))
    sigma.line(to: NSPoint(x: 546, y: 512))
    sigma.line(to: NSPoint(x: 360, y: 323))
    sigma.line(to: NSPoint(x: 665, y: 323))
    sigma.line(to: NSPoint(x: 665, y: 368))
    sigma.lineJoinStyle = .round
    sigma.lineCapStyle = .round
    sigma.lineWidth = pixels <= 32 ? 90 : 77
    NSColor.white.setStroke()
    sigma.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let filename = "icon_\(s)x\(s)" + (scale == 1 ? "" : "@2x") + ".png"
    try rep.representation(using: .png, properties: [:])!.write(
      to: dir.appendingPathComponent(filename))
  }
}
