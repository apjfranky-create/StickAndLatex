import AppKit

/// A small, nonactivating button strip. The second strip only appears while drawing.
final class ControlStrip: NSVisualEffectView {
  private let stack = NSStackView()
  private var buttons = [Int: CaptureButton]()
  var invoke: ((Int) -> Void)?

  init() {
    super.init(frame: .zero)
    material = .popover
    blendingMode = .withinWindow
    state = .active
    wantsLayer = true
    layer?.cornerRadius = 9
    layer?.masksToBounds = true
    layer?.borderWidth = 0.5
    layer?.borderColor = NSColor.separatorColor.cgColor
    stack.orientation = .horizontal
    stack.spacing = 1
    stack.alignment = .centerY
    addSubview(stack)
    isHidden = true
  }

  required init?(coder: NSCoder) { fatalError() }

  func add(_ id: Int, _ icon: String, _ label: String, _ key: String = "", tint: NSColor? = nil) {
    let b = CaptureButton(tag: id, symbol: icon, label: label, shortcut: key)
    b.swatch = tint
    b.target = self
    b.action = #selector(choose)
    buttons[id] = b
    stack.addArrangedSubview(b)
  }

  @objc private func choose(_ sender: NSButton) { invoke?(sender.tag) }

  private func divider() {
    let line = NSBox()
    line.boxType = .separator
    line.widthAnchor.constraint(equalToConstant: 1).isActive = true
    line.heightAnchor.constraint(equalToConstant: 16).isActive = true
    stack.addArrangedSubview(line)
    stack.setCustomSpacing(4, after: line)
  }

  private func fit() {
    let size = stack.fittingSize
    stack.frame = CGRect(x: 4, y: 4, width: ceil(size.width), height: ceil(size.height))
    frame.size = CGSize(width: stack.frame.width + 8, height: stack.frame.height + 8)
  }

  static let undoTag = 200, redoTag = 201, colorTag = 300, sizeTag = 400, coverTag = 500

  func build(_ format: Output) {
    for tool in MarkupTool.allCases {
      let item = tool.info
      add(tool.rawValue, item.symbol, item.label, item.key)
    }
    divider()
    add(Self.undoTag, "arrow.uturn.backward", "Undo", "⌘Z")
    add(Self.redoTag, "arrow.uturn.forward", "Redo", "⇧⌘Z")
    divider()
    add(CaptureAction.latex.rawValue, "sparkle.magnifyingglass", "Copy " + format.name, "L")
    divider()
    add(CaptureAction.cancel.rawValue, "xmark", "Cancel", "Esc")
    add(CaptureAction.pin.rawValue, "pin.fill", "Pin to Screen", "P")
    add(CaptureAction.save.rawValue, "square.and.arrow.down", "Save as PNG", "⌘S")
    add(CaptureAction.copy.rawValue, "doc.on.doc", "Copy Image", "⌘C")
    fit()
  }

  func update(_ tool: MarkupTool?, history: EditHistory) {
    for item in MarkupTool.allCases { buttons[item.rawValue]?.chosen = item == tool }
    buttons[Self.undoTag]?.isEnabled = history.canUndo
    buttons[Self.redoTag]?.isEnabled = history.canRedo
  }

  func configurePalette(_ tool: MarkupTool, style: MarkupStyle) {
    for view in stack.arrangedSubviews { view.removeFromSuperview() }
    buttons.removeAll()
    if tool != .mosaic {
      let names = ["Red", "Yellow", "Green", "Blue", "Black", "White"]
      for (i, color) in MarkupStyle.colors.enumerated() {
        add(Self.colorTag + i, "circle.fill", names[i], tint: color)
        buttons[Self.colorTag + i]?.chosen = style.colorIndex == i
      }
      divider()
    }
    for (i, label) in ["Small", "Medium", "Large"].enumerated() {
      add(Self.sizeTag + i, "circle.fill", label)
      buttons[Self.sizeTag + i]?.chosen = i == style.sizeIndex && !style.solid
    }
    if tool == .mosaic {
      divider()
      add(Self.coverTag, "rectangle.fill", "Solid Black Cover")
      buttons[Self.coverTag]?.chosen = style.solid
    }
    fit()
  }
}

final class InlineText: NSTextView {
  var complete: ((Bool) -> Void)?

  override func hitTest(_ point: NSPoint) -> NSView? {
    if let container = textContainer, let layout = layoutManager, let font {
      let height = max(layout.usedRect(for: container).height, layout.defaultLineHeight(for: font))
      if convert(point, from: superview).y > height + 4 { return nil }
    }
    return super.hitTest(point)
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.contains(.command) {
      switch event.keyCode {
      case 0: selectAll(nil)
      case 6: event.modifierFlags.contains(.shift) ? undoManager?.redo() : undoManager?.undo()
      case 7: cut(nil)
      case 8: copy(nil)
      case 9: pasteAsPlainText(nil)
      default: return super.performKeyEquivalent(with: event)
      }
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  override func insertNewline(_ sender: Any?) {
    if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
      super.insertNewline(sender)
    } else {
      complete?(true)
    }
  }
  override func cancelOperation(_ sender: Any?) { complete?(false) }
}
