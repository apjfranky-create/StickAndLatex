import AppKit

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
    title = "贴图"
    let view = PinnedImage(frame: CGRect(origin: .zero, size: snip.frame.size))
    view.image = NSImage(cgImage: snip.image, size: snip.frame.size)
    view.imageScaling = .scaleAxesIndependently
    view.toolTip = "拖动移动，双击关闭，右键查看更多操作"
    view.setAccessibilityLabel("屏幕贴图")
    let menu = NSMenu()
    for (name, action) in [
      ("复制图片", #selector(copyImage)), ("保存为 PNG…", #selector(saveImage)),
      ("关闭贴图", #selector(removePin)),
    ] {
      menu.addItem(withTitle: name, action: action, keyEquivalent: "").target = self
    }
    view.menu = menu
    contentView = view
  }

  @objc private func copyImage() {
    if !snip.copy() { report("无法复制图片") }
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
