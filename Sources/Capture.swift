import AppKit
import ScreenCaptureKit

enum CaptureAction: Int {
  case cancel, pin, save, copy, latex
}

struct Snip {
  let image: CGImage
  let frame: CGRect

  var png: Data? {
    NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
  }

  func copy() -> Bool {
    guard let png else { return false }
    let board = NSPasteboard.general
    board.clearContents()
    return board.setData(png, forType: .png)
  }

  @MainActor
  func save(onFailure: @escaping (String) -> Void) {
    let dialog = NSSavePanel()
    dialog.allowedContentTypes = [.png]
    dialog.canCreateDirectories = true
    let date = DateFormatter()
    date.dateFormat = "yyyy-MM-dd HH.mm.ss"
    dialog.nameFieldStringValue = "截图 \(date.string(from: Date())).png"
    NSApp.activate()
    dialog.begin { reply in
      guard reply == .OK, let url = dialog.url else { return }
      do {
        guard let png else { throw Problem("无法生成 PNG") }
        try png.write(to: url, options: .atomic)
      } catch { onFailure(error.localizedDescription) }
    }
  }
}

final class CapturePanel: NSPanel {
  override var canBecomeKey: Bool { true }

  @MainActor
  static func snapshot(_ screen: NSScreen) async throws -> CGImage {
    guard
      let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    else {
      throw Problem("无法定位显示器")
    }
    let content = try await SCShareableContent.excludingDesktopWindows(
      false, onScreenWindowsOnly: true)
    guard let display = content.displays.first(where: { $0.displayID == number.uint32Value }) else {
      throw Problem("显示器已更改，请重新截图")
    }
    let filter = SCContentFilter(display: display, excludingWindows: [])
    if #available(macOS 14.2, *) { filter.includeMenuBar = true }
    let config = SCStreamConfiguration()
    config.width = Int(screen.frame.width * screen.backingScaleFactor)
    config.height = Int(screen.frame.height * screen.backingScaleFactor)
    config.showsCursor = false
    return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
  }

  init(
    screen: NSScreen, image: CGImage, format: Output, done: @escaping (CaptureAction, Snip?) -> Void
  ) {
    let frame = screen.frame
    super.init(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    level = .screenSaver
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    hasShadow = false
    acceptsMouseMovedEvents = true
    setFrame(frame, display: false)
    let safe = screen.visibleFrame.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 8, dy: 8)
    let overlay = CaptureView(frame: frame, safe: safe, image: image, format: format, done: done)
    contentView = overlay
    makeFirstResponder(overlay)
  }

  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }

  override func resignKey() {
    super.resignKey()
    if isVisible { (contentView as? CaptureView)?.finish(.cancel) }
  }
}

final class CaptureView: NSView {
  private let screenFrame: CGRect
  private let safe: CGRect
  private let image: CGImage
  private let background: NSImage
  private let toolbar = NSVisualEffectView()
  private var selection: Selection
  private var dragging = false
  private var done: ((CaptureAction, Snip?) -> Void)?
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  init(
    frame: CGRect, safe: CGRect, image: CGImage, format: Output,
    done: @escaping (CaptureAction, Snip?) -> Void
  ) {
    self.screenFrame = frame
    self.safe = safe
    self.image = image
    self.background = NSImage(cgImage: image, size: frame.size)
    self.selection = Selection(size: frame.size)
    self.done = done
    super.init(frame: CGRect(origin: .zero, size: frame.size))
    buildToolbar(format)
    setAccessibilityLabel("拖动框选截图，按 Esc 取消")
  }

  required init?(coder: NSCoder) { fatalError() }

