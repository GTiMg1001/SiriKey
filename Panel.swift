import Cocoa

enum SystemPanel {
    static var siriIsFrontmost: Bool {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        return front == "com.apple.Siri" || front == "com.apple.SiriNCService"
    }

    static var unlocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool != true
            && session["kCGSSessionOnConsoleKey"] as? Bool != false
    }

    static func launch(_ completion: @escaping (Error?) -> Void) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        let siri = URL(fileURLWithPath: "/System/Applications/Siri.app")
        NSWorkspace.shared.openApplication(at: siri, configuration: config) { _, error in
            DispatchQueue.main.async { completion(error) }
        }
    }
}

// Only restore the preference if SiriKey originally turned it on. Persist that
// fact across unexpected termination, so the next normal exit can recover it.
final class TypingPreference {
    private let defaults = UserDefaults.standard
    private let marker = "RestoreTypingOff"
    private var changed = false
    var onFailure: (() -> Void)?

    func recover() {
        changed = defaults.bool(forKey: marker)
    }

    func prepare() -> Bool {
        guard SiriState.canSetTyping() else { return false }
        if !SiriState.typing() {
            defaults.set(true, forKey: marker)
            changed = true
            guard SiriState.useTyping(true) else {
                restore()
                return false
            }
        }
        return true
    }

    func restore() {
        guard changed else { return }
        guard SiriState.canSetTyping(), !SiriState.typing() || SiriState.useTyping(false) else {
            onFailure?()
            return
        }
        changed = false
        defaults.removeObject(forKey: marker)
    }
}

final class PanelController {
    private let typing = TypingPreference()
    private var generation = 0
    private var observers: [NSObjectProtocol] = []
    private var appearedAt = -Double.infinity
    private var waitingForSiri = false
    private var readyAt = 0.0
    private var requestedAt = -Double.infinity
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    var status: (String) -> Void = { _ in }
    var result: ((Bool) -> Void)?

    func start() {
        typing.onFailure = { [weak self] in self?.status("未能恢复键入开关，请检查 Siri 设置") }
        typing.recover()
        let center = DistributedNotificationCenter.default()
        for key in ["SiriDidAppear", "SiriDidDisappear", "startedListening"] {
            let name = Notification.Name("com.apple.Siri." + key)
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.notice(key)
            }
            observers.append(observer)
        }
    }

    private func notice(_ key: String) {
        switch key {
        case "SiriDidAppear":
            appearedAt = now
            if waitingForSiri { finish(shown: true) }
        case "SiriDidDisappear":
            appearedAt = -Double.infinity
        case "startedListening":
            if now - requestedAt < 3 { status("Siri 正在听取，请检查「通过键入使用 Siri」") }
        default:
            break
        }
    }

    // Changing this preference can restart Siri. Prepare before the first
    // gesture and keep typing enabled for the entire active session.
    @discardableResult
    func configure(active: Bool) -> Bool {
        cancelPendingLaunch()
        guard active else {
            typing.restore()
            return true
        }
        guard SiriState.assistantEnabled() != 0 else {
            status("请在系统设置中打开 Siri")
            return false
        }
        let alreadyTyping = SiriState.typing()
        guard typing.prepare() else {
            status("无法开启键入，请检查「辅助功能 → Siri」")
            return false
        }
        if !alreadyTyping { readyAt = now + 1.25 }
        return true
    }

    func cancelPendingLaunch() {
        generation += 1
        waitingForSiri = false
    }

    func stop() {
        configure(active: false)
        let center = DistributedNotificationCenter.default()
        for observer in observers { center.removeObserver(observer) }
        observers.removeAll()
    }

    func show(viaGesture: Bool) {
        guard SystemPanel.unlocked, now - requestedAt >= 0.48 else { return }
        cancelPendingLaunch()
        requestedAt = now
        guard SiriState.assistantEnabled() != 0 else {
            status("请在系统设置中打开 Siri")
            result?(false)
            return
        }
        if !SiriState.typing() && !configure(active: true) {
            result?(false)
            return
        }
        waitingForSiri = true
        status("正在唤起键入栏…")
        // Give the native double-Command shortcut the first chance to respond.
        if viaGesture && now - appearedAt < 0.5 {
            finish(shown: true)
            return
        }

        let token = generation
        let alreadyFront = SystemPanel.siriIsFrontmost
        let delay = max(readyAt - now, viaGesture ? 0.065 : 0.035)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.generation == token, self.waitingForSiri else { return }
            guard SystemPanel.unlocked else {
                self.cancelPendingLaunch()
                return
            }
            self.awaitAppearance(token)
            if viaGesture && !alreadyFront && SystemPanel.siriIsFrontmost { return }
            SystemPanel.launch { [weak self] error in
                if let self, error != nil, token == self.generation, self.waitingForSiri {
                    self.finish(shown: false)
                }
            }
        }
    }

    private func awaitAppearance(_ token: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.7) { [weak self] in
            guard let self, self.generation == token, self.waitingForSiri else { return }
            self.finish(shown: false)
        }
    }

    private func finish(shown: Bool) {
        waitingForSiri = false
        status(shown ? "系统已显示 Siri" : "未收到 Siri 显示确认，请检查 Siri 设置")
        result?(shown)
    }
}
