import Cocoa
import Carbon.HIToolbox
import ServiceManagement

let model = Bundle.main.resourceURL!.appendingPathComponent("model")
let snipaste = URL(fileURLWithPath:"/Applications/Snipaste.app")
let signature: OSType = 0x46534E50 // FSNP
let defaults = UserDefaults.standard
defaults.register(defaults:["showObsidian":true])

func invokeHotKey(_ next: EventHandlerCallRef?, _ event: EventRef?, _ data: UnsafeMutableRawPointer?) -> OSStatus {
    var key = EventHotKeyID(signature:0,id:0)
    guard let event = event, let data = data,
        GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&key)==noErr,
        key.signature == signature, let format = Output(rawValue:Int(key.id)) else { return OSStatus(eventNotHandledErr) }
    Unmanaged<Controller>.fromOpaque(data).takeUnretainedValue().snip(format)
    return noErr
}

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
    let menu = NSMenu()
    var keys: [EventHotKeyRef] = []
    var last: String?
    var panel: NSPanel?
    var hideWork: DispatchWorkItem?
    var active: Task<Void,Never>?
    var working = false
    var currentDir: URL?
    var keyErrors = [String]()
    let login = SMAppService.mainApp

    func applicationDidFinishLaunching(_ notification:Notification) {
        if let id = Bundle.main.bundleIdentifier, NSRunningApplication.runningApplications(withBundleIdentifier:id).count>1 {
            NSApp.terminate(nil); return
        }
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        status("sum","FormulaSnip · 截图识别公式")
        item.button?.setAccessibilityLabel("FormulaSnip 公式截图")
        var spec = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let ok = InstallEventHandler(GetApplicationEventTarget(), invokeHotKey,1,&spec,Unmanaged.passUnretained(self).toOpaque(),nil)
        for f in [Output.display,.inline] {
            let modifiers = UInt32(controlKey | cmdKey | (f == .inline ? shiftKey : 0))
            var ref: EventHotKeyRef?
            let r = RegisterEventHotKey(UInt32(kVK_ANSI_M),modifiers,EventHotKeyID(signature:signature,id:UInt32(f.rawValue)),GetApplicationEventTarget(),0,&ref)
            if ok == noErr, r == noErr, let ref { keys.append(ref) }
            else { keyErrors.append(f.name) }
        }
        if CommandLine.arguments.contains("--enable-login") && (login.status == .notRegistered || login.status == .notFound) {
            do { try login.register() } catch { fputs("Login item registration failed \(error)\n",stderr) }
        }
        defaults.set(keys.count,forKey:"registeredShortcutCount")
        defaults.set(login.status.rawValue,forKey:"loginStatus")
        if !keyErrors.isEmpty { toast(keyErrors.joined(separator:"、")+"快捷键被占用，请使用菜单",symbol:"exclamationmark.triangle",seconds:5) }
    }
    func applicationWillTerminate(_ notification: Notification) {
        active?.cancel()
        if let d = currentDir { try? FileManager.default.removeItem(at:d) }
        for key in keys { UnregisterEventHotKey(key) }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { item.button?.performClick(nil) }
        return false
    }

    func status(_ symbol: String, _ title: String) {
        let button = item.button
        button?.image = NSImage(systemSymbolName:symbol,accessibilityDescription:title)
        button?.title = button?.image == nil ? "∑" : ""
        button?.toolTip = title
    }
    func toast(_ message: String, symbol: String, seconds: Double = 2) {
        hideWork?.cancel()
        panel?.orderOut(nil)
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }
        let icon = NSImageView(image:NSImage(systemSymbolName:symbol,accessibilityDescription:nil) ?? NSImage())
        icon.symbolConfiguration = .init(pointSize:16,weight:.medium)
        icon.contentTintColor = .labelColor
        let text = NSTextField(labelWithString:message)
        text.font = .systemFont(ofSize:14,weight:.medium)
        text.textColor = .labelColor
        let stack = NSStackView(views:[icon,text])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 9
        let size = stack.fittingSize
        let w = ceil(size.width)+36, h = max(44,ceil(size.height)+22)
        let rect = NSRect(x:round(frame.midX-w/2),y:round(frame.minY+66),width:w,height:h)
        let p = NSPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        let material = NSVisualEffectView(frame:NSRect(origin:.zero,size:rect.size))
        material.material = .popover; material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = 15; material.layer?.masksToBounds = true
        p.contentView = material
        material.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo:material.centerXAnchor),stack.centerYAnchor.constraint(equalTo:material.centerYAnchor)])
        p.orderFrontRegardless(); panel = p
        NSAccessibility.post(element:NSApp as Any, notification:.announcementRequested, userInfo:[.announcement:message,.priority:NSAccessibilityPriorityLevel.medium.rawValue])
        let hide = DispatchWorkItem { [weak self] in self?.panel?.orderOut(nil); self?.panel = nil }
        hideWork = hide
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:hide)
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        func add(_ title:String,_ sel:Selector,_ img:String? = nil,_ key:String = "") -> NSMenuItem {
            let m = menu.addItem(withTitle:title,action:sel,keyEquivalent:key); m.target = self
            if let img { m.image = NSImage(systemSymbolName:img,accessibilityDescription:nil) }
            return m
        }
        menu.addItem(.sectionHeader(title:"FormulaSnip"))
        for f in [Output.display,.inline] {
            let m = add("截取"+f.name,#selector(chooseSnip),f == .display ? "text.aligncenter":"text.alignleft",keyErrors.contains(f.name) ? "" : "m")
            m.keyEquivalentModifierMask = f == .display ? [.control,.command] : [.control,.shift,.command]
            m.tag = f.rawValue
        }
        _ = add("识别剪贴板图片",#selector(fromClipboard),"doc.on.clipboard")
        let prev = menu.addItem(withTitle:"重新复制上次公式",action:nil,keyEquivalent:"")
        prev.image = NSImage(systemSymbolName:"doc.on.doc",accessibilityDescription:nil)
        prev.isEnabled = last != nil
        let copy = NSMenu()
        for f in Output.allCases {
            let m = copy.addItem(withTitle:f.name,action:#selector(recopy),keyEquivalent:"")
            m.target = self; m.tag = f.rawValue
        }
        prev.submenu = copy
        menu.addItem(.separator())
        add("复制后切换到 Obsidian",#selector(toggleSwitch)).state = defaults.bool(forKey:"showObsidian") ? .on : .off
        add(login.status == .requiresApproval ? "在系统设置中允许登录时启动…" : "登录时启动",#selector(toggleLogin)).state = login.status == .enabled ? .on : .off
        menu.addItem(.separator())
        _ = add("使用说明",#selector(help))
        _ = add("退出 FormulaSnip",#selector(quit),nil,"q")
    }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func toggleSwitch() { defaults.set(!defaults.bool(forKey:"showObsidian"),forKey:"showObsidian") }
    @objc func toggleLogin() {
        do {
            if login.status == .enabled { try login.unregister() }
            else if login.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            else { try login.register() }
            defaults.set(login.status.rawValue,forKey:"loginStatus")
        } catch { toast("请在系统设置的登录项中修改",symbol:"exclamationmark.triangle") }
    }
    @objc func help() {
        if let url = Bundle.main.url(forResource:"使用说明",withExtension:"txt") { NSWorkspace.shared.open(url) }
    }
    @objc func recopy(_ sender:NSMenuItem) {
        guard let last, let output = Output(rawValue:sender.tag) else { return }
        copyResult(last,output)
    }
    @objc func chooseSnip(_ sender:NSMenuItem) {
        let output = Output(rawValue:sender.tag) ?? .display
        DispatchQueue.main.asyncAfter(deadline:.now()+0.18) { self.snip(output) }
    }
    func copyResult(_ latex: String,_ output: Output) {
        let board = NSPasteboard.general
        board.clearContents()
        guard board.setString(output.format(latex),forType:.string) else {
            toast("写入失败，请在菜单中重新复制",symbol:"exclamationmark.triangle"); return
        }
        if defaults.bool(forKey:"showObsidian"), let obsidian = NSRunningApplication.runningApplications(withBundleIdentifier:"md.obsidian").first, !obsidian.isActive, let appURL = obsidian.bundleURL {
            NSWorkspace.shared.openApplication(at:appURL,configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil)
        }
        toast("已复制"+output.name+"，按 ⌘V 粘贴",symbol:"checkmark.circle.fill")
    }
    func recognize(_ data:Data, _ output:Output) {
        let boardVersion = NSPasteboard.general.changeCount
        status("hourglass","正在识别公式")
        working = true
        let pending = DispatchWorkItem { [weak self] in self?.toast("正在识别公式…",symbol:"hourglass",seconds:15) }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.5,execute:pending)
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try Formula.recognize(data,model:model) }
            DispatchQueue.main.async {
                pending.cancel()
                self.working = false
                self.status("sum","FormulaSnip · 截图识别公式")
                switch result {
                case .success(let latex):
                    self.last = latex
                    if boardVersion != NSPasteboard.general.changeCount {
                        self.toast("剪贴板已变化，请从 ∑ 菜单重新复制公式",symbol:"doc.on.doc",seconds:4)
                    } else { self.copyResult(latex,output) }
                case .failure(let e):
                    self.toast((e as? Problem)?.reason ?? "无法识别，请重新框选公式",symbol:"exclamationmark.triangle",seconds:3.5)
                }
            }
        }
    }
    @objc func fromClipboard() {
        guard !working else { return }
        active?.cancel()
        let p = NSPasteboard.general
        guard let data = p.data(forType:.png) ?? p.data(forType:.tiff) ?? NSImage(pasteboard:p)?.tiffRepresentation else {
            toast("请先复制一张公式图片",symbol:"photo"); return
        }
        recognize(data,.display)
    }
    func snip(_ output: Output) {
        guard !working else { return }
        active?.cancel()
        hideWork?.cancel(); panel?.orderOut(nil)
        active = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let fm = FileManager.default
                let dir = fm.temporaryDirectory.appendingPathComponent("FormulaSnip-"+UUID().uuidString,isDirectory:true)
                try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:448])
                self.currentDir = dir
                defer {
                    try? fm.removeItem(at:dir)
                    if self.currentDir == dir { self.currentDir = nil }
                }
                let target = dir.appendingPathComponent("formula.png")
                if NSRunningApplication.runningApplications(withBundleIdentifier:"com.Snipaste").isEmpty {
                    let cfg = NSWorkspace.OpenConfiguration()
                    cfg.activates = false
                    _ = try await NSWorkspace.shared.openApplication(at:snipaste,configuration:cfg)
                    try await Task.sleep(nanoseconds:1_200_000_000)
                }
                try Task.checkCancellation()
                let proc = Process()
                proc.executableURL = snipaste.appendingPathComponent("Contents/MacOS/Snipaste")
                proc.arguments = ["snip","-o",target.path]
                proc.standardOutput = FileHandle.nullDevice; proc.standardError = FileHandle.nullDevice
                try proc.run()
                // Only check this request's private PNG. No clipboard or global keyboard monitoring.
                for i in 0..<600 {
                    try await Task.sleep(nanoseconds:i<100 ? 65_000_000 : 160_000_000)
                    if fm.fileExists(atPath:target.path), let data = try? Data(contentsOf:target), data.count>12,
                       let src = CGImageSourceCreateWithData(data as CFData,nil), CGImageSourceGetStatus(src) == .statusComplete {
                        self.recognize(data,output)
                        return
                    }
                    if !proc.isRunning && proc.terminationStatus != 0 && i>20 {
                        throw Problem("请先打开 Snipaste，再重新截图")
                    }
                }
            } catch is CancellationError { return }
            catch { self.toast("无法调用 Snipaste，请在菜单中识别剪贴板图片",symbol:"exclamationmark.triangle",seconds:4) }
        }
    }
}

let app = NSApplication.shared
let controller = Controller()
app.setActivationPolicy(.accessory)
app.delegate = controller
app.run()
