import AppKit

let size = CGSize(width: 640, height: 340)
let screen = CGRect(origin: .zero, size: size)
let safe = screen.insetBy(dx: 8, dy: 8)
let bar = CGSize(width: 350, height: 42)

var box = Selection(size: size)
box.begin(CGPoint(x: 460, y: 220))
box.update(CGPoint(x: 180, y: 120))
precondition(box.rect == CGRect(x: 180, y: 120, width: 280, height: 100))
precondition(
  box.crop(pixels: CGSize(width: 1280, height: 680))
    == CGRect(x: 360, y: 240, width: 560, height: 200))
for grip in Selection.Grip.allCases {
  var test = box
  let p = grip.point(in: test.rect)
  test.begin(p)
  test.update(CGPoint(x: p.x + CGFloat(grip.x) * 15, y: p.y + CGFloat(grip.y) * 15))
  precondition(test.rect.width == (grip.x == 0 ? 280 : 295))
  precondition(test.rect.height == (grip.y == 0 ? 100 : 115))
}
box.begin(CGPoint(x: 320, y: 170))
box.update(CGPoint(x: -100, y: -100))
precondition(box.rect.origin == .zero)
precondition(safe.contains(box.toolbar(bar, within: safe)))
precondition(!box.rect.intersects(box.toolbar(bar, within: safe)))
box.update(CGPoint(x: 1000, y: 990))
precondition(box.rect.maxX == size.width && box.rect.maxY == size.height)
precondition(safe.contains(box.toolbar(bar, within: safe)))
box.begin(.zero)
box.update(CGPoint(x: 640, y: 340))
precondition(safe.contains(box.toolbar(bar, within: safe)))

let badgeBounds = CGRect(x: 8, y: 60, width: 624, height: 248)
for rect in [
  screen, CGRect(x: 0, y: 0, width: 42, height: 22),
  CGRect(x: 580, y: 22, width: 60, height: 70), CGRect(x: 606, y: 320, width: 30, height: 20),
  CGRect(x: 0, y: 318, width: 35, height: 18), CGRect(x: 88, y: 76, width: 185, height: 152),
] {
  var area = Selection(size: size)
  area.set(rect)
  let toolbar = area.toolbar(bar, within: badgeBounds)
  let badge = CaptureBadge(region: rect, pixels: rect.size, safe: badgeBounds, toolbar: toolbar)
  precondition(badgeBounds.contains(toolbar))
  precondition(badgeBounds.contains(badge.frame) && !badge.frame.intersects(toolbar))
  if rect != screen { precondition(!badge.frame.intersects(rect)) }
}

precondition(Output.raw.format("x") == "x")
precondition(Output.inline.format("a\nb") == "$a b$")
precondition(Output.display.format("x") == "$$\nx\n$$")
print("PASS  selection, Retina crop, handles, bounds, toolbar, output formats")

// Use a private pasteboard so the user's clipboard stays untouched.
let board = NSPasteboard.withUniqueName()
for output in Output.allCases {
  let latex = #"x=\frac{a}{b}"#
  precondition(output.copy(latex, to: board))
  let version = board.changeCount
  for _ in 0..<2 {
    precondition(board.string(forType: .string) == output.format(latex))
    precondition(board.changeCount == version)
  }
}
board.releaseGlobally()
print("PASS  repeated pasteboard reads in all three formats")

// Exercise the same overlay and OCR with a synthetic page.
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let page = NSImage(size: size)
page.lockFocus()
NSColor.white.setFill()
screen.fill()
let equation = NSImage(contentsOfFile: "Tests/equation.png")!
equation.draw(in: CGRect(x: 215, y: 169, width: 210, height: 60))
page.unlockFocus()
let snapshot = page.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let window = NSWindow(contentRect: screen, styleMask: .borderless, backing: .buffered, defer: false)
let model = URL(fileURLWithPath: ".build/FormulaSnip.app/Contents/Resources/model")
func event(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) -> NSEvent {
  NSEvent.mouseEvent(
    with: type, location: NSPoint(x: x, y: y), modifierFlags: [],
    timestamp: 0, windowNumber: window.windowNumber, context: nil,
    eventNumber: 0, clickCount: 1, pressure: 1)!
}
func preview(_ view: CaptureView, _ file: String) throws {
  view.layoutSubtreeIfNeeded()
  let bitmap = view.bitmapImageRepForCachingDisplay(in: screen)!
  view.cacheDisplay(in: screen, to: bitmap)
  try bitmap.representation(using: .png, properties: [:])!.write(
    to: URL(fileURLWithPath: ".build/\(file).png"))
}