  private func buildToolbar(_ format: Output) {
    toolbar.material = .popover
    toolbar.blendingMode = .withinWindow
    toolbar.state = .active
    toolbar.wantsLayer = true
    toolbar.layer?.cornerRadius = 14
    toolbar.layer?.masksToBounds = true
    toolbar.layer?.borderWidth = 0.5
    toolbar.layer?.borderColor = NSColor.separatorColor.cgColor
    let stack = NSStackView()
    stack.orientation = .horizontal
    stack.spacing = 4
    stack.alignment = .centerY
    func button(_ action: CaptureAction, _ name: String, _ icon: String, _ hint: String) {
      let b = NSButton(title: name, target: self, action: #selector(choose))
      b.tag = action.rawValue
      b.bezelStyle = .rounded
      b.controlSize = .regular
      b.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
      b.imagePosition = name.isEmpty ? .imageOnly : .imageLeading
      b.imageHugsTitle = true
      b.toolTip = hint
      b.setAccessibilityLabel(name.isEmpty ? "取消截图" : name)
      if action == .latex {
        b.bezelColor = .controlAccentColor
        b.font = .systemFont(ofSize: 13, weight: .semibold)
      } else {
        b.bezelStyle = .accessoryBarAction
      }
      b.heightAnchor.constraint(greaterThanOrEqualToConstant: 28).isActive = true
      b.widthAnchor.constraint(greaterThanOrEqualToConstant: name.isEmpty ? 30 : 62).isActive = true
      stack.addArrangedSubview(b)
    }
    button(.cancel, "", "xmark", "取消 (Esc)")
    let line = NSBox()
    line.boxType = .separator
    line.widthAnchor.constraint(equalToConstant: 1).isActive = true
    line.heightAnchor.constraint(equalToConstant: 18).isActive = true
    stack.addArrangedSubview(line)
    button(.copy, "复制", "doc.on.doc", "复制图片 (↩ / ⌘C)")
    button(.pin, "贴图", "pin", "贴在屏幕上 (P)")
    button(.save, "保存", "square.and.arrow.down", "保存 PNG (⌘S)")
    button(.latex, "LaTeX", "sum", "识别并复制\(format.name) (L)")
    toolbar.addSubview(stack)
    let size = stack.fittingSize
    stack.frame = CGRect(x: 8, y: 6, width: ceil(size.width), height: ceil(size.height))
    toolbar.frame.size = CGSize(width: stack.frame.width + 16, height: stack.frame.height + 12)
    toolbar.isHidden = true
    addSubview(toolbar)
  }

  @objc private func choose(_ sender: NSButton) {
    if let action = CaptureAction(rawValue: sender.tag) { finish(action) }
  }

  func finish(_ action: CaptureAction) {
    guard let callback = done, action == .cancel || selection.valid else { return }
    done = nil
    guard action != .cancel else {
      callback(.cancel, nil)
      return
    }
    let crop = selection.crop(pixels: CGSize(width: image.width, height: image.height))
    let frame = selection.rect.offsetBy(dx: screenFrame.minX, dy: screenFrame.minY)
    callback(action, image.cropping(to: crop).map { Snip(image: $0, frame: frame) })
  }

  override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 53: finish(.cancel)
    case 36, 76, 8: finish(.copy)
    case 35: finish(.pin)
    case 1: finish(.save)
    case 37: finish(.latex)
    default: super.keyDown(with: event)
    }
  }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.contains(.command), [8, 1].contains(event.keyCode) {
      keyDown(with: event)
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
  override func cancelOperation(_ sender: Any?) { finish(.cancel) }
  override func rightMouseDown(with event: NSEvent) { finish(.cancel) }

  private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2, selection.rect.contains(point(event)) {
      finish(.copy)
      return
    }
    dragging = true
    toolbar.isHidden = true
    selection.begin(point(event))
    needsDisplay = true
  }

  override func mouseDragged(with event: NSEvent) {
    guard dragging else { return }
    selection.update(point(event))
    needsDisplay = true
  }

  override func mouseUp(with event: NSEvent) {
    guard dragging else { return }
    mouseDragged(with: event)
    dragging = false
    if selection.valid {
      toolbar.frame = selection.toolbar(toolbar.frame.size, within: safe)
      toolbar.isHidden = false
    }
    window?.invalidateCursorRects(for: self)
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .crosshair)
    if selection.valid {
      addCursorRect(selection.rect, cursor: .openHand)
      for grip in Selection.Grip.allCases {
        let p = grip.point(in: selection.rect)
        let cursor: NSCursor =
          grip.x == 0 ? .resizeUpDown : grip.y == 0 ? .resizeLeftRight : .crosshair
        addCursorRect(CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14), cursor: cursor)
      }
      if !toolbar.isHidden { addCursorRect(toolbar.frame, cursor: .arrow) }
    }
  }

  override func draw(_ dirtyRect: NSRect) {
    background.draw(in: bounds)
    let shade = NSBezierPath(rect: bounds)
    let rect = selection.rect
    shade.windingRule = .evenOdd
    if selection.valid { shade.appendRect(rect) }
    NSColor.black.withAlphaComponent(0.36).setFill()
    shade.fill()
    guard selection.valid else {
      badge("拖动框选   ·   Esc 取消", x: bounds.midX - 70, y: safe.maxY - 48)
      return
    }
    let outline = NSBezierPath(rect: rect)
    NSColor.systemBlue.setStroke()
    outline.lineWidth = 1.5
    outline.stroke()
    if !dragging {
      for grip in Selection.Grip.allCases {
        let p = grip.point(in: rect)
        let dot = NSBezierPath(ovalIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
        NSColor.systemBlue.setFill()
        dot.fill()
        NSColor.white.setStroke()
        dot.lineWidth = 1.3
        dot.stroke()
      }
    }
    let label = "\(Int(rect.width.rounded())) × \(Int(rect.height.rounded())) pt"
    let y = rect.maxY + 9
    let below = rect.minY - 33
    let alongside = !toolbar.isHidden && toolbar.frame.minY > rect.maxY
    if y + 24 <= safe.maxY && !alongside {
      badge(label, x: rect.minX, y: y)
    } else if below >= safe.minY && (toolbar.isHidden || toolbar.frame.minY >= rect.minY) {
      badge(label, x: rect.minX, y: below)
    } else {
      badge(label, x: rect.minX, y: min(rect.maxY, safe.maxY) - 31)
    }
  }

  private func badge(_ label: String, x: CGFloat, y: CGFloat) {
    let text = NSAttributedString(
      string: label,
      attributes: [
        .foregroundColor: NSColor.white,
        .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
      ])
    let size = text.size()
    let left = min(max(safe.minX, x), safe.maxX - size.width - 16)
    let box = CGRect(x: left, y: y, width: ceil(size.width) + 16, height: 24)
    NSColor.black.withAlphaComponent(0.82).setFill()
    NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
    text.draw(at: CGPoint(x: left + 8, y: y + round((24 - size.height) / 2)))
  }
}
