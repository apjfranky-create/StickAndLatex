import AppKit

/// CGWindowList is ordered front to back. Convert Quartz's global top-left
/// coordinates once, before the capture overlay can obscure the target window.
struct SnapWindow: Equatable {
  let frame: CGRect
  let pid: pid_t

  static func local(_ rect: CGRect, screen: CGRect, desktopTop: CGFloat) -> CGRect {
    CGRect(
      x: rect.minX - screen.minX, y: desktopTop - rect.maxY - screen.minY,
      width: rect.width, height: rect.height)
  }

  static func visible(on screen: CGRect, desktopTop: CGFloat) -> [SnapWindow] {
    let entries =
      CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return entries.compactMap { entry in
      guard let layer = entry[kCGWindowLayer as String] as? Int, (0...19).contains(layer),
        let alpha = entry[kCGWindowAlpha as String] as? Double, alpha > 0.05,
        let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
        let dict = entry[kCGWindowBounds as String] as? NSDictionary,
        let bounds = CGRect(dictionaryRepresentation: dict)
      else { return nil }
      let rect = local(bounds, screen: screen, desktopTop: desktopTop)
        .intersection(CGRect(origin: .zero, size: screen.size))
      guard rect.width >= 20, rect.height >= 16 else { return nil }
      return SnapWindow(frame: rect, pid: pid)
    }
  }
}

/// Find straight, sustained changes in brightness at one sample per point.
/// Precompute once per capture. Pointer moves only inspect the resulting lines.
struct PanelEdges {
  private struct Line {
    let value: CGFloat
    let start: CGFloat
    let end: CGFloat

    func covers(_ low: CGFloat, _ high: CGFloat, fraction: CGFloat) -> Bool {
      min(high, end) - max(low, start) >= (high - low) * fraction
    }
  }

  private var vertical: [Line] = []
  private var horizontal: [Line] = []

  init(image: CGImage, size: CGSize) {
    let w = Int(size.width)
    let h = Int(size.height)
    guard w > 1, h > 1,
      let context = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0),
      let pixels = context.data?.assumingMemoryBound(to: UInt8.self)
    else { return }
    defer { withExtendedLifetime(context) {} }
    context.interpolationQuality = .none
    context.translateBy(x: 0, y: size.height)
    context.scaleBy(x: 1, y: -1)
    context.draw(image, in: CGRect(origin: .zero, size: size))
    func scan(count: Int, length: Int, across: Int, along: Int) -> [Line] {
      var lines = [Line]()
      for i in 1..<count {
        var start = -1
        var end = -1
        for j in 0...length {
          let k = i * across + j * along
          if j < length && abs(Int(pixels[k]) - Int(pixels[k - across])) >= 7 {
            if start < 0 { start = j }
            end = j + 1
          } else if start >= 0 && (j == length || j - end >= 2) {
            if end - start >= 42 {
              lines.append(Line(value: CGFloat(i), start: CGFloat(start), end: CGFloat(end)))
            }
            start = -1
          }
        }
      }
      return lines
    }
    vertical = scan(count: w, length: h, across: 1, along: w)
    horizontal = scan(count: h, length: w, across: w, along: 1)
  }

  /// Use only dividers spanning most of the containing pane. Short line
  /// fragments in text, icons and equations must not become selection edges.
  func regions(at point: CGPoint, in window: CGRect) -> [CGRect] {
    var current = window
    var results = [CGRect]()
    for _ in 0..<3 {
      let xs = vertical.filter {
        $0.value > current.minX + 8 && $0.value < current.maxX - 8
          && $0.covers(current.minY, current.maxY, fraction: 0.68)
      }
      let ys = horizontal.filter {
        $0.value > current.minY + 8 && $0.value < current.maxY - 8
          && $0.covers(current.minX, current.maxX, fraction: 0.72)
      }
      let left = xs.last { $0.value <= point.x }?.value ?? current.minX
      let right = xs.first { $0.value > point.x }?.value ?? current.maxX
      let bottom = ys.last { $0.value <= point.y }?.value ?? current.minY
      let top = ys.first { $0.value > point.y }?.value ?? current.maxY
      let region = CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
      guard region.width >= 56, region.height >= 24, region != current else { break }
      results.append(region)
      current = region
    }
    // A card can have its own border without splitting the whole window.
    let xs = vertical.filter {
      $0.value > current.minX && $0.value < current.maxX && $0.start <= point.y && $0.end >= point.y
    }
    let ys = horizontal.filter {
      $0.value > current.minY && $0.value < current.maxY && $0.start <= point.x && $0.end >= point.x
    }
    if let left = xs.last(where: { $0.value <= point.x }),
      let right = xs.first(where: { $0.value > point.x }),
      let bottom = ys.last(where: { $0.value <= point.y }),
      let top = ys.first(where: { $0.value > point.y }),
      right.value - left.value >= 56, top.value - bottom.value >= 42,
      [left, right].allSatisfy({ $0.covers(bottom.value, top.value, fraction: 0.8) }),
      [bottom, top].allSatisfy({ $0.covers(left.value, right.value, fraction: 0.8) })
    {
      results.append(
        CGRect(
          x: left.value, y: bottom.value, width: right.value - left.value,
          height: top.value - bottom.value))
    }
    return results.reversed()
  }
}