// The very first draw precedes ScreenCaptureKit, even on an empty desktop.
let live = CaptureView(
  frame: screen, safe: safe, scale: 2, format: .raw,
  windows: [SnapWindow(frame: CGRect(x: 100, y: 70, width: 440, height: 190), pid: 11)]
) { _, _ in }
window.contentView = live
live.hover(at: .zero)
precondition(live.badge.text == "Drag to select" && safe.contains(live.badge.frame))
live.hover(at: CGPoint(x: 200, y: 120))
precondition(live.badge.text == "880 × 380 px" && live.badge.frame.minX == 100)
precondition(live.badge.frame.minY > live.previewRect!.maxY)
live.mouseDown(with: event(.leftMouseDown, 144, 150))
live.mouseDragged(with: event(.leftMouseDragged, 180, 190))
precondition(live.badge.text == "72 × 80 px")
live.mouseUp(with: event(.leftMouseUp, 180, 190))
live.mouseDown(with: event(.leftMouseDown, 180, 190))
live.mouseDragged(with: event(.leftMouseDragged, 207, 210))
precondition(live.badge.text == "126 × 120 px")
live.mouseUp(with: event(.leftMouseUp, 207, 210))
live.rightMouseDown(with: event(.rightMouseDown, 10, 5))
precondition(live.badge.text == "Drag to select")
print("PASS  immediate capture feedback, Retina dimensions, dragging, resizing, edge placement")

// Construct a split view with a nested card. The layout is asymmetric so a
// top-left / bottom-left mixup or a Retina scale error cannot pass unnoticed.
let front = SnapWindow(frame: CGRect(x: 40, y: 20, width: 560, height: 300), pid: 11)
let back = SnapWindow(frame: screen, pid: 22)
let sidebar = CGRect(x: 40, y: 20, width: 120, height: 300)
let content = CGRect(x: 160, y: 20, width: 440, height: 300)
let card = CGRect(x: 212, y: 62, width: 228, height: 112)
let paneImage = NSImage(size: size)
paneImage.lockFocus()
NSColor.gray.setFill()
screen.fill()
NSColor.white.setFill()
content.fill()
NSColor.lightGray.setFill()
sidebar.fill()
NSColor.darkGray.setFill()
card.fill()
paneImage.unlockFocus()
let paneSnapshot = paneImage.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let edges = PanelEdges(image: paneSnapshot, size: size)
let targets = SnapTargets(windows: [front, back], edges: edges)
let middle = CGPoint(x: 285, y: 96)
precondition(targets.window(at: middle) == front)
precondition(targets.window(at: CGPoint(x: 15, y: 3)) == back)
precondition(targets.regions(at: middle) == [card, content, front.frame])
precondition(targets.regions(at: CGPoint(x: 72, y: 159)) == [sidebar, front.frame])
let control = CGRect(x: 240, y: 83, width: 64, height: 28)
precondition(
  targets.regions(at: middle, elements: [control]) == [control, card, content, front.frame])
let external = CGRect(x: -1440, y: 120, width: 1440, height: 900)
precondition(
  SnapWindow.local(
    CGRect(x: -1000, y: -40, width: 400, height: 260),
    screen: external, desktopTop: 900) == CGRect(x: 440, y: 560, width: 400, height: 260))
func key(_ code: UInt16) -> NSEvent {
  NSEvent.keyEvent(
    with: .keyDown, location: middle, modifierFlags: [], timestamp: 0,
    windowNumber: window.windowNumber, context: nil, characters: "",
    charactersIgnoringModifiers: "",
    isARepeat: false, keyCode: code)!
}
var clickResult: Snip?
let hover = CaptureView(
  frame: screen, safe: safe, image: paneSnapshot, format: .raw,
  windows: targets.windows
) { _, snip in clickResult = snip }
window.contentView = hover
hover.hover(at: middle)
precondition(hover.previewRect == front.frame)
hover.setEdges(edges)
precondition(hover.previewRect == card)
hover.keyDown(with: key(48))
precondition(hover.previewRect == front.frame)
hover.keyDown(with: key(48))
precondition(hover.previewRect == card)
hover.keyDown(with: key(126))
precondition(hover.previewRect == content)
hover.hover(at: CGPoint(x: 287, y: 94))
precondition(hover.previewRect == content)
hover.keyDown(with: key(125))
precondition(hover.previewRect == card)
hover.mouseDown(with: event(.leftMouseDown, 285, 96))
hover.mouseUp(with: event(.leftMouseUp, 286, 97))
precondition(hover.previewRect == nil)
hover.rightMouseDown(with: event(.rightMouseDown, 90, 108))
precondition(hover.previewRect == sidebar)
hover.mouseDown(with: event(.leftMouseDown, 90, 108))
hover.mouseUp(with: event(.leftMouseUp, 90, 108))
hover.finish(.copy)
precondition(clickResult?.frame == sidebar)

