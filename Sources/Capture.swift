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
    dialog.nameFieldStringValue = "Screenshot \(date.string(from: Date())).png"
    NSApp.activate()
    dialog.begin { reply in
      guard reply == .OK, let url = dialog.url else { return }
      do {
        guard let png else { throw Problem("Could not create the PNG.") }
        try png.write(to: url, options: .atomic)
      } catch { onFailure("Could not save the PNG. Choose a different location.") }
    }
  }
}

final class CapturePanel: NSPanel {
  override var canBecomeKey: Bool { true }

  @MainActor
  static func snapshot(_ screen: NSScreen, excluding overlayID: CGWindowID) async throws -> CGImage
  {
    guard
      let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    else {
      throw Problem("Display unavailable.")
    }
    let content = try await SCShareableContent.excludingDesktopWindows(
      false, onScreenWindowsOnly: true)
    guard let display = content.displays.first(where: { $0.displayID == number.uint32Value }) else {
      throw Problem("The display changed. Start a new capture.")
    }
    guard let overlay = content.windows.first(where: { $0.windowID == overlayID }) else {
      throw Problem("Capture overlay unavailable.")
    }
    let filter = SCContentFilter(display: display, excludingWindows: [overlay])
    if #available(macOS 14.2, *) { filter.includeMenuBar = true }
    let config = SCStreamConfiguration()
    config.width = Int(screen.frame.width * screen.backingScaleFactor)
    config.height = Int(screen.frame.height * screen.backingScaleFactor)
    config.showsCursor = false
    return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
  }

  private var request: Task<Void, Never>?
  private let display: NSScreen
  private let failed: () -> Void

