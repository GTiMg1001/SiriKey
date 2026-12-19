import Cocoa

enum Route: String, CaseIterable {
    case classic, spotlight
    var name: String { self == .classic ? "通过键入使用 Siri（经典）" : "聚焦（Siri AI 入口）" }
    var path: String {
        self == .classic ? "/System/Applications/Siri.app" : "/System/Library/CoreServices/Spotlight.app"
    }
    static func saved(_ raw: String?) -> Route { raw.flatMap(Self.init(rawValue:)) ?? .classic }
}

enum SystemPanel {
    static let classicIDs = ["com.apple.Siri", "com.apple.SiriNCService"]
    static let searchIDs = ["com.apple.campo", "com.apple.Spotlight"]
    static var classicFront: Bool {
        classicIDs.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")
    }
    static var unlocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String:Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool != true && session["kCGSSessionOnConsoleKey"] as? Bool != false
    }
    // Query only sizes, layers and owning process IDs. Never capture image data, titles or content.
    static func searchPanel() -> CGSize? {
        let pids = Set(searchIDs.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier:$0) }.map(\.processIdentifier))
        guard !pids.isEmpty, let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String:Any]] else { return nil }
        for window in list {
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  let level = window[kCGWindowLayer as String] as? Int,
                  let bounds = window[kCGWindowBounds as String] as? [String:Any],
                  let rect = CGRect(dictionaryRepresentation:bounds as CFDictionary),
                  isSearchPanel(width:rect.width, height:rect.height, level:level) else { continue }
            return rect.size
        }
        return nil
    }
    static func isSearchPanel(width: CGFloat, height: CGFloat, level: Int) -> Bool {
        // Exclude the regular Siri app, status items and the full-screen opening transition.
        level > 0 && width >= 280 && width < 1300 && height >= 35 && height <= 1100
    }
    static func launch(_ route: Route, _ completion: @escaping (Error?) -> Void) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at:URL(fileURLWithPath:route.path),configuration:config) { _, error in
            DispatchQueue.main.async { completion(error) }
        }
    }
}

// A temporary lease on the ordinary "Type to Siri" preference, never the
// Accessibility control permission. Keep the user's pre-existing ON value.
final class TypingPreference {
    private let defaults = UserDefaults.standard
    private let marker = "RestoreTypingOff"
    private(set) var changed = false
    var onFailure: (() -> Void)?
    func recover() {
        changed = defaults.bool(forKey:marker)
    }
    func prepare() -> Bool {
        guard SiriState.canSetTyping() else { return false }
        if !SiriState.typing() {
            defaults.set(true,forKey:marker)
            changed = true
            guard SiriState.useTyping(true) else { restore(); return false }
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
        defaults.removeObject(forKey:marker)
    }
}

final class PanelController {
    private let typing = TypingPreference()
    private var generation = 0
    private var observers: [NSObjectProtocol] = []
    private var appearedAt = -100.0
    private var waitingForClassic = false
    private var readyAt = 0.0
    private var requestedAt = -100.0
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    var status: (String) -> Void = { _ in }
    var result: ((Route,Bool) -> Void)?
    var verified = false
    func start() {
        typing.onFailure = { [weak self] in self?.status("未能恢复键入开关，请检查 Siri 设置") }
        typing.recover()
        let center = DistributedNotificationCenter.default()
        for key in ["SiriDidAppear","SiriDidDisappear","startedListening"] {
            observers.append(center.addObserver(forName:Notification.Name("com.apple.Siri."+key), object:nil, queue:.main) { [weak self] _ in
                self?.notice(key)
            })
        }
    }
    private func notice(_ key: String) {
        switch key {
        case "SiriDidAppear":
            appearedAt = now
            if waitingForClassic {
                finishClassic(shown:true)
            }
        case "SiriDidDisappear":
            appearedAt = -100

        case "startedListening":
            if now - requestedAt < 3 { status("Siri 正在听取，请检查「通过键入使用 Siri」") }
        default: break
        }
    }
    // The system can restart the Siri process when this preference changes.
    // Prepare before waiting for a gesture, and never switch it mid-question.
    @discardableResult func configure(_ mode: Route, active: Bool = true) -> Bool {
        generation += 1
        waitingForClassic = false
        guard active && mode == .classic else { typing.restore(); return true }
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
    func cancel() {
        generation += 1
        waitingForClassic = false
        typing.restore()
    }
    func stop() {
        cancel()
        let center = DistributedNotificationCenter.default()
        for observer in observers { center.removeObserver(observer) }
        observers.removeAll()
    }
    func show(_ route: Route, viaGesture: Bool) {
        guard SystemPanel.unlocked else { return }
        if now - requestedAt < 0.48 { return }
        generation += 1
        requestedAt = now
        verified = false
        waitingForClassic = false
        if route == .spotlight {
            status("正在打开聚焦…")
            if SystemPanel.searchPanel() == nil {
                // The macOS menu bar's own toggle. Siri AI and plain Spotlight both use this bar.
                DistributedNotificationCenter.default().postNotificationName(.init("com.apple.spotlight.toggle"),object:nil,userInfo:nil,deliverImmediately:true)
            }
            checkSpotlight(generation, attempt:0)
            return
        }
        guard SiriState.assistantEnabled() != 0 else {
            status("请在系统设置中打开 Siri")
            result?(.classic,false)
            return
        }
        if !SiriState.typing() && !configure(.classic) {
            result?(.classic,false)
            return
        }
        waitingForClassic = true
        status("正在唤起键入栏…")
        // Give the OS the first chance to handle a native double-Command shortcut.
        if viaGesture && now - appearedAt < 0.5 {
            finishClassic(shown:true)
            return
        }
        let token = generation
        let alreadyFront = SystemPanel.classicFront
        DispatchQueue.main.asyncAfter(deadline:.now() + max(readyAt - now, viaGesture ? 0.065 : 0.035)) { [weak self] in
            guard let self, self.generation == token, self.waitingForClassic, SystemPanel.unlocked else { return }
            if viaGesture && !alreadyFront && SystemPanel.classicFront {
                self.awaitAppearance(token)
                return
            }
            self.awaitAppearance(token)
            SystemPanel.launch(.classic) { [weak self] error in
                if let self, error != nil, token == self.generation, self.waitingForClassic {
                    self.finishClassic(shown:false)
                }
            }
        }
    }
    private func awaitAppearance(_ token: Int) {
        DispatchQueue.main.asyncAfter(deadline:.now()+3.7) { [weak self] in
            guard let self, self.generation == token && self.waitingForClassic else { return }
            self.finishClassic(shown:false)
        }
    }
    private func finishClassic(shown: Bool) {
        waitingForClassic = false
        verified = shown
        status(shown ? "系统已显示 Siri" : "未收到 Siri 显示确认，请检查 Siri 设置")
        result?(.classic,shown)
    }
    private func checkSpotlight(_ token: Int, attempt: Int) {
        guard token == generation, SystemPanel.unlocked else { return }
        if let size = SystemPanel.searchPanel() {
            verified = true
            status("聚焦栏已显示")
            if result != nil { print("Spotlight window \(Int(size.width))×\(Int(size.height))") }
            result?(.spotlight,true)
            return
        }
        if attempt == 9 {
            // Older systems without the menu's distributed notification.
            SystemPanel.launch(.spotlight) { _ in }
        }
        if attempt >= 22 {
            status("未检测到聚焦栏，可用 ⌘空格 检查聚焦")
            result?(.spotlight,false)
            return
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.14) { [weak self] in self?.checkSpotlight(token, attempt:attempt+1) }
    }
}