// A quick keyboard command waits for a clean frame, but Esc still cancels it.
for cancel in [false, true] {
  var completions: [CaptureAction] = []
  var requested = false
  let fast = CaptureView(frame: screen, safe: safe, format: .raw, windows: [front]) { action, _ in
    completions.append(action)
  }
  window.contentView = fast
  fast.requestFrame = { preview in requested = !preview }
  fast.hover(at: middle)
  fast.keyDown(with: key(37))
  precondition(requested && completions.isEmpty)
  if cancel { fast.finish(.cancel) }
  fast.freeze(paneSnapshot)
  precondition(completions == [cancel ? .cancel : .latex])
}
print(
  "PASS  stacking, display origins, pane and card detection, Tab, nesting, click, retry, pending capture"
)

for action in [CaptureAction.cancel, .copy, .pin, .save, .latex] {
  var completed = 0
  var result: Snip?
  let view = CaptureView(frame: screen, safe: safe, image: snapshot, format: .raw, windows: [front])
  { choice, snip in
    precondition(choice == action)
    completed += 1
    result = snip
  }
  window.contentView = view
  view.hover(at: CGPoint(x: 200, y: 248))
  precondition(view.previewRect == front.frame)
  if action == .latex { try preview(view, "hover") }
  view.mouseDown(with: event(.leftMouseDown, 200, 248))
  view.mouseDragged(with: event(.leftMouseDragged, 440, 150))
  view.mouseUp(with: event(.leftMouseUp, 440, 150))
  view.layoutSubtreeIfNeeded()
  let toolbar = view.subviews.first { $0 is NSVisualEffectView }!
  let stack = toolbar.subviews.compactMap { $0 as? NSStackView }.first!
  let buttons = stack.arrangedSubviews.compactMap { $0 as? NSButton }
  precondition(
    !toolbar.isHidden && safe.contains(toolbar.frame)
      && buttons.count == MarkupTool.allCases.count + 7)
  precondition(
    buttons.allSatisfy {
      $0.title.isEmpty && $0.image != nil && $0.imagePosition == .imageOnly && $0.toolTip == nil
    })
  let dimensions = view.badge.text
  if action == .latex {
    view.appearance = NSAppearance(named: .aqua)
    try preview(view, "preview")
    view.appearance = NSAppearance(named: .darkAqua)
    try preview(view, "preview-dark")
  }
  buttons.first(where: { $0.tag == action.rawValue })!.performClick(nil)
  view.finish(.cancel)
  precondition(completed == 1)
  if action == .cancel {
    precondition(result == nil)
    continue
  }
  let snip = result!
  precondition(dimensions == "\(snip.image.width) × \(snip.image.height) px")
  precondition(snip.frame == CGRect(x: 200, y: 150, width: 240, height: 98))
  precondition(snip.image.width == snapshot.width * 240 / 640)
  precondition(snip.image.height == snapshot.height * 98 / 340)
  if action == .pin {
    var removed = false
    let pin = PinPanel(snip: snip, dismiss: { _ in removed = true }, report: { fatalError($0) })
    precondition(pin.level == .floating)
    pin.removePin()
    precondition(removed)
  }
  if action == .latex {
    let text = try Formula.recognize(snip.png!, model: model)
    print("OCR:", text)
    precondition(text == #"x=\frac{-b\pm\sqrt{b^{2}-4ac}}{2a}"#, "Unexpected OCR output: \(text)")
  }
}
// A text font can trigger a font command or a nonbreaking space. Check the symbols.
let plain = NSImage(size: CGSize(width: 240, height: 98))
plain.lockFocus()
NSColor.white.setFill()
CGRect(origin: .zero, size: plain.size).fill()
let expression = NSAttributedString(
  string: "x+y=z",
  attributes: [
    .font: NSFont(name: "TimesNewRomanPSMT", size: 44)!, .foregroundColor: NSColor.black,
  ])
expression.draw(at: CGPoint(x: 120 - expression.size().width / 2, y: 24))
plain.unlockFocus()
let simple = try Formula.recognize(plain.tiffRepresentation!, model: model)
print("Text font OCR:", simple)
let symbols = simple.replacingOccurrences(of: #"\mathbf{"#, with: "").filter {
  $0 != "}" && $0 != "~"
}
precondition(symbols == "x+y=z")
do {
  _ = try Formula.recognize(Data(), model: model)
  fatalError("Empty data should be rejected")
} catch is Problem {}
print("PASS  toolbar buttons, cancellation, pin dismissal, PNG, offline OCR, invalid image")

// White space separates a display equation from its containing window.
let formulaTargets = SnapTargets(windows: [back], edges: PanelEdges(image: snapshot, size: size))
let formulaRegions = formulaTargets.regions(at: CGPoint(x: 315, y: 205))
precondition(
  formulaRegions.count == 2 && formulaRegions[0].width >= 190 && formulaRegions[0].width < 260)
precondition(formulaTargets.regions(at: CGPoint(x: 70, y: 210)) == [screen])

let cards = NSImage(size: size)
cards.lockFocus()
NSColor.white.setFill()
screen.fill()
let outer = CGRect(x: 100, y: 60, width: 420, height: 210)
let inner = CGRect(x: 140, y: 100, width: 220, height: 115)
NSColor(white: 0.95, alpha: 1).setFill()
NSBezierPath(roundedRect: outer, xRadius: 8, yRadius: 8).fill()
NSColor(white: 0.90, alpha: 1).setFill()
NSBezierPath(roundedRect: inner, xRadius: 7, yRadius: 7).fill()
NSColor(white: 0.80, alpha: 1).setFill()
CGRect(x: 140, y: 175, width: 220, height: 1).fill()
cards.unlockFocus()
let cardImage = cards.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let layered = SnapTargets(windows: [back], edges: PanelEdges(image: cardImage, size: size))
let stack = layered.regions(at: CGPoint(x: 220, y: 160))
precondition(stack == [inner, outer, screen])
print("PASS  isolated equations, low-contrast nested cards, interior dividers")

func click(_ view: CaptureView, _ id: Int) {
  let bars = view.subviews.compactMap { $0 as? ControlStrip }.filter { !$0.isHidden }
  let controls = bars.flatMap { $0.subviews.compactMap { $0 as? NSStackView } }
    .flatMap { $0.arrangedSubviews.compactMap { $0 as? NSButton } }
  guard let button = controls.first(where: { $0.tag == id && $0.isEnabled }) else {
    fatalError("No enabled button for \(id)")
  }
  button.performClick(nil)
}

func stroke(_ view: CaptureView, _ from: CGPoint, _ to: CGPoint) {
  view.mouseDown(with: event(.leftMouseDown, from.x, from.y))
  view.mouseDragged(with: event(.leftMouseDragged, to.x, to.y))
  view.mouseUp(with: event(.leftMouseUp, to.x, to.y))
}

func outputImage(_ image: CGImage, file: String) throws {
  try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(
    to: URL(fileURLWithPath: ".build/\(file).png"))
}
func ink(_ snip: Snip, at point: CGPoint) -> NSColor {
  let rep = NSBitmapImageRep(cgImage: snip.image)
  let x = Int((point.x - snip.frame.minX) * CGFloat(snip.image.width) / snip.frame.width)
  let y = Int((snip.frame.maxY - point.y) * CGFloat(snip.image.height) / snip.frame.height)
  return rep.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
}
let editFrame = CGRect(x: 72, y: 94, width: 496, height: 192)
for action in [CaptureAction.copy, .pin, .save, .latex] {
  var out: Snip?
  let v = CaptureView(frame: screen, safe: safe, image: snapshot, format: .raw) {
    choice, result in
    precondition(choice == action)
    out = result
  }
  window.contentView = v
  stroke(v, editFrame.origin, CGPoint(x: editFrame.maxX, y: editFrame.maxY))
  click(v, MarkupTool.oval.rawValue)
  stroke(v, CGPoint(x: 200, y: 227), CGPoint(x: 260, y: 165))
  click(v, MarkupTool.arrow.rawValue)
  stroke(v, CGPoint(x: 156, y: 142), CGPoint(x: 206, y: 173))
  click(v, MarkupTool.text.rawValue)
  v.mouseDown(with: event(.leftMouseDown, 100, 136))
  let field = v.subviews.compactMap { $0 as? InlineText }.first!
  field.insertText("Solution", replacementRange: NSRange(location: NSNotFound, length: 0))
  field.insertNewline(nil)
  precondition(!v.subviews.contains(field))
  click(v, MarkupTool.pen.rawValue)
  click(v, ControlStrip.colorTag + 3)
  stroke(v, CGPoint(x: 313, y: 158), CGPoint(x: 361, y: 158))
  click(v, MarkupTool.eraser.rawValue)
  stroke(v, CGPoint(x: 354, y: 157), CGPoint(x: 360, y: 157))
  click(v, ControlStrip.undoTag)
  click(v, ControlStrip.redoTag)
  click(v, ControlStrip.undoTag)
  click(v, MarkupTool.crop.rawValue)
  stroke(v, CGPoint(x: 84, y: 104), CGPoint(x: 534, y: 268))
  precondition(v.badge.text == "\(450 * snapshot.width / 640) × \(164 * snapshot.height / 340) px")
  click(v, ControlStrip.undoTag)
  click(v, ControlStrip.redoTag)
  if action == .copy {
    click(v, MarkupTool.pen.rawValue)
    try preview(v, "annotated")
  }
  click(v, action.rawValue)
  let snip = out!
  precondition(snip.frame == CGRect(x: 84, y: 104, width: 450, height: 164))
  let sample = ink(snip, at: CGPoint(x: 355, y: 158))
  if action == .latex {
    precondition(sample.redComponent > 0.9)
    let latex = try Formula.recognize(snip.png!, model: model)
    precondition(latex == #"x=\frac{-b\pm\sqrt{b^{2}-4ac}}{2a}"#)
  } else {
    precondition(sample.blueComponent > 0.8 && sample.redComponent < 0.2)
    if action == .copy { try outputImage(snip.image, file: "markup-export") }
  }
}
print("PASS  crop, text input, pen, arrow, ellipse, erase, undo, redo, copy, save, pin, clean OCR")

for solid in [false, true] {
  var result: Snip?
  let v = CaptureView(frame: screen, safe: safe, image: snapshot, format: .raw) { _, snip in
    result = snip
  }
  window.contentView = v
  stroke(v, editFrame.origin, CGPoint(x: editFrame.maxX, y: editFrame.maxY))
  click(v, MarkupTool.box.rawValue)
  stroke(v, CGPoint(x: 200, y: 244), CGPoint(x: 439, y: 149))
  click(v, MarkupTool.highlight.rawValue)
  stroke(v, CGPoint(x: 222, y: 191), CGPoint(x: 249, y: 191))
  click(v, MarkupTool.mosaic.rawValue)
  if solid { click(v, ControlStrip.coverTag) }
  stroke(v, CGPoint(x: 282, y: 232), CGPoint(x: 425, y: 164))
  if !solid { try preview(v, "mosaic") }
  v.finish(solid ? .latex : .copy)
  let snip = result!
  let values = (283..<424).map { ink(snip, at: CGPoint(x: $0, y: 209)).redComponent }
  if solid {
    precondition(values.allSatisfy { $0 < 0.01 })
  } else {
    precondition(Set(values).count <= 14 && Set(values).count > 1)
    try outputImage(snip.image, file: "mosaic-export")
  }
}
print("PASS  rectangle, highlighter, mosaic blocks, solid cover retained in OCR input")

let clipboard = NSPasteboard.withUniqueName()
precondition(Snip.fromClipboard(clipboard, within: safe) == nil)
let payload = try Data(contentsOf: URL(fileURLWithPath: "Tests/equation.png"))
precondition(clipboard.setData(payload, forType: .png))
let beforePin = clipboard.changeCount
let pinned = Snip.fromClipboard(clipboard, within: safe)!
precondition(safe.contains(pinned.frame) && pinned.frame.width <= safe.width * 0.8 + 1)
precondition(clipboard.changeCount == beforePin)
clipboard.releaseGlobally()
print("PASS  pin an existing clipboard image without replacing it")

for dark in [false, true] {
  let framed = NSImage(size: size)
  framed.lockFocus()
  NSColor.white.setFill()
  screen.fill()
  equation.draw(in: CGRect(x: 215, y: 169, width: 210, height: 60))
  NSColor.black.setStroke()
  let edge = NSBezierPath(rect: CGRect(x: 94, y: 90, width: 448, height: 204))
  edge.lineWidth = 2
  edge.stroke()
  if dark {
    NSColor.white.setFill()
    screen.fill(using: .difference)
  }
  framed.unlockFocus()
  let tex = try Formula.recognize(framed.tiffRepresentation!, model: model)
  precondition(tex == #"x=\frac{-b\pm\sqrt{b^{2}-4ac}}{2a}"#)
}
print("PASS  OCR inside light and dark bordered cards")
