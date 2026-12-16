import AppKit

enum MarkupTool: Int, CaseIterable {
  case crop = 100
  case box, oval, arrow, pen, highlight, mosaic, text, eraser

  var info: (symbol: String, label: String, key: String) {
    switch self {
    case .crop: return ("crop", "Crop", "R")
    case .box: return ("rectangle", "Rectangle", "B")
    case .oval: return ("circle", "Ellipse", "O")
    case .arrow: return ("arrow.up.right", "Arrow", "A")
    case .pen: return ("pencil", "Pen", "D")
    case .highlight: return ("highlighter", "Highlighter", "H")
    case .mosaic: return ("checkerboard.rectangle", "Mosaic", "M")
    case .text: return ("text.bubble", "Text", "T")
    case .eraser: return ("eraser.fill", "Erase Annotation", "E")
    }
  }
  var hasStyle: Bool { self != .crop && self != .eraser }
}

struct MarkupStyle {
  static let colors: [NSColor] = [
    NSColor(srgbRed: 0.96, green: 0.17, blue: 0.21, alpha: 1),
    NSColor(srgbRed: 1, green: 0.76, blue: 0, alpha: 1),
    NSColor(srgbRed: 0, green: 0.67, blue: 0.38, alpha: 1),
    NSColor(srgbRed: 0.02, green: 0.42, blue: 0.98, alpha: 1),
    .black, .white,
  ]
  var colorIndex = 0
  var sizeIndex = 1
  var solid = false
  var color: NSColor { Self.colors[colorIndex] }
  var font: NSFont { .systemFont(ofSize: [14, 19, 27][sizeIndex], weight: .semibold) }
  var width: CGFloat { [1.5, 3, 5][sizeIndex] }
}

/// Document coordinates stay anchored to the frozen screen when the crop changes.
struct Mark {
  let tool: MarkupTool
  let style: MarkupStyle
  let start: CGPoint
  var end: CGPoint
  var path: [CGPoint] = []
  var text = ""
  var tiles: CGImage?

  init(_ tool: MarkupTool, _ style: MarkupStyle, at point: CGPoint) {
    self.tool = tool
    self.style = style
    start = point
    end = point
  }

  var rect: CGRect {
    CGRect(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y).standardized
  }
  var width: CGFloat { tool == .highlight ? [9, 16, 26][style.sizeIndex] : style.width }
  var valid: Bool {
    switch tool {
    case .pen, .highlight: return true
    case .arrow: return hypot(end.x - start.x, end.y - start.y) >= 4
    case .text: return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    default: return rect.width >= 2 && rect.height >= 2
    }
  }

  mutating func extend(to p: CGPoint) {
    if tool == .pen || tool == .highlight {
      guard hypot(p.x - end.x, p.y - end.y) >= 0.5 else { return }
      path.append(p)
    }
    end = p
  }

  // Sample only the target rectangle. Never store the full display per edit.
  mutating func pixelate(_ source: CGImage, selection: Selection) {
    guard tool == .mosaic, !style.solid, valid else { return }
    let crop = selection.crop(rect, pixels: CGSize(width: source.width, height: source.height))
    let block: CGFloat = [6, 11, 19][style.sizeIndex]
    let w = max(1, Int(ceil(rect.width / block)))
    let h = max(1, Int(ceil(rect.height / block)))
    guard let patch = source.cropping(to: crop),
      let context = Self.canvas(width: w, height: h)
    else { return }
    context.interpolationQuality = .high
    context.draw(patch, in: CGRect(x: 0, y: 0, width: w, height: h))
    tiles = context.makeImage()
  }

  static func canvas(width: Int, height: Int) -> CGContext? {
    CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  }

