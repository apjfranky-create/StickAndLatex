import Foundation

/// Geometry in unflipped, display-local AppKit points. Only the crop uses top-left pixels.
struct Selection {
  enum Grip: CaseIterable {
    case bottomLeft, bottom, bottomRight, right, topRight, top, topLeft, left
    var x: Int {
      switch self {
      case .bottomLeft, .left, .topLeft: return -1
      case .bottomRight, .right, .topRight: return 1
      default: return 0
      }
    }
    var y: Int {
      switch self {
      case .bottomLeft, .bottom, .bottomRight: return -1
      case .topLeft, .top, .topRight: return 1
      default: return 0
      }
    }
    func point(in rect: CGRect) -> CGPoint {
      CGPoint(
        x: rect.midX + CGFloat(x) * rect.width / 2, y: rect.midY + CGFloat(y) * rect.height / 2)
    }
  }

  let bounds: CGRect
  private(set) var rect: CGRect = .zero
  private var anchor = CGPoint.zero
  private var original = CGRect.zero
  private var grip: Grip?
  private var moving = false
  var valid: Bool { rect.width >= 3 && rect.height >= 3 }

  init(size: CGSize) { bounds = CGRect(origin: .zero, size: size) }

  mutating func set(_ region: CGRect) {
    rect = region.intersection(bounds)
    if !valid { rect = .zero }
  }

  func handle(at point: CGPoint) -> Grip? {
    guard valid else { return nil }
    func distance(_ g: Grip) -> CGFloat {
      let p = g.point(in: rect)
      return hypot(p.x - point.x, p.y - point.y)
    }
    return Grip.allCases.filter { distance($0) <= 7 }.min { distance($0) < distance($1) }
  }

  mutating func begin(_ point: CGPoint) {
    anchor = point
    original = rect
    grip = handle(at: point)
    moving = grip == nil && valid && rect.contains(point)
    if !moving && grip == nil { rect = .zero }
  }

  mutating func update(_ point: CGPoint) {
    let x = min(max(point.x, 0), bounds.width)
    let y = min(max(point.y, 0), bounds.height)
    if moving {
      rect.origin.x = min(max(0, original.minX + x - anchor.x), bounds.width - rect.width)
      rect.origin.y = min(max(0, original.minY + y - anchor.y), bounds.height - rect.height)
    } else if let grip {
      let x0 = grip.x < 0 ? min(x, original.maxX - 3) : original.minX
      let x1 = grip.x > 0 ? max(x, original.minX + 3) : original.maxX
      let y0 = grip.y < 0 ? min(y, original.maxY - 3) : original.minY
      let y1 = grip.y > 0 ? max(y, original.minY + 3) : original.maxY
      rect = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    } else {
      rect =
        CGRect(x: anchor.x, y: anchor.y, width: x - anchor.x, height: y - anchor.y).standardized
    }
  }

  func crop(_ region: CGRect? = nil, pixels: CGSize) -> CGRect {
    let rect = region ?? self.rect
    let sx = pixels.width / bounds.width
    let sy = pixels.height / bounds.height
    return CGRect(
      x: rect.minX * sx, y: (bounds.height - rect.maxY) * sy,
      width: rect.width * sx, height: rect.height * sy
    )
    .integral.intersection(CGRect(origin: .zero, size: pixels))
  }

  func toolbar(_ size: CGSize, within safe: CGRect) -> CGRect {
    let x = max(safe.minX, min(rect.maxX - size.width, safe.maxX - size.width))
    var y = rect.minY - size.height - 12
    if y < safe.minY { y = max(safe.minY, rect.maxY + 12) }
    if y + size.height > safe.maxY {
      y = min(safe.maxY - size.height, max(safe.minY, rect.minY + 12))
    }
    return CGRect(origin: CGPoint(x: x.rounded(), y: y.rounded()), size: size)
  }
}