  init(
    screen: NSScreen, format: Output, useElements: Bool, failed: @escaping () -> Void,
    done: @escaping (CaptureAction, Snip?) -> Void
  ) {
    self.display = screen
    self.failed = failed
    let frame = screen.frame
    super.init(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    level = .screenSaver
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    hasShadow = false
    isOpaque = false
    backgroundColor = .clear
    animationBehavior = .none
    acceptsMouseMovedEvents = true
    setFrame(frame, display: false)
    let safe = screen.visibleFrame.offsetBy(dx: -frame.minX, dy: -frame.minY).insetBy(dx: 8, dy: 8)
    let desktopTop = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
    let windows = SnapWindow.visible(on: frame, desktopTop: desktopTop)
    let overlay = CaptureView(
      frame: frame, safe: safe, scale: screen.backingScaleFactor, format: format, windows: windows,
      desktopTop: desktopTop, useElements: useElements, done: done)
    overlay.requestFrame = { [weak self] preview in self?.loadFrame(preview: preview) }
    contentView = overlay
    makeFirstResponder(overlay)
  }

  func present() {
    guard let view = contentView as? CaptureView else { return }
    let pointer = NSEvent.mouseLocation
    view.hover(at: CGPoint(x: pointer.x - frame.minX, y: pointer.y - frame.minY))
    makeKeyAndOrderFront(nil)
    loadFrame(preview: true)
  }

  // The first frame only supplies pane boundaries. Keep the desktop visible
  // until mouse-down, then freeze the clean pixels the user actually selected.
  private func loadFrame(preview: Bool) {
    request?.cancel()
    let screen = display
    let id = CGWindowID(windowNumber)
    request = Task { @MainActor [weak self] in
      do {
        let image = try await Self.snapshot(screen, excluding: id)
        guard !Task.isCancelled else { return }
        if preview {
          let size = screen.frame.size
          let edges = await Task.detached(priority: .userInitiated) {
            PanelEdges(image: image, size: size)
          }.value
          guard !Task.isCancelled else { return }
          (self?.contentView as? CaptureView)?.setEdges(edges)
        } else {
          (self?.contentView as? CaptureView)?.freeze(image)
        }
      } catch {
        guard !Task.isCancelled, let self, self.isVisible else { return }
        if preview && CGPreflightScreenCaptureAccess() { return }
        (self.contentView as? CaptureView)?.finish(.cancel)
        self.failed()
      }
    }
  }

  override func orderOut(_ sender: Any?) {
    request?.cancel()
    super.orderOut(sender)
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
  private let scale: CGFloat
  private var image: CGImage?
  private var background: NSImage?
  private var targets: SnapTargets
  private let desktopTop: CGFloat
  private let useElements: Bool
  private var elementTask: Task<Void, Never>?
  private var pointer: CGPoint?
  private var elements = [CGRect]()
  private var candidates = [CGRect]()
  private var level = 0
  private var chosenRegion: CGRect?
  private var windowOnly = false
  private var lastScroll = -1.0
  private var press: CGPoint?
  private var pending: CaptureAction?
  var requestFrame: ((Bool) -> Void)?
  var previewRect: CGRect? {
    guard !dragging, !selection.valid, !candidates.isEmpty else { return nil }
    return windowOnly ? candidates.last : candidates[level]
  }
  var badge: CaptureBadge {
    let region =
      draft?.tool == .crop && draft?.valid == true
      ? draft?.rect : (selection.valid ? selection.rect : previewRect)
    let resolution =
      image.map { CGSize(width: $0.width, height: $0.height) }
      ?? CGSize(width: bounds.width * scale, height: bounds.height * scale)
    return CaptureBadge(
      region: region, pixels: region.map { selection.crop($0, pixels: resolution).size },
      safe: safe, toolbar: controlsFrame)
  }
  private let toolbar = ControlStrip()
  private let palette = ControlStrip()
  private var tool: MarkupTool?
  private var styles: [MarkupTool: MarkupStyle] = [.highlight: MarkupStyle(colorIndex: 1)]
  private var history = EditHistory()
  private var draft: Mark?
  private var remaining: [Mark]?
  private var editor: InlineText?
  private var textFrame: CGRect?
  private var controlsFrame: CGRect? {
    if toolbar.isHidden { return nil }
    return palette.isHidden ? toolbar.frame : toolbar.frame.union(palette.frame)
  }
  private var selection: Selection
  private var dragging = false
  private var done: ((CaptureAction, Snip?) -> Void)?
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  init(
    frame: CGRect, safe: CGRect, scale: CGFloat = 1, image: CGImage? = nil, format: Output,
    windows: [SnapWindow] = [], desktopTop: CGFloat = 0, useElements: Bool = false,
    done: @escaping (CaptureAction, Snip?) -> Void
  ) {
    self.screenFrame = frame
    self.safe = safe
    self.scale = scale
    self.image = image
    self.background = image.map { NSImage(cgImage: $0, size: frame.size) }
    self.targets = SnapTargets(windows: windows)
    self.desktopTop = desktopTop
    self.useElements = useElements
    self.selection = Selection(size: frame.size)
    self.done = done
    super.init(frame: CGRect(origin: .zero, size: frame.size))
    buildToolbar(format)
    setAccessibilityLabel(
      "Click to select, press Tab to switch between window and region, drag to crop, or press Escape to cancel."
    )
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.activeAlways, .mouseMoved, .inVisibleRect],
        owner: self, userInfo: nil))
  }

  required init?(coder: NSCoder) { fatalError() }

  private func buildToolbar(_ format: Output) {
    toolbar.build(format)
    toolbar.invoke = { [weak self] id in self?.choose(id) }
    palette.invoke = { [weak self] id in self?.chooseStyle(id) }
    addSubview(toolbar)
    addSubview(palette)
  }

  func setEdges(_ edges: PanelEdges) {
    targets.edges = edges
    if press == nil && !selection.valid { updateCandidates() }
  }

  func freeze(_ image: CGImage) {
    guard done != nil else { return }
    self.image = image
    background = NSImage(cgImage: image, size: bounds.size)
    needsDisplay = true
    if let pending {
      self.pending = nil
      finish(pending)
    }
  }

  private func updateCandidates() {
    guard let pointer else { return }
    let previous = previewRect
    candidates = targets.regions(at: pointer, elements: elements)
    if let chosenRegion, let index = candidates.firstIndex(of: chosenRegion) {
      level = index
    } else {
      chosenRegion = nil
      level = 0
    }
    if previewRect != previous { needsDisplay = true }
  }

  func hover(at point: CGPoint) {
    guard done != nil, press == nil, !selection.valid, pending == nil else { return }
    if let pointer, hypot(point.x - pointer.x, point.y - pointer.y) < 1 { return }
    let target = targets.window(at: point)
    if let pointer, targets.window(at: pointer) == target {
      elements.removeAll { !$0.contains(point) }
    } else {
      elements = []
      chosenRegion = nil
    }
    pointer = point
    elementTask?.cancel()
    updateCandidates()
    guard useElements, let target else { return }
    let frame = screenFrame
    let top = desktopTop
    elementTask = Task { @MainActor [weak self] in
      try? await Task.sleep(nanoseconds: 70_000_000)
      guard !Task.isCancelled else { return }
      let frames = await Task.detached(priority: .userInitiated) {
        ElementFrames.at(point, window: target, screen: frame, desktopTop: top)
      }.value
      guard !Task.isCancelled, let self, self.press == nil, !self.selection.valid, self.level == 0
      else { return }
      self.elements = frames
      self.updateCandidates()
    }
  }

  private func changeLevel(_ step: Int) {
    guard previewRect != nil, press == nil else { return }
    if windowOnly { level = candidates.count - 1 }
    windowOnly = false
    level = max(0, min(level + step, candidates.count - 1))
    chosenRegion = level == 0 ? nil : candidates[level]
    needsDisplay = true
  }

  override func mouseMoved(with event: NSEvent) { hover(at: point(event)) }
  override func scrollWheel(with event: NSEvent) {
    guard previewRect != nil, event.momentumPhase.isEmpty, event.scrollingDeltaY != 0,
      event.timestamp - lastScroll > 0.14
    else { return }
    lastScroll = event.timestamp
    changeLevel(event.scrollingDeltaY > 0 ? 1 : -1)
  }

  func finish(_ action: CaptureAction) {
    guard let callback = done else { return }
    endText(commit: action != .cancel)
    if action == .cancel {
      elementTask?.cancel()
      done = nil
      callback(.cancel, nil)
      return
    }
    if let previewRect {
      selection.set(previewRect)
      elementTask?.cancel()
      if image == nil { requestFrame?(false) }
    }
    guard selection.valid else { return }
    guard let image else {
      pending = action
      return
    }
    done = nil
    let result = history.render(image, selection: selection, forFormula: action == .latex)
    let frame = selection.rect.offsetBy(dx: screenFrame.minX, dy: screenFrame.minY)
    callback(action, result.map { Snip(image: $0, frame: frame) })
  }

  override func keyDown(with event: NSEvent) {
    if editor != nil { return }
    if event.keyCode == 53 {
      finish(.cancel)
      return
    }
    guard draft == nil, remaining == nil, press == nil else { return }
    if event.modifierFlags.contains(.command) && event.keyCode == 6 {
      step(redo: event.modifierFlags.contains(.shift))
      return
    }
    if selection.valid, !event.modifierFlags.contains(.command),
      let key = event.charactersIgnoringModifiers?.uppercased(), !key.isEmpty,
      let item = MarkupTool.allCases.first(where: { $0.info.key == key })
    {
      choose(item.rawValue)
      return
    }
    switch event.keyCode {
    case 48 where !selection.valid:
      if !event.isARepeat {
        windowOnly.toggle()
        chosenRegion = nil
        level = 0
        needsDisplay = true
      }
    case 123...126 where selection.valid: nudge(event)
    case 126: changeLevel(1)
    case 125: changeLevel(-1)
    case 36, 76, 8: finish(.copy)
    case 35: finish(.pin)
    case 1: finish(.save)
    case 37: finish(.latex)
    default: super.keyDown(with: event)
    }
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if let editor {
      if event.modifierFlags.contains(.command), event.keyCode == 1 {
        finish(.save)
        return true
      }
      return editor.performKeyEquivalent(with: event)
    }
    if event.modifierFlags.contains(.command), [8, 1, 6].contains(event.keyCode) {
      keyDown(with: event)
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
  override func cancelOperation(_ sender: Any?) { finish(.cancel) }
  override func rightMouseDown(with event: NSEvent) {
    guard selection.valid, pending == nil else {
      finish(.cancel)
      return
    }
    if editor != nil {
      endText(commit: false)
      return
    }
    if tool != nil {
      tool = nil
      draft = nil
      remaining = nil
      updateControls()
      return
    }
    selection = Selection(size: bounds.size)
    history = EditHistory()
    toolbar.isHidden = true
    palette.isHidden = true
    press = nil
    dragging = false
    if requestFrame != nil {
      image = nil
      background = nil
      requestFrame?(true)
    }
    pointer = nil
    hover(at: point(event))
    window?.invalidateCursorRects(for: self)
    needsDisplay = true
  }

  private func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

  override func mouseDown(with event: NSEvent) {
    guard pending == nil else { return }
    endText(commit: true)
    let p = point(event)
    if selection.valid, let tool, selection.handle(at: p) == nil {
      if selection.rect.contains(p) {
        beginMark(tool, at: p)
      } else {
        self.tool = nil
        updateControls()
      }
      return
    }
    if event.clickCount == 2, selection.rect.contains(p) {
      finish(.copy)
      return
    }
    if !selection.valid {
      // Commit exactly the displayed candidate, even if a late AX query completes.
      if pointer == nil || !(previewRect?.contains(p) ?? false) { hover(at: p) }
      elementTask?.cancel()
      if image == nil { requestFrame?(false) }
    }
    press = p
  }

  override func mouseDragged(with event: NSEvent) {
    if draft != nil || remaining != nil {
      extendMark(point(event))
      return
    }
    guard let start = press else { return }
    let p = point(event)
    if !dragging {
      guard hypot(p.x - start.x, p.y - start.y) >= 3 else { return }
      // Hover never mutates Selection. A drag inside an outlined window
      // therefore starts a free crop rather than moving the whole window.
      dragging = true
      toolbar.isHidden = true
      palette.isHidden = true
      selection.begin(start)
    }
    selection.update(p)
    needsDisplay = true
  }

  override func mouseUp(with event: NSEvent) {
    if draft != nil || remaining != nil {
      endMark(point(event))
      return
    }
    guard let start = press else { return }
    mouseDragged(with: event)
    if !dragging {
      if let previewRect {
        selection.set(previewRect)
      } else if !selection.rect.contains(start), selection.handle(at: start) == nil {
        selection.set(targets.regions(at: start).first ?? .zero)
      }
    }
    press = nil
    dragging = false
    if !selection.valid && !history.current.crop.isEmpty {
      selection.set(history.current.crop)
    }
    if selection.valid {
      if selection.rect != history.current.crop {
        history.commit(selection.rect, marks: history.current.marks)
      }
      updateControls()
    } else {
      if requestFrame != nil {
        image = nil
        background = nil
        requestFrame?(true)
      }
      pointer = nil
      hover(at: point(event))
    }
    window?.invalidateCursorRects(for: self)
    needsDisplay = true
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .captureCrosshair)
    if selection.valid {
      addCursorRect(
        selection.rect, cursor: tool == nil ? .openHand : tool == .text ? .iBeam : .crosshair)
      for grip in Selection.Grip.allCases {
        let p = grip.point(in: selection.rect)
        let cursor: NSCursor =
          grip.x == 0 ? .resizeUpDown : grip.y == 0 ? .resizeLeftRight : .crosshair
        addCursorRect(CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14), cursor: cursor)
      }
      if !toolbar.isHidden { addCursorRect(toolbar.frame, cursor: .arrow) }
      if !palette.isHidden { addCursorRect(palette.frame, cursor: .arrow) }
    }
  }

  override func draw(_ dirtyRect: NSRect) {
    if let background {
      background.draw(in: bounds)
    } else {
      // Nonzero alpha lets AppKit deliver clicks everywhere on a clear panel.
      NSColor.black.withAlphaComponent(0.005).setFill()
      bounds.fill(using: .copy)
    }
    defer { badge.draw() }
    guard selection.valid else {
      if let previewRect {
        let path = NSBezierPath(rect: previewRect.insetBy(dx: 1, dy: 1))
        NSColor.white.withAlphaComponent(0.9).setStroke()
        path.lineWidth = 4
        path.stroke()
        NSColor.systemBlue.setStroke()
        path.lineWidth = 2
        path.stroke()
        let corners = NSBezierPath.viewfinder(
          previewRect.insetBy(dx: 2, dy: 2),
          arm: min(12, min(previewRect.width, previewRect.height) / 4))
        corners.lineWidth = 4
        corners.stroke()
      }
      return
    }
    let shade = NSBezierPath(rect: bounds)
    let rect = selection.rect
    shade.windingRule = .evenOdd
    shade.appendRect(rect)
    NSColor.black.withAlphaComponent(0.09).setFill()
    shade.fill()
    NSGraphicsContext.saveGraphicsState()
    rect.clip()
    for mark in remaining ?? history.current.marks { mark.draw() }
    if let draft, draft.valid {
      if draft.tool == .crop {
        let mask = NSBezierPath(rect: rect)
        mask.windingRule = .evenOdd
        mask.appendRect(draft.rect)
        NSColor.black.withAlphaComponent(0.22).setFill()
        mask.fill()
        NSColor.systemBlue.setStroke()
        NSBezierPath(rect: draft.rect).stroke()
      } else {
        draft.draw()
      }
    }
    NSGraphicsContext.restoreGraphicsState()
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
  }
}

