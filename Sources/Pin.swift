import AppKit

extension Snip {
  static func fromClipboard(_ board: NSPasteboard = .general, within frame: CGRect) -> Snip? {
    guard let image = NSImage(pasteboard: board), image.size.width > 0, image.size.height > 0,
      let pixels = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else { return nil }
    let scale = min(1, frame.width * 0.8 / image.size.width, frame.height * 0.8 / image.size.height)
    let width = max(1, (image.size.width * scale).rounded())
    let height = max(1, (image.size.height * scale).rounded())
    return Snip(
      image: pixels,
      frame: CGRect(
        x: (frame.midX - width / 2).rounded(), y: (frame.midY - height / 2).rounded(),
        width: width, height: height))
  }
}

final class PinPanel: NSPanel {
  private let snip: Snip
  private let dismiss: (PinPanel) -> Void
  private let report: (String) -> Void

  init(snip: Snip, dismiss: @escaping (PinPanel) -> Void, report: @escaping (String) -> Void) {
    self.snip = snip
    self.dismiss = dismiss
    self.report = report
    super.init(
      contentRect: snip.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    isReleasedWhenClosed = false
    level = .floating
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    hidesOnDeactivate = false
    hasShadow = true
    title = "Pin"
    let view = PinnedImage(frame: CGRect(origin: .zero, size: snip.frame.size))
    view.image = NSImage(cgImage: snip.image, size: snip.frame.size)
    view.imageScaling = .scaleAxesIndependently
    view.toolTip = "Drag to move, double-click to close, or right-click for options."
    view.setAccessibilityLabel("Pinned Image")
    let menu = NSMenu()
    for (name, action) in [
      ("Copy Image", #selector(copyImage)), ("Save as PNG…", #selector(saveImage)),
      ("Close Pin", #selector(removePin)),
    ] {
      menu.addItem(withTitle: name, action: action, keyEquivalent: "").target = self
    }
    view.menu = menu
    contentView = view
  }

  @objc private func copyImage() {
    if !snip.copy() { report("Could not copy the image.") }
  }
  @objc private func saveImage() { snip.save(onFailure: report) }
  @objc func removePin() {
    orderOut(nil)
    dismiss(self)
  }
}

private final class PinnedImage: NSImageView {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 {
      (window as? PinPanel)?.removePin()
    } else {
      window?.performDrag(with: event)
    }
  }
}
