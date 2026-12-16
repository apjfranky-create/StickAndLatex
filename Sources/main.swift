import Carbon.HIToolbox
import Cocoa
import ServiceManagement

let model = Bundle.main.resourceURL!.appendingPathComponent("model")
let signature: OSType = 0x4653_4E50  // FSNP
let defaults = UserDefaults.standard

// Share one shortcut definition between Carbon registration and the menu.
enum CaptureShortcut: UInt32, CaseIterable {
  case capture = 1
  case inline

  var keyCode: UInt32 { UInt32(self == .capture ? kVK_F1 : kVK_ANSI_M) }
  var modifiers: UInt32 { self == .capture ? 0 : UInt32(controlKey | shiftKey | cmdKey) }
  var menuKey: String {
    self == .capture ? String(Unicode.Scalar(NSEvent.SpecialKey.f1.rawValue)!) : "m"
  }
  var menuModifiers: NSEvent.ModifierFlags {
    self == .capture ? [] : [.control, .shift, .command]
  }
}

func invokeHotKey(
  _ next: EventHandlerCallRef?, _ event: EventRef?, _ data: UnsafeMutableRawPointer?
) -> OSStatus {
  var key = EventHotKeyID(signature: 0, id: 0)
  guard let event = event, let data = data,
    GetEventParameter(
      event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
      MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
    key.signature == signature, let shortcut = CaptureShortcut(rawValue: key.id)
  else { return OSStatus(eventNotHandledErr) }
  let app = Unmanaged<Controller>.fromOpaque(data).takeUnretainedValue()
  app.snip(shortcut == .inline ? .inline : app.preferred)
  return noErr
}

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  let menu = NSMenu()
  var keys: [EventHotKeyRef] = []
  var last: String?
  var panel: NSPanel?
  var hideWork: DispatchWorkItem?
  var working = false
  private var requestedScreenAccess = false
  var capture: CapturePanel?
  var pins = [PinPanel]()
  var preferred: Output { Output(rawValue: defaults.integer(forKey: "format")) ?? .raw }
  var keyErrors = Set<CaptureShortcut>()
  let login = SMAppService.mainApp

  func applicationDidFinishLaunching(_ notification: Notification) {
    if let id = Bundle.main.bundleIdentifier,
      NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1
    {
      NSApp.terminate(nil)
      return
    }
    menu.delegate = self
    menu.autoenablesItems = false
    item.menu = menu
    showIdleIcon()
    item.button?.setAccessibilityLabel("FormulaSnip")
    var spec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    let ok = InstallEventHandler(
      GetApplicationEventTarget(), invokeHotKey, 1, &spec,
      Unmanaged.passUnretained(self).toOpaque(), nil)
    for shortcut in CaptureShortcut.allCases {
      guard ok == noErr else {
        keyErrors.insert(shortcut)
        continue
      }
      var ref: EventHotKeyRef?
      let r = RegisterEventHotKey(
        shortcut.keyCode, shortcut.modifiers,
        EventHotKeyID(signature: signature, id: shortcut.rawValue),
        GetApplicationEventTarget(), 0, &ref)
      if r == noErr, let ref { keys.append(ref) } else { keyErrors.insert(shortcut) }
    }
    if CommandLine.arguments.contains("--enable-login")
      && (login.status == .notRegistered || login.status == .notFound)
    {
      do { try login.register() } catch {
        fputs("Login item registration failed \(error)\n", stderr)
      }
    }
    defaults.set(keys.count, forKey: "registeredShortcutCount")
    defaults.set(login.status.rawValue, forKey: "loginStatus")
    if CommandLine.arguments.contains("--request-screen-recording") {
      _ = checkScreenAccess()
    }
    if !keyErrors.isEmpty {
      toast(
        "A shortcut is in use. Start a capture from the menu bar.",
        symbol: "exclamationmark.triangle",
        seconds: 5)
    }
  }
  func applicationWillTerminate(_ notification: Notification) {
    for key in keys { UnregisterEventHotKey(key) }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !flag { item.button?.performClick(nil) }
    return false
  }

  private func showIdleIcon() {
    let mark = NSImage(size: CGSize(width: 16, height: 16), flipped: false) { _ in
      NSGraphicsContext.current?.cgContext.scaleBy(x: 16.0 / 18, y: 16.0 / 18)
      NSColor.black.setStroke()
      let corners = NSBezierPath.viewfinder(CGRect(x: 1.5, y: 1.5, width: 15, height: 15), arm: 3.5)
      corners.lineWidth = 1.8
      corners.stroke()
      let sigma = NSBezierPath()
      sigma.move(to: CGPoint(x: 12.5, y: 13))
      sigma.line(to: CGPoint(x: 5.5, y: 13))
      sigma.line(to: CGPoint(x: 9.5, y: 9))
      sigma.line(to: CGPoint(x: 5.5, y: 5))
      sigma.line(to: CGPoint(x: 12.5, y: 5))
      sigma.lineJoinStyle = .round
      sigma.lineCapStyle = .round
      sigma.lineWidth = 1.8
      sigma.stroke()
      return true
    }
    mark.isTemplate = true
    status(mark, "FormulaSnip · Capture, Pin, and Copy LaTeX")
  }

  func status(_ image: NSImage?, _ title: String) {
    let button = item.button
    button?.image = image
    button?.title = button?.image == nil ? "∑" : ""
    button?.toolTip = title
  }
  func toast(_ message: String, symbol: String, seconds: Double = 2) {
    hideWork?.cancel()
    panel?.orderOut(nil)
    let screen =
      NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    guard let frame = screen?.visibleFrame else { return }
    let icon = NSImageView(
      image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
    icon.symbolConfiguration = .init(pointSize: 16, weight: .medium)
    icon.contentTintColor = .labelColor
    let text = NSTextField(labelWithString: message)
    text.font = .systemFont(ofSize: 14, weight: .medium)
    text.textColor = .labelColor
    let stack = NSStackView(views: [icon, text])
    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = 9
    let size = stack.fittingSize
    let w = ceil(size.width) + 36
    let h = max(44, ceil(size.height) + 22)
    let rect = NSRect(x: round(frame.midX - w / 2), y: round(frame.minY + 66), width: w, height: h)
    let p = NSPanel(
      contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    p.hidesOnDeactivate = false
    p.ignoresMouseEvents = true
    p.level = .statusBar
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = true
    let material = NSVisualEffectView(frame: NSRect(origin: .zero, size: rect.size))
    material.material = .popover
    material.state = .active
    material.wantsLayer = true
    material.layer?.cornerRadius = 15
    material.layer?.masksToBounds = true
    p.contentView = material
    material.addSubview(stack)
    stack.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: material.centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: material.centerYAnchor),
    ])
    p.orderFrontRegardless()
    panel = p
    NSAccessibility.post(
      element: NSApp as Any, notification: .announcementRequested,
      userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    let hide = DispatchWorkItem { [weak self] in
      self?.panel?.orderOut(nil)
      self?.panel = nil
    }
    hideWork = hide
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: hide)
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(_ title: String, _ sel: Selector, _ img: String? = nil, _ key: String = "")
      -> NSMenuItem
    {
      let m = menu.addItem(withTitle: title, action: sel, keyEquivalent: key)
      m.target = self
      if let img { m.image = NSImage(systemSymbolName: img, accessibilityDescription: nil) }
      return m
    }
    menu.addItem(.sectionHeader(title: "FormulaSnip"))
    for shortcut in CaptureShortcut.allCases {
      let m = add(
        shortcut == .capture ? "Capture…" : "Capture with Inline Math…", #selector(chooseSnip),
        shortcut == .capture ? "viewfinder" : "text.alignleft",
        keyErrors.contains(shortcut) ? "" : shortcut.menuKey)
      m.keyEquivalentModifierMask = shortcut.menuModifiers
      m.tag = Int(shortcut.rawValue)
    }
    _ = add("Recognize Formula from Clipboard", #selector(fromClipboard), "doc.on.clipboard")
    _ = add("Pin Image from Clipboard", #selector(pinClipboard), "pin")
    add("Close All Pins", #selector(closePins), "pin.slash").isEnabled = !pins.isEmpty
    let prev = menu.addItem(withTitle: "Copy Last Formula As", action: nil, keyEquivalent: "")
    prev.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
    prev.isEnabled = last != nil
    let copy = NSMenu()
    for f in Output.allCases {
      let m = copy.addItem(withTitle: f.name, action: #selector(recopy), keyEquivalent: "")
      m.target = self
      m.tag = f.rawValue
    }
    prev.submenu = copy
    menu.addItem(.separator())
    let formats = NSMenu()
    for f in Output.allCases {
      let option = formats.addItem(
        withTitle: f.name, action: #selector(setFormat), keyEquivalent: "")
      option.target = self
      option.tag = f.rawValue
      option.state = f == preferred ? .on : .off
    }
    let picker = menu.addItem(withTitle: "LaTeX Format", action: nil, keyEquivalent: "")
    picker.submenu = formats
    let enabled = defaults.bool(forKey: "detectControls")
    add(
      "Detect UI Controls" + (enabled && AXIsProcessTrusted() ? "" : "…"),
      #selector(toggleElements), "viewfinder"
    )
    .state = enabled && AXIsProcessTrusted() ? .on : .off
    add(
      login.status == .requiresApproval ? "Allow Login Item in System Settings…" : "Open at Login",
      #selector(toggleLogin)
    )
    .state = login.status == .enabled ? .on : .off
    menu.addItem(.separator())
    _ = add("FormulaSnip Help", #selector(help))
    _ = add("Quit FormulaSnip", #selector(quit), nil, "q")
  }
  @objc func quit() { NSApp.terminate(nil) }
  @objc func setFormat(_ sender: NSMenuItem) { defaults.set(sender.tag, forKey: "format") }
  @objc func closePins() {
    pins.forEach { $0.orderOut(nil) }
    pins.removeAll()
  }
  @objc func toggleElements() {
    if defaults.bool(forKey: "detectControls") && AXIsProcessTrusted() {
      defaults.set(false, forKey: "detectControls")
      return
    }
    defaults.set(true, forKey: "detectControls")
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
    if !AXIsProcessTrustedWithOptions(options as CFDictionary) {
      toast(
        "Allow FormulaSnip in Accessibility to detect individual controls.", symbol: "viewfinder",
        seconds: 5)
    }
  }
  @objc func toggleLogin() {
    do {
      if login.status == .enabled {
        try login.unregister()
      } else if login.status == .requiresApproval {
        SMAppService.openSystemSettingsLoginItems()
      } else {
        try login.register()
      }
      defaults.set(login.status.rawValue, forKey: "loginStatus")
    } catch { toast("Check Login Items in System Settings.", symbol: "exclamationmark.triangle") }
  }
  @objc func help() {
    if let url = Bundle.main.url(forResource: "Help", withExtension: "txt") {
      NSWorkspace.shared.open(url)
    }
  }
  @objc func recopy(_ sender: NSMenuItem) {
    guard let last, let output = Output(rawValue: sender.tag) else { return }
    copyResult(last, output)
  }
  @objc func chooseSnip(_ sender: NSMenuItem) {
    let output: Output = sender.tag == Int(CaptureShortcut.inline.rawValue) ? .inline : preferred
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { self.snip(output) }
  }
  func copyResult(_ latex: String, _ output: Output) {
    guard output.copy(latex) else {
      toast(
        "Copy failed. Use Copy Last Formula As to try again.", symbol: "exclamationmark.triangle")
      return
    }
    toast("Copied " + output.name + ". Press ⌘V to paste.", symbol: "checkmark.circle.fill")
  }
  func recognize(_ data: Data, _ output: Output) {
    let boardVersion = NSPasteboard.general.changeCount
    status(
      NSImage(systemSymbolName: "hourglass", accessibilityDescription: nil), "Recognizing formula")
    working = true
    let pending = DispatchWorkItem { [weak self] in
      self?.toast("Recognizing formula…", symbol: "hourglass", seconds: 15)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: pending)
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result { try Formula.recognize(data, model: model) }
      DispatchQueue.main.async {
        pending.cancel()
        self.working = false
        self.showIdleIcon()
        switch result {
        case .success(let latex):
          self.last = latex
          if boardVersion != NSPasteboard.general.changeCount {
            self.toast(
              "Clipboard changed. Use Copy Last Formula As to copy your result.",
              symbol: "doc.on.doc", seconds: 4)
          } else {
            self.copyResult(latex, output)
          }
        case .failure(let e):
          self.toast(
            (e as? Problem)?.reason ?? "Could not recognize the formula. Try a closer crop.",
            symbol: "exclamationmark.triangle",
            seconds: 3.5)
        }
      }
    }
  }
  @objc func fromClipboard() {
    guard !working else { return }
    let p = NSPasteboard.general
    guard
      let data = p.data(forType: .png) ?? p.data(forType: .tiff)
        ?? NSImage(pasteboard: p)?.tiffRepresentation
    else {
      toast("Copy an image of a formula first.", symbol: "photo")
      return
    }
    recognize(data, preferred)
  }

  @objc private func pinClipboard() {
    let screen =
      NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    guard let screen, let snip = Snip.fromClipboard(within: screen.visibleFrame) else {
      toast("Copy an image to the clipboard first.", symbol: "photo")
      return
    }
    showPin(snip)
  }

  private func showPin(_ snip: Snip) {
    let pin = PinPanel(
      snip: snip,
      dismiss: { [weak self] pin in self?.pins.removeAll { $0 === pin } },
      report: { [weak self] message in
        self?.toast(message, symbol: "exclamationmark.triangle", seconds: 4)
      })
    pins.append(pin)
    pin.orderFrontRegardless()
  }

  // Recheck on every attempt, but never trigger repeated consent prompts in a session.
  private func checkScreenAccess() -> Bool {
    if CGPreflightScreenCaptureAccess() { return true }
    if !requestedScreenAccess {
      requestedScreenAccess = true
      if CGRequestScreenCaptureAccess() { return true }
    }
    return false
  }

  func snip(_ output: Output) {
    guard !working else { return }
    if let capture {
      (capture.contentView as? CaptureView)?.finish(.cancel)
      return
    }
    hideWork?.cancel()
    panel?.orderOut(nil)
    guard
      let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
        ?? NSScreen.main
    else { return }
    Task { @MainActor [weak self] in
      guard let self, self.capture == nil else { return }
      // Keep the system consent dialog reachable before presenting the overlay.
      guard self.checkScreenAccess() else {
        self.toast(
          "Allow Screen Recording in System Settings, then reopen FormulaSnip.",
          symbol: "exclamationmark.triangle", seconds: 6)
        return
      }
      let useElements = defaults.bool(forKey: "detectControls") && AXIsProcessTrusted()
      let panel = CapturePanel(
        screen: screen, format: output, useElements: useElements,
        failed: { [weak self] in
          let message =
            CGPreflightScreenCaptureAccess()
            ? "Capture failed. Please try again."
            : "Allow Screen Recording in System Settings, then reopen FormulaSnip."
          self?.toast(message, symbol: "exclamationmark.triangle", seconds: 6)
        }
      ) { [weak self] action, snip in
        self?.finishCapture(action, snip, output)
      }
      self.capture = panel
      panel.present()
    }
  }

  @MainActor func finishCapture(_ action: CaptureAction, _ snip: Snip?, _ output: Output) {
    capture?.orderOut(nil)
    capture = nil
    guard action != .cancel else { return }
    let report: (String) -> Void = { [weak self] message in
      self?.toast(message, symbol: "exclamationmark.triangle", seconds: 4)
    }
    guard let snip else {
      report("Could not capture this area.")
      return
    }
    switch action {
    case .copy:
      if snip.copy() {
        toast("Image copied", symbol: "checkmark.circle.fill")
      } else {
        report("Could not copy the image.")
      }
    case .save:
      snip.save(onFailure: report)
    case .pin:
      showPin(snip)
    case .latex:
      guard let data = snip.png else {
        report("Could not read the image.")
        return
      }
      recognize(data, output)
    case .cancel: break
    }
  }
}

let app = NSApplication.shared
let controller = Controller()
app.setActivationPolicy(.accessory)
app.delegate = controller
app.run()
