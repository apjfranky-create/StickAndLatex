import AppKit
import Carbon.HIToolbox

/// Register one specific chord only for our last pasteboard write. No keyboard monitor.
final class PasteShortcut {
  static let hotKeyID: UInt32 = 100
  private var key: EventHotKeyRef?
  private var timer: Timer?
  private var version = -1
  private var expires = Date.distantPast

  var enabled: Bool {
    get { !UserDefaults.standard.bool(forKey: "disableControlV") }
    set {
      UserDefaults.standard.set(!newValue, forKey: "disableControlV")
      if !newValue { stop() }
    }
  }

  private var valid: Bool {
    key != nil && version == NSPasteboard.general.changeCount && Date() < expires
  }

  func arm() -> Bool {
    stop()
    guard enabled, CGPreflightPostEventAccess() else { return false }
    let id = EventHotKeyID(signature: signature, id: Self.hotKeyID)
    guard
      RegisterEventHotKey(
        UInt32(kVK_ANSI_V), UInt32(controlKey), id, GetApplicationEventTarget(), 0, &key) == noErr
    else {
      return false
    }
    version = NSPasteboard.general.changeCount
    expires = Date().addingTimeInterval(60)
    let check = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
      guard let self else { return }
      if !self.valid { self.stop() }
    }
    RunLoop.main.add(check, forMode: .common)
    timer = check
    return true
  }

  func stop() {
    timer?.invalidate()
    timer = nil
    if let key { UnregisterEventHotKey(key) }
    key = nil
  }

  func paste() {
    defer { stop() }
    guard valid, CGPreflightPostEventAccess(),
      let down = CGEvent(
        keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
    else { return }
    for event in [down, up] {
      event.flags = .maskCommand
      event.post(tap: .cgSessionEventTap)
    }
  }
}