extension CaptureView {
  private func choose(_ id: Int) {
    if let action = CaptureAction(rawValue: id) {
      finish(action)
      return
    }
    endText(commit: true)
    if let next = MarkupTool(rawValue: id) {
      tool = tool == next ? nil : next
      updateControls()
    } else {
      step(redo: id == ControlStrip.redoTag)
    }
  }

  private func chooseStyle(_ id: Int) {
    guard let tool else { return }
    var style = styles[tool] ?? MarkupStyle()
    if id == ControlStrip.coverTag {
      style.solid = true
    } else if id >= ControlStrip.sizeTag {
      style.sizeIndex = id - ControlStrip.sizeTag
      style.solid = false
    } else {
      style.colorIndex = id - ControlStrip.colorTag
    }
    styles[tool] = style
    if let editor {
      editor.font = style.font
      editor.textColor = style.color
      editor.insertionPointColor = style.color
      window?.makeFirstResponder(editor)
    }
    updateControls()
  }

  private func updateControls() {
    toolbar.isHidden = !selection.valid
    toolbar.update(tool, history: history)
    toolbar.frame = selection.toolbar(toolbar.frame.size, within: safe)
    palette.isHidden = true
    if let tool, tool.hasStyle, selection.valid {
      palette.configurePalette(tool, style: styles[tool] ?? MarkupStyle())
      palette.isHidden = false
      let total = CGSize(
        width: toolbar.frame.width, height: toolbar.frame.height + 4 + palette.frame.height)
      let group = selection.toolbar(total, within: safe)
      let above = group.minY >= selection.rect.maxY
      let barY = above ? group.minY : group.maxY - toolbar.frame.height
      toolbar.setFrameOrigin(CGPoint(x: group.minX, y: barY))
      let offset = CGFloat(tool.rawValue - MarkupTool.crop.rawValue) * 29 + 18
      let x = min(
        group.maxX - palette.frame.width,
        max(group.minX, group.minX + offset - palette.frame.width / 2))
      let y = above ? group.maxY - palette.frame.height : group.minY
      palette.setFrameOrigin(CGPoint(x: x.rounded(), y: y))
    }
    window?.invalidateCursorRects(for: self)
    needsDisplay = true
  }