struct SnapTargets {
  let windows: [SnapWindow]
  var edges: PanelEdges?

  func window(at point: CGPoint) -> SnapWindow? {
    windows.first { $0.frame.contains(point) }
  }

  func regions(at point: CGPoint, elements: [CGRect] = []) -> [CGRect] {
    guard let window = window(at: point) else { return [] }
    var regions = edges?.regions(at: point, in: window.frame) ?? []
    regions += elements.map { $0.intersection(window.frame) }
    regions.sort { $0.width * $0.height < $1.width * $1.height }
    var chain = [window.frame]
    for rect in regions.reversed() {
      let parent = chain.last!
      guard rect.width >= 16, rect.height >= 12, rect.contains(point),
        parent.insetBy(dx: -2, dy: -2).contains(rect),
        parent.width - rect.width > 6 || parent.height - rect.height > 6
      else { continue }
      chain.append(rect.intersection(parent))
    }
    return chain.reversed()
  }
}

/// Optional, read-only hit testing. Target the application under the overlay,
/// never the system-wide element (which would hit our own panel).
enum ElementFrames {
  static func at(_ point: CGPoint, window: SnapWindow, screen: CGRect, desktopTop: CGFloat)
    -> [CGRect]
  {
    guard window.pid != getpid() else { return [] }
    let app = AXUIElementCreateApplication(window.pid)
    AXUIElementSetMessagingTimeout(app, 0.08)
    var hit: AXUIElement?
    guard
      AXUIElementCopyElementAtPosition(
        app, Float(screen.minX + point.x), Float(desktopTop - screen.minY - point.y), &hit
      ) == .success
    else { return [] }

    var result: [CGRect] = []
    let keys =
      [kAXPositionAttribute, kAXSizeAttribute, kAXParentAttribute, kAXRoleAttribute] as CFArray
    for _ in 0..<12 {
      guard let element = hit, !Task.isCancelled else { break }
      AXUIElementSetMessagingTimeout(element, 0.06)
      var values: CFArray?
      guard AXUIElementCopyMultipleAttributeValues(element, keys, [], &values) == .success,
        let items = values as? [AnyObject], items.count == 4
      else { break }
      let role = items[3] as? String
      if role == kAXWindowRole || role == kAXApplicationRole { break }
      var origin = CGPoint.zero
      var size = CGSize.zero
      if CFGetTypeID(items[0]) == AXValueGetTypeID(), CFGetTypeID(items[1]) == AXValueGetTypeID(),
        AXValueGetValue(items[0] as! AXValue, .cgPoint, &origin),
        AXValueGetValue(items[1] as! AXValue, .cgSize, &size)
      {
        let rect = SnapWindow.local(
          CGRect(origin: origin, size: size), screen: screen, desktopTop: desktopTop)
        if role == kAXScrollAreaRole {
          result = result.map { $0.intersection(rect) }
        }
        if role != kAXStaticTextRole || (rect.width >= 48 && rect.height >= 14) {
          result.append(rect)
        }
      }
      guard CFGetTypeID(items[2]) == AXUIElementGetTypeID() else { break }
      hit = (items[2] as! AXUIElement)
    }
    return result
  }
}
