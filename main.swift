import Cocoa
import ServiceManagement

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let panel = PanelController()
    private let defaults = UserDefaults.standard
    private let menu = NSMenu()
    private let checkingPanel = CommandLine.arguments.contains("--check-panel")
    private let shortcutHint = "连按两次同一侧 ⌘"
    private var item: NSStatusItem!
    private var timer: Timer?
    private var taps = DoubleTap()
    private var active = true
    private var slow = false
    private var paused = false
    private var message = ""
    private var conflict = false

    private var oldAppRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: "local.doublecommand.siri").isEmpty
    }

    private var shortcutEnabled: Bool { !paused && !conflict }

    private var displayStatus: String {
        if conflict { return "请先退出旧版 DoubleCommand" }
        if paused { return "快捷键已暂停" }
        return message.isEmpty ? shortcutHint : message
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
               $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
           }) {
            if checkingPanel {
                print("请先退出正在运行的 SiriKey 再进行窗口测试")
                exit(2)
            }
            NSApp.terminate(nil)
            return
        }

        // Clear the obsolete destination saved by v1.0, including on upgrades.
        defaults.removeObject(forKey: "route")
        slow = defaults.bool(forKey: "extendedGap")
        conflict = oldAppRunning
        reset()

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "⌘²"
        item.button?.font = NSFont.systemFont(ofSize: 15, weight: .medium)
        item.button?.setAccessibilityLabel("SiriKey")
        item.menu = menu
        menu.delegate = self
        panel.status = { [weak self] text in
            guard let self else { return }
            self.message = text
            self.updateTitle()
            if self.checkingPanel { print(text) }
        }
        panel.start()
        if checkingPanel {
            runPanelCheck()
            return
        }

        panel.configure(active: shortcutEnabled)
        let center = NSWorkspace.shared.notificationCenter
        for key in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                    NSWorkspace.screensDidSleepNotification] {
            center.addObserver(self, selector: #selector(suspendEvents), name: key, object: nil)
        }
        for key in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification,
                    NSWorkspace.screensDidWakeNotification] {
            center.addObserver(self, selector: #selector(resumeEvents), name: key, object: nil)
        }
        for key in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector: #selector(appsChanged(_:)), name: key, object: nil)
        }
        let poll = Timer(timeInterval: 0.016, repeats: true) { [weak self] _ in
            guard let self, self.active, self.shortcutEnabled else { return }
            self.receive(.current())
        }
        poll.tolerance = 0.003
        timer = poll
        RunLoop.main.add(poll, forMode: .common)
        updateTitle()
    }

    // Feed in-memory samples through the same gesture path as the running app.
    private func runPanelCheck() {
        guard shortcutEnabled else {
            print(displayStatus)
            exit(2)
        }
        let typingBefore = SiriState.typing()
        var confirmed = false
        panel.result = { shown in
            confirmed = shown && SiriState.typing()
            print("Siri displayed with typing enabled:", confirmed)
        }
        panel.configure(active: true)
        for (index, side) in [UInt8(0), 1, 0, 1, 0].enumerated() {
            receive(Snapshot(time: Double(index) * 0.08, side: side, interrupted: false, count: 0))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6.5) { [weak self] in
            guard let self else { exit(2) }
            self.panel.stop()
            let restored = typingBefore == SiriState.typing()
            print("Restored original typing preference:", restored)
            exit(confirmed && restored ? 0 : 1)
        }
    }

    private func receive(_ input: Snapshot) {
        if taps.sample(input) { panel.show(viaGesture: true) }
    }

    private func reset() {
        taps = DoubleTap(gap: slow ? 0.6 : 0.42)
    }

    private func applyShortcutState() {
        reset()
        message = ""
        panel.configure(active: shortcutEnabled)
        updateTitle()
    }

    private func syncConflict() {
        let running = oldAppRunning
        guard running != conflict else { return }
        conflict = running
        applyShortcutState()
    }

    @objc private func appsChanged(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == "local.doublecommand.siri" else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.syncConflict() }
    }

    @objc private func suspendEvents() {
        active = false
        reset()
        panel.cancelPendingLaunch()
    }

    @objc private func resumeEvents() {
        active = true
        reset()
    }

    private func updateTitle() {
        item.button?.toolTip = "SiriKey · 通过键入使用 Siri（经典）\n\(displayStatus)"
        item.button?.appearsDisabled = !shortcutEnabled
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        syncConflict()
        reset()
        menu.removeAllItems()
        menu.autoenablesItems = false
        @discardableResult func row(_ text: String, _ action: Selector? = nil, key: String = "") -> NSMenuItem {
            let line = menu.addItem(withTitle: text, action: action, keyEquivalent: key)
            line.target = self
            line.isEnabled = action != nil
            return line
        }
        row("SiriKey   ·   \(displayStatus)")
        let trigger = row("通过键入使用 Siri（经典）", #selector(showNow))
        trigger.isEnabled = shortcutEnabled
        trigger.image = NSImage(systemSymbolName: "arrow.up.forward.app", accessibilityDescription: nil)
        menu.addItem(.separator())
        row("放宽连按间隔至 0.6 秒", #selector(toggleGap)).state = slow ? .on : .off
        row("登录时启动", #selector(toggleLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        row(paused ? "恢复双按 ⌘" : "暂停双按 ⌘", #selector(togglePause))
        menu.addItem(.separator())
        row("打开 Siri 设置…", #selector(settings))
        row("使用说明…", #selector(help))
        row("退出 SiriKey", #selector(quit), key: "q")
    }

    @objc private func showNow() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, self.active, self.shortcutEnabled else { return }
            self.panel.show(viaGesture: false)
        }
    }

    @objc private func togglePause() {
        paused.toggle()
        applyShortcutState()
    }

    @objc private func toggleGap() {
        slow.toggle()
        defaults.set(slow, forKey: "extendedGap")
        reset()
    }

    @objc private func toggleLogin() {
        do {
            let service = SMAppService.mainApp
            switch service.status {
            case .enabled:
                try service.unregister()
            case .requiresApproval:
                SMAppService.openSystemSettingsLoginItems()
            default:
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc private func settings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func help() {
        let alert = NSAlert()
        alert.messageText = "连按两次 ⌘，直接键入"
        alert.informativeText = """
        连续短按同一侧的 Command 键两次，每次都松开。看到经典 Siri 输入栏后即可打字，按 Esc 关闭。

        也可以点菜单栏的 ⌘²，选择「通过键入使用 Siri（经典）」直接打开输入栏。

        SiriKey 会开启系统的「通过键入使用 Siri」。暂停双按或从菜单正常退出时，会恢复原来的开关状态。

        如果出现两个窗口，可在 Siri 设置里将系统快捷键改为其他组合。
        """
        alert.addButton(withTitle: "知道了")
        NSApp.activate()
        alert.runModal()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        panel.stop()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments == ["--test"] {
    print("\(runGestureTests()) gesture tests passed")
    exit(0)
}
if arguments.contains("--check-panel") && arguments != ["--check-panel"] && arguments != ["--check-panel", "classic"] {
    print("Usage: SiriKey --check-panel [classic]")
    exit(2)
}

let application = NSApplication.shared
let appDelegate = Controller()
application.delegate = appDelegate
application.setActivationPolicy(.accessory)
application.run()