  private func step(redo: Bool) {
    guard selection.valid else { return }
    history.step(redo: redo)
    selection.set(history.current.crop)
    updateControls()
  }

  private func nudge(_ event: NSEvent) {
    let amount = image.map { bounds.width / CGFloat($0.width) } ?? 1 / scale
    let dx = event.keyCode == 123 ? -amount : event.keyCode == 124 ? amount : 0
    let dy = event.keyCode == 125 ? -amount : event.keyCode == 126 ? amount : 0
    var rect = selection.rect
    if event.modifierFlags.contains(.shift) {
      rect.size.width += dx
      rect.size.height += dy
    } else {
      rect = rect.offsetBy(dx: dx, dy: dy)
    }
    guard bounds.contains(rect), rect.width >= 3, rect.height >= 3 else { return }
    selection.set(rect)
    history.commit(rect, marks: history.current.marks)
    updateControls()
  }

  private func beginMark(_ tool: MarkupTool, at point: CGPoint) {
    let style = styles[tool] ?? MarkupStyle()
    switch tool {
    case .text: beginText(at: point, style: style)
    case .eraser:
      remaining = history.current.marks
      extendMark(point)
    default:
      draft = Mark(tool, style, at: point)
      needsDisplay = true
    }
  }

  private func extendMark(_ p: CGPoint) {
    let rect = selection.rect
    let point = CGPoint(
      x: min(rect.maxX, max(rect.minX, p.x)), y: min(rect.maxY, max(rect.minY, p.y)))
    if let index = remaining?.lastIndex(where: { $0.hits(point) }) {
      remaining?.remove(at: index)
    }
    draft?.extend(to: point)
    if let image, draft?.tool == .mosaic { draft?.pixelate(image, selection: selection) }
    needsDisplay = true
  }

