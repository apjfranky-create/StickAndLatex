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
    NSGradient(
      starting: NSColor(srgbRed: 0.34, green: 0.25, blue: 0.77, alpha: 1),
      ending: NSColor(srgbRed: 0.15, green: 0.64, blue: 0.85, alpha: 1))!.draw(in: bg, angle: 60)
    let corners = NSBezierPath()
    for x in [-1.0, 1.0] {
      for y in [-1.0, 1.0] {
        func p(_ a: Double, _ b: Double) -> NSPoint { NSPoint(x: 512 + x * a, y: 512 + y * b) }
        corners.move(to: p(151, 285))
        corners.line(to: p(216, 285))
        corners.curve(to: p(285, 216), controlPoint1: p(261, 285), controlPoint2: p(285, 261))
        corners.line(to: p(285, 151))
      }
    }
    NSColor.white.withAlphaComponent(0.70).setStroke()
    corners.lineWidth = 38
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
    sigma.lineWidth = 65
    NSColor.white.setStroke()
    sigma.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let filename = "icon_\(s)x\(s)" + (scale == 1 ? "" : "@2x") + ".png"
    try rep.representation(using: .png, properties: [:])!.write(
      to: dir.appendingPathComponent(filename))
  }
}