  private var stroke: CGPath {
    if tool == .box { return CGPath(rect: rect, transform: nil) }
    if tool == .oval { return CGPath(ellipseIn: rect, transform: nil) }
    let line = CGMutablePath()
    line.move(to: start)
    if tool == .arrow {
      line.addLine(to: end)
      let angle = atan2(end.y - start.y, end.x - start.x)
      let length = min(hypot(end.x - start.x, end.y - start.y) * 0.48, width * 3 + 6)
      for delta in [-0.52, 0.52] {
        line.move(to: end)
        line.addLine(
          to: CGPoint(
            x: end.x - length * cos(angle + delta), y: end.y - length * sin(angle + delta)))
      }
    } else if path.isEmpty {
      line.addLine(to: CGPoint(x: start.x + 0.01, y: start.y))
    } else {
      for point in path { line.addLine(to: point) }
    }
    return line
  }

  private var label: NSAttributedString {
    NSAttributedString(
      string: text, attributes: [.font: style.font, .foregroundColor: style.color])
  }

  func hits(_ point: CGPoint) -> Bool {
    if tool == .mosaic { return rect.contains(point) }
    if tool == .text {
      let size = label.boundingRect(
        with: rect.size, options: [.usesLineFragmentOrigin, .usesFontLeading]
      ).size
      return CGRect(
        x: rect.minX, y: rect.maxY - size.height, width: size.width, height: size.height
      )
      .insetBy(dx: -3, dy: -3).contains(point)
    }
    return stroke.copy(
      strokingWithWidth: width + 10, lineCap: .round, lineJoin: .round, miterLimit: 1
    )
    .contains(point)
  }

  func draw() {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    context.saveGState()
    defer { context.restoreGState() }
    switch tool {
    case .mosaic:
      context.setShouldAntialias(false)
      context.setFillColor(NSColor.black.cgColor)
      context.fill(rect)
      if let tiles {
        context.interpolationQuality = .none
        context.draw(tiles, in: rect)
      }
    case .text:
      label.draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading])
    default:
      context.setLineWidth(width)
      context.setLineCap(.round)
      context.setLineJoin(.round)
      context.setStrokeColor(style.color.withAlphaComponent(tool == .highlight ? 0.38 : 1).cgColor)
      context.addPath(stroke)
      context.strokePath()
    }
  }
}

struct EditHistory {
  struct State {
    var crop: CGRect
    var marks: [Mark]
  }
  private var past = [State]()
  private var future = [State]()
  private(set) var current = State(crop: .zero, marks: [])
  var canUndo: Bool { !past.isEmpty }
  var canRedo: Bool { !future.isEmpty }

  mutating func commit(_ crop: CGRect, marks: [Mark]) {
    if !current.crop.isEmpty {
      past.append(current)
      if past.count > 100 { past.removeFirst() }
    }
    current = State(crop: crop, marks: marks)
    future.removeAll()
  }

  mutating func step(redo: Bool) {
    if redo {
      guard let next = future.popLast() else { return }
      past.append(current)
      current = next
    } else {
      guard let prior = past.popLast() else { return }
      future.append(current)
      current = prior
    }
  }

  // Render exactly once at native resolution. OCR skips ink, but still respects masks.
  func render(_ source: CGImage, selection: Selection, forFormula: Bool) -> CGImage? {
    let pixels = CGSize(width: source.width, height: source.height)
    let crop = selection.crop(pixels: pixels)
    guard let original = source.cropping(to: crop) else { return nil }
    let marks = current.marks.filter { !forFormula || $0.tool == .mosaic }
    guard !marks.isEmpty else { return original }
    guard let context = Mark.canvas(width: original.width, height: original.height) else {
      return nil
    }
    context.draw(original, in: CGRect(origin: .zero, size: crop.size))
    context.translateBy(x: -crop.minX, y: crop.maxY - pixels.height)
    context.scaleBy(
      x: pixels.width / selection.bounds.width, y: pixels.height / selection.bounds.height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    for mark in marks { mark.draw() }
    NSGraphicsContext.restoreGraphicsState()
    return context.makeImage()
  }
}