  private func endMark(_ point: CGPoint) {
    if let remaining {
      if remaining.count != history.current.marks.count {
        history.commit(selection.rect, marks: remaining)
      }
      self.remaining = nil
    } else {
      extendMark(point)
      if let draft, draft.valid {
        if draft.tool == .crop {
          if draft.rect.width >= 3 && draft.rect.height >= 3 {
            selection.set(draft.rect)
            history.commit(selection.rect, marks: history.current.marks)
            tool = nil
          }
        } else {
          history.commit(selection.rect, marks: history.current.marks + [draft])
        }
      }
      draft = nil
    }
    updateControls()
  }

  private func beginText(at point: CGPoint, style: MarkupStyle) {
    let crop = selection.rect
    let x = max(crop.minX, min(point.x, crop.maxX - 64))
    let y = min(crop.maxY, max(point.y, crop.minY + style.font.pointSize * 1.4))
    let frame = CGRect(x: x, y: crop.minY, width: crop.maxX - x, height: y - crop.minY)
    textFrame = frame
    let field = InlineText(frame: frame)
    field.textContainerInset = .zero
    field.textContainer?.lineFragmentPadding = 0
    field.isRichText = false
    field.allowsUndo = true
    field.drawsBackground = false
    field.font = style.font
    field.textColor = style.color
    field.insertionPointColor = style.color
    field.isVerticallyResizable = false
    field.isHorizontallyResizable = false
    field.setAccessibilityLabel("Annotation text")
    field.complete = { [weak self] commit in self?.endText(commit: commit) }
    addSubview(field, positioned: .below, relativeTo: toolbar)
    editor = field
    window?.makeFirstResponder(field)
  }

  private func endText(commit: Bool) {
    guard let editor, let frame = textFrame else { return }
    self.editor = nil
    textFrame = nil
    editor.complete = nil
    window?.makeFirstResponder(self)
    editor.removeFromSuperview()
    if commit {
      var mark = Mark(.text, styles[.text] ?? MarkupStyle(), at: frame.origin)
      mark.end = CGPoint(x: frame.maxX, y: frame.maxY)
      mark.text = editor.string
      if mark.valid { history.commit(selection.rect, marks: history.current.marks + [mark]) }
    }
    updateControls()
  }
}
