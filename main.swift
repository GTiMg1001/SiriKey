import Cocoa
import ServiceManagement

func runChecks() {
    let gestures = runGestureTests()
    precondition(Route.saved(nil) == .classic)
    precondition(Route.saved("spotlight") == .spotlight)
    precondition(Route.saved("unknown") == .classic)
    precondition(Route.saved("classic") == .classic)
    precondition(SystemPanel.isSearchPanel(width:640,height:57,level:23))
    precondition(!SystemPanel.isSearchPanel(width:129,height:157,level:0))
    precondition(!SystemPanel.isSearchPanel(width:900,height:770,level:0))
    precondition(!SystemPanel.isSearchPanel(width:1440,height:870,level:23))
    print("\(gestures) gesture tests + 8 mode and window tests passed")
}

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let panel = PanelController()
    private let defaults = UserDefaults.standard
    private let menu = NSMenu()
    private var item: NSStatusItem!
    private var timer: Timer?
    private var taps = DoubleTap()
    private var active = true
    private var slow = false
    private var paused = false
    private var mode = Route.classic
    private var message = "连按两次同一侧 ⌘"
    private var lastReport = ""
    private var testMode: Route?
    private var testPassed = false
    private var typingBefore = false
    private var conflict = false
    private var oldAppRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier:"local.doublecommand.siri").isEmpty
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if args.contains("--check-panel"), let raw = args.last, let route = Route(rawValue:raw) {
            testMode = route
            mode = route
        } else {
            if let id = Bundle.main.bundleIdentifier,
               NSRunningApplication.runningApplications(withBundleIdentifier:id).contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
                NSApp.terminate(nil)
                return
            }
            mode = .saved(defaults.string(forKey:"route"))
        }
        slow = defaults.bool(forKey:"extendedGap")
        typingBefore = SiriState.typing()
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.button?.title = "⌘²"
        item.button?.font = NSFont.systemFont(ofSize:15,weight:.medium)
        item.button?.setAccessibilityLabel("SiriKey")
        item.menu = menu
        menu.delegate = self
        panel.status = { [weak self] text in
            self?.message = text
            self?.updateTitle()
            if self?.testMode != nil { print(text) }
        }
        panel.start()
        if testMode != nil { runPanelCheck(); return }
        syncConflict()
        panel.configure(mode, active:!conflict)
        reset()
        let center = NSWorkspace.shared.notificationCenter
        for key in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification] {
            center.addObserver(self, selector:#selector(suspendEvents), name:key, object:nil)
        }
        for key in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.screensDidWakeNotification] {
            center.addObserver(self, selector:#selector(resumeEvents), name:key, object:nil)
        }
        for key in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector:#selector(appsChanged(_:)), name:key, object:nil)
        }
        let poll = Timer(timeInterval:0.016, repeats:true) { [weak self] _ in
            guard let self, self.active, !self.paused, !self.conflict else { return }
            self.receive(.current())
        }
        poll.tolerance = 0.003
        timer = poll
        RunLoop.main.add(poll,forMode:.common)
        updateTitle()
    }
    private func runPanelCheck() {
        guard let check = testMode else { return }
        print("Testing",check.rawValue,"typing before",typingBefore,"AI capability",SiriState.aiAvailable())
        panel.result = { [weak self] mode, ok in
            guard let self else { return }
            self.testPassed = ok && mode == check
            print("Panel confirmed",ok,"Type to Siri during test",SiriState.typing())
        }
        panel.configure(check)
        for (idx, side) in [UInt8(0),1,0,1,0].enumerated() {
            receive(Snapshot(time:Double(idx)*0.08,side:side,interrupted:false,count:0))
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+6.5) { [weak self] in
            guard let self else { exit(2) }
            self.panel.stop()
            let original = self.typingBefore == SiriState.typing()
            print("Restored original typing preference",original)
            exit(self.testPassed && original ? 0 : 1)
        }
    }
    private func receive(_ input: Snapshot) {
        if taps.sample(input) {
            panel.show(mode,viaGesture:true)
        }
    }
    private func reset() { taps = DoubleTap(gap:slow ? 0.6 : 0.42) }
    private func syncConflict() {
        let previous = conflict
        conflict = oldAppRunning
        if previous != conflict { panel.configure(mode,active:!conflict && !paused) }
        reset()
        updateTitle()
    }
    @objc private func appsChanged(_ n: Notification) {
        guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, app.bundleIdentifier == "local.doublecommand.siri" else { return }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.15) { [weak self] in self?.syncConflict() }
    }
    @objc private func suspendEvents() { active = false; reset() }
    @objc private func resumeEvents() { active = true; reset() }
    private func updateTitle() {
        let state = conflict ? "请先退出旧版 DoubleCommand" : paused ? "快捷键已暂停" : message
        let report = "SiriKey · \(mode.name)\n\(state)"
        if report != lastReport {
            lastReport = report
            item.button?.toolTip = report
            item.button?.appearsDisabled = paused || conflict
        }
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        syncConflict()
        menu.removeAllItems()
        menu.autoenablesItems = false
        @discardableResult func row(_ text: String, _ action:Selector? = nil, key:String = "") -> NSMenuItem {
            let line = menu.addItem(withTitle:text,action:action,keyEquivalent:key)
            line.target = self
            line.isEnabled = action != nil
            return line
        }
        row("SiriKey   ·   \(conflict ? "请退出旧版 DoubleCommand" : (paused ? "快捷键已暂停" : message))")
        let trigger = row("立即打开",#selector(showNow))
        trigger.isEnabled = !paused && !conflict
        trigger.image = NSImage(systemSymbolName:"arrow.up.forward.app",accessibilityDescription:nil)
        menu.addItem(.separator())
        for target in Route.allCases {
            let entry = row(target.name, #selector(choose(_:)))
            entry.representedObject = target.rawValue
            entry.state = mode == target ? .on : .off
        }
        if SiriState.aiAvailable() == 0 {
            row("本机暂不支持 Siri AI 提问，仍可使用聚焦")
        } else {
            row("开启 Siri AI 后，可在聚焦结果中选择「问问 Siri」")
        }
        menu.addItem(.separator())
        row("放宽连按间隔至 0.6 秒",#selector(toggleGap)).state = slow ? .on : .off
        row("登录时启动",#selector(toggleLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        row(paused ? "恢复双按 ⌘" : "暂停双按 ⌘",#selector(togglePause))
        menu.addItem(.separator())
        row("打开 Siri 设置…",#selector(settings))
        row("使用说明…",#selector(help))
        row("退出 SiriKey",#selector(quit),key:"q")
    }
    @objc private func choose(_ sender:NSMenuItem) {
        guard let raw = sender.representedObject as? String, let newMode = Route(rawValue:raw) else { return }
        mode = newMode
        defaults.set(mode.rawValue,forKey:"route")
        message = "连按两次同一侧 ⌘"
        panel.configure(mode,active:!conflict && !paused)
        reset()
        updateTitle()
    }
    @objc private func showNow() {
        DispatchQueue.main.asyncAfter(deadline:.now()+0.12) { [weak self] in
            if let self { self.panel.show(self.mode, viaGesture:false) }
        }
    }
    @objc private func togglePause() { paused.toggle(); reset(); panel.configure(mode,active:!conflict && !paused); updateTitle() }
    @objc private func toggleGap() { slow.toggle(); defaults.set(slow,forKey:"extendedGap"); reset() }
    @objc private func toggleLogin() {
        do {
            let service = SMAppService.mainApp
            if service.status == .enabled { try service.unregister() }
            else if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            else {
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch { NSAlert(error:error).runModal() }
    }
    @objc private func settings() {
        if let url = URL(string:"x-apple.systempreferences:com.apple.Siri-Settings.extension") { NSWorkspace.shared.open(url) }
    }
    @objc private func help() {
        let alert = NSAlert()
        alert.messageText = "连按两次 ⌘，直接键入"
        alert.informativeText = """
        在同一侧 Command 键上短按、松开，再短按、松开。输入栏出现后打字，按 Esc 关闭。

        经典模式会开启「通过键入使用 Siri」。切到聚焦、暂停或正常退出时，会恢复启动前的开关。首次使用如果 macOS 询问是否启用快捷键，请按自己的需要选择。

        聚焦模式使用 Apple 的系统输入栏。Siri AI 可用时，输入问题后选择「问问 Siri」。这里切换的是入口，Siri 版本由系统设置决定。

        本工具只检查修饰键状态与累计事件数，不读取输入内容，不代按回车。若系统已自行处理双按快捷键而出现两个窗口，请在 Siri 设置里将系统快捷键改为其他组合。
        """
        alert.addButton(withTitle:"知道了")
        NSApp.activate()
        alert.runModal()
    }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        panel.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
}

if CommandLine.arguments.contains("--test") { runChecks(); exit(0) }
let application = NSApplication.shared
let appDelegate = Controller()
application.delegate = appDelegate
application.setActivationPolicy(.accessory)
application.run()
