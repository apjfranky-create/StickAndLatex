import AppKit

extension NSBezierPath {
  static func viewfinder(_ rect: CGRect, arm: CGFloat) -> NSBezierPath {
    let path = NSBezierPath()
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    for x in [CGFloat(-1), 1] {
      for y in [CGFloat(-1), 1] {
        let corner = CGPoint(x: rect.midX + x * rect.width / 2, y: rect.midY + y * rect.height / 2)
        path.move(to: CGPoint(x: corner.x - x * arm, y: corner.y))
        path.line(to: corner)
        path.line(to: CGPoint(x: corner.x, y: corner.y - y * arm))
      }
    }
    return path
  }
}

/// Drawn in the excluded overlay, so the readout never intercepts a click or enters a crop.
struct CaptureBadge {
  let text: String
  let frame: CGRect
  private let label: NSAttributedString

  init(region: CGRect?, pixels: CGSize?, safe: CGRect, toolbar: CGRect?) {
    if let pixels {
      text = "\(Int(pixels.width)) × \(Int(pixels.height)) px"
    } else {
      text = "Drag to select"
    }
    label = NSAttributedString(
      string: text,
      attributes: [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold),
        .foregroundColor: NSColor.white,
      ])
    let size = CGSize(width: ceil(label.size().width) + 43, height: 28)
    let top = safe.maxY - size.height
    guard let region else {
      frame = CGRect(origin: CGPoint(x: safe.minX, y: top), size: size)
      return
    }
    let x = max(safe.minX, min(region.minX.rounded(), safe.maxX - size.width))
    let y = max(safe.minY, region.maxY.rounded(.up) + 8)
    let above = CGRect(origin: CGPoint(x: x, y: y), size: size)
    let bar = toolbar?.insetBy(dx: -6, dy: -6) ?? .null
    var positions = [above]
    if above.intersects(bar) {
      positions.append(above.offsetBy(dx: 0, dy: bar.maxY + 1 - y))
      for side in [bar.minX - size.width - 1, bar.maxX + 1] {
        positions.append(CGRect(origin: CGPoint(x: side, y: min(y, top)), size: size))
      }
    }
    // Near the menu bar, leave tiny selections and their handles unobstructed.
    let inset = min(top, region.maxY.rounded(.down) - size.height - 8)
    if region.width < size.width + 16 || region.height < size.height + 16 {
      for side in [region.maxX + 10, region.minX - size.width - 10] {
        positions.append(CGRect(origin: CGPoint(x: side.rounded(), y: inset), size: size))
      }
    }
    let insideX = min(safe.maxX - size.width, max(x, region.minX.rounded() + 10))
    positions.append(CGRect(origin: CGPoint(x: insideX, y: inset), size: size))
    positions.append(CGRect(origin: CGPoint(x: x, y: top), size: size))
    frame =
      positions.first { safe.contains($0) && !$0.intersects(bar) }
      ?? CGRect(origin: CGPoint(x: x, y: safe.minY), size: size)
  }

  func draw() {
    let path = NSBezierPath(roundedRect: frame, xRadius: 7, yRadius: 7)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowOffset = CGSize(width: 0, height: -1)
    shadow.shadowBlurRadius = 4
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.24)
    shadow.set()
    NSColor(srgbRed: 0.08, green: 0.11, blue: 0.16, alpha: 0.96).setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSColor.white.withAlphaComponent(0.4).setStroke()
    path.lineWidth = 0.75
    path.stroke()

    let center = CGPoint(x: frame.minX + 16, y: frame.midY)
    let corners = NSBezierPath.viewfinder(
      CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12), arm: 3)
    NSColor(srgbRed: 0.35, green: 0.82, blue: 1, alpha: 1).set()
    corners.lineWidth = 1.8
    corners.stroke()
    NSBezierPath(ovalIn: CGRect(x: center.x - 2, y: center.y - 2, width: 4, height: 4)).fill()
    label.draw(at: CGPoint(x: frame.minX + 32, y: (frame.midY - label.size().height / 2).rounded()))
  }
}

extension NSCursor {
  /// The open center keeps the exact pixel under the hotspot visible.
  static let captureCrosshair: NSCursor = {
    let image = NSImage(size: CGSize(width: 30, height: 30), flipped: false) { _ in
      let path = NSBezierPath()
      for sign in [CGFloat(-1), 1] {
        path.move(to: CGPoint(x: 15 + 4 * sign, y: 15))
        path.line(to: CGPoint(x: 15 + 12 * sign, y: 15))
        path.move(to: CGPoint(x: 15, y: 15 + 4 * sign))
        path.line(to: CGPoint(x: 15, y: 15 + 12 * sign))
      }
      path.lineCapStyle = .round
      path.lineWidth = 4.5
      NSColor.white.setStroke()
      path.stroke()
      path.lineWidth = 2.5
      NSColor(srgbRed: 0, green: 0.36, blue: 0.91, alpha: 1).setStroke()
      path.stroke()
      return true
    }
    return NSCursor(image: image, hotSpot: CGPoint(x: 15, y: 15))
  }()
}

/// Keep the glyphs legible even when the nonactivating panel isn't the active app.
final class CaptureButton: NSButton {
  private var hovered = false { didSet { needsDisplay = true } }

  init(_ action: CaptureAction, symbol: String, label: String, shortcut: String) {
    super.init(frame: .zero)
    tag = action.rawValue
    title = ""
    imagePosition = .imageOnly
    isBordered = false
    image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    setAccessibilityLabel(label)
    setAccessibilityHelp("Press \(shortcut)")
    widthAnchor.constraint(equalToConstant: 38).isActive = true
    heightAnchor.constraint(equalToConstant: 34).isActive = true
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self, userInfo: nil))
  }

  required init?(coder: NSCoder) { fatalError() }

  override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }
  override var allowsVibrancy: Bool { false }

  override func mouseEntered(with event: NSEvent) { hovered = true }
  override func mouseExited(with event: NSEvent) { hovered = false }

  override func draw(_ dirtyRect: NSRect) {
    let primary = tag == CaptureAction.latex.rawValue
    let pressed = cell?.isHighlighted == true
    if primary || hovered || pressed {
      let blue = NSColor(srgbRed: 0.02, green: 0.39, blue: 0.89, alpha: 1)
      let fill =
        primary
        ? (blue.blended(withFraction: pressed ? 0.25 : hovered ? 0.12 : 0, of: .black) ?? blue)
        : NSColor.labelColor.withAlphaComponent(pressed ? 0.2 : 0.1)
      fill.setFill()
      NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }
    let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    let ink = NSColor(srgbRed: 0.09, green: 0.13, blue: 0.19, alpha: 1)
    let tint: NSColor = primary || dark ? .white : ink
    let config = NSImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
      .applying(.init(paletteColors: [tint]))
    guard let glyph = image?.withSymbolConfiguration(config) else { return }
    NSGraphicsContext.saveGraphicsState()
    let transform = NSAffineTransform()
    transform.translateX(by: bounds.midX, yBy: bounds.midY)
    if isFlipped { transform.scaleX(by: 1, yBy: -1) }
    if tag == CaptureAction.pin.rawValue { transform.rotate(byDegrees: -42) }
    transform.concat()
    glyph.draw(
      at: CGPoint(x: -glyph.size.width / 2, y: -glyph.size.height / 2),
      from: .zero, operation: .sourceOver, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
  }
}
