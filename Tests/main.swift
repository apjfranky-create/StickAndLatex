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

for action in [CaptureAction.cancel, .copy, .pin, .save, .latex] {
  var completed = 0
  var result: Snip?
  let view = CaptureView(frame: screen, safe: safe, image: snapshot, format: .raw) { choice, snip in
    precondition(choice == action)
    completed += 1
    result = snip
  }
  window.contentView = view
  view.mouseDown(with: event(.leftMouseDown, 200, 248))
  view.mouseDragged(with: event(.leftMouseDragged, 440, 150))
  view.mouseUp(with: event(.leftMouseUp, 440, 150))
  view.layoutSubtreeIfNeeded()
  let toolbar = view.subviews.first { $0 is NSVisualEffectView }!
  let stack = toolbar.subviews.compactMap { $0 as? NSStackView }.first!
  let buttons = stack.arrangedSubviews.compactMap { $0 as? NSButton }
  precondition(!toolbar.isHidden && safe.contains(toolbar.frame) && buttons.count == 5)
  if action == .latex {
    let preview = view.bitmapImageRepForCachingDisplay(in: screen)!
    view.cacheDisplay(in: screen, to: preview)
    try preview.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: ".build/preview.png"))
  }
  buttons.first(where: { $0.tag == action.rawValue })!.performClick(nil)
  view.finish(.cancel)
  precondition(completed == 1)
  if action == .cancel {
    precondition(result == nil)
    continue
  }
  let snip = result!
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
