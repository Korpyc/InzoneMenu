import AppKit

enum BalanceRequest: Equatable {
    case skip, read, set(Int)
}

struct Headset {
    var battery: Int?
    var charging = false
    var firmware = ""
    var minutes: Int?
    var balance: Int?
    var issue: ReceiverIssue?
    var present = false

    static func read(_ setting: Int? = nil, previous: Headset? = nil, cancellation: Progress? = nil, balance: BalanceRequest = .skip) -> Headset {
        var info = Headset()
        guard cancellation?.isCancelled != true else { return info }
        let fd = sonyOpen()
        if fd == -2 { info.issue = .port }
        guard fd >= 0 else { return info }
        defer { close(fd) }
        info.present = true
        func query(_ event: UInt8, _ value: Int = -1) -> [UInt8] {
            guard cancellation?.isCancelled != true else { return [] }
            var bytes = [UInt8](repeating:0,count:256)
            let count = sonyQuery(fd,event,Int32(value),&bytes)
            if count < 0 { info.issue = .usb }
            return Array(bytes.prefix(max(0,Int(count))))
        }
        let b = query(4)
        guard b.count >= 2, b[1] <= 100 else { return info }
        info.battery = Int(b[1])
        info.charging = b[0] == 1
        if balance != .skip {
            if case let .set(value) = balance, (0...100).contains(value) {
                _ = query(34,value)
            }
            let mix = query(34)
            if mix.count == 1, mix[0] <= 100 { info.balance = Int(mix[0]) }
        }
        if let setting { _ = query(129,setting) }
        if let previous, previous.minutes != nil, !previous.firmware.isEmpty, setting == nil {
            info.minutes = previous.minutes
            info.firmware = previous.firmware
        } else {
            info.firmware = query(3).prefix(3).map(String.init).joined(separator:".")
            info.minutes = query(129).first.map(Int.init)
            if let setting, setting != info.minutes { info.issue = .timer }
        }
        return info
    }
}

final class MenuApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    let menu = NSMenu()
    let worker = DispatchQueue(label:"sony.serial")
    var router = Router()
    var info = Headset()
    weak var balanceView: BalanceView?
    var menuOpen = false
    var pendingBalance: Int?
    weak var statusView: StatusView?
    weak var visibleSettings: SettingsPanel?
    var detectReceiver: () -> Int32 = sonyPresent
    var readHeadset: (Int?, Headset?, Progress?, BalanceRequest) -> Headset = Headset.read
    var watcher: USBWatcher?
    var sleeping = false
    var receiverPresent = false
    var request: Progress?
    var pollTimer: Timer?
    var setting: Int?
    var nextRefresh = Date.distantPast
    @MainActor lazy var updates = Updates()
    lazy var settings = SettingsPanel(self)
    var defaults = UserDefaults.standard
    var preference: Language {
        get { Language(rawValue:defaults.string(forKey:"language") ?? "") ?? .system }
        set {
            defaults.set(newValue.rawValue,forKey:"language")
            render()
        }
    }
    var language: Language { preference.resolved() }
    var outputList: () -> [Output] = Audio.outputs
    var returnMode: ReturnMode {
        get {
            guard let data = defaults.data(forKey:"returnMode"),
                  let mode = try? JSONDecoder().decode(ReturnMode.self,from:data) else { return .auto }
            return mode
        }
        set { defaults.set(try? JSONEncoder().encode(newValue),forKey:"returnMode") }
    }
    var enabled: Bool {
        get { !defaults.bool(forKey:"manual") }
        set { defaults.set(!newValue,forKey:"manual") }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        updates.changed = { [weak self] in self?.visibleSettings?.updateVersion() }
        updates.schedule()
        menu.delegate = self
        status.menu = menu
        status.button?.imagePosition = .imageLeading
        render()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self,selector:#selector(willSleep),name:NSWorkspace.willSleepNotification,object:nil)
        center.addObserver(self,selector:#selector(wake),name:NSWorkspace.didWakeNotification,object:nil)
        refresh()
    }
    func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
        request?.cancel()
        request = nil
        pendingBalance = nil
        setting = nil
    }
    @objc func willSleep() {
        sleeping = true
        stopPolling()
    }
    @objc func wake() {
        sleeping = false
        refresh()
    }
    @objc func refresh() {
        guard !sleeping else { return }
        if watcher == nil {
            watcher = USBWatcher { [weak self] in self?.checkReceiver() }
        }
        router.misses = 0
        nextRefresh = .distantPast
        checkReceiver(force:true)
    }
    func checkReceiver(force: Bool = false) {
        guard !sleeping else { return }
        let state = detectReceiver()
        if state == -2 {
            receiverPresent = false
            stopPolling()
            info.issue = .discovery
            render()
            return
        }
        let present = state == 1
        guard force || present != receiverPresent else { return }
        receiverPresent = present
        stopPolling()
        if present {
            nextRefresh = .distantPast
            poll()
        } else {
            router = Router()
            info = Headset()
            if watcher == nil { info.issue = .notifications }
            render()
        }
    }
    func poll() {
        guard !sleeping, receiverPresent, request == nil else { return }
        pollTimer?.invalidate()
        pollTimer = nil
        let token = Progress(totalUnitCount:1)
        request = token
        let started = ProcessInfo.processInfo.systemUptime
        let mix: BalanceRequest = pendingBalance.map(BalanceRequest.set) ?? (menuOpen ? .read : .skip)
        pendingBalance = nil
        let requested = setting
        setting = nil
        let cached = Date() < nextRefresh ? info : nil
        worker.async { [readHeadset] in
            let result = readHeadset(requested,cached,token,mix)
            DispatchQueue.main.async {
                guard self.request === token, !token.isCancelled else { return }
                self.request = nil
                if !result.present && result.issue == nil {
                    self.checkReceiver()
                    if !self.receiverPresent { return }
                }
                if cached == nil && result.battery != nil { self.nextRefresh = Date().addingTimeInterval(60) }
                self.apply(result)
                if self.setting != nil || self.pendingBalance != nil || (self.menuOpen && mix == .skip && result.battery != nil) { self.poll(); return }
                // Measure from request start so a 450 ms timeout counts toward the interval.
                let elapsed = ProcessInfo.processInfo.systemUptime - started
                let delay = max(0.05, self.router.pollInterval - elapsed)
                let timer = Timer(timeInterval:delay, repeats:false) { [weak owner = self] _ in owner?.poll() }
                timer.tolerance = 0.025
                self.pollTimer = timer
                RunLoop.main.add(timer, forMode:.common)
            }
        }
    }
    func apply(_ snapshot: Headset) {
        let live = snapshot.battery != nil
        if snapshot.issue == nil || live {
            if router.linked == nil { router.previous = defaults.string(forKey:"previousOutputUID") }
            let saved = router.previous
            router.update(live, enabled:enabled, mode:returnMode, current:Audio.selected,
                          available:outputList, change:Audio.change)
            if router.previous != saved { defaults.set(router.previous,forKey:"previousOutputUID") }
        }
        if live || router.linked != true || snapshot.issue != nil { info = snapshot }
        render()
    }
    func render() {
        guard let button = status.button else { return }
        let t = language.text
        let linked = info.battery != nil
        let description = linked ? t("INZONE connected","INZONE підключено") : t("INZONE disconnected","INZONE відключено")
        button.image = NSImage(systemSymbolName:"headphones", accessibilityDescription:description)
        button.alphaValue = linked ? 1 : 0.45
        let title = NSMutableAttributedString()
        if let percent = info.battery {
            let level = NSMutableAttributedString(string:" \(percent)%")
            if percent <= 10 {
                level.addAttribute(.foregroundColor, value:NSColor.systemRed,
                                   range:NSRange(location:1, length:level.length-1))
            }
            title.append(level)
            if info.charging, let bolt = NSImage(systemSymbolName:"bolt.fill", accessibilityDescription:t("Charging","Заряджаються")) {
                let attachment = NSTextAttachment()
                attachment.image = bolt
                attachment.bounds = NSRect(x:1, y:-2, width:10, height:13)
                title.append(NSAttributedString(attachment:attachment))
            }
        }
        button.attributedTitle = title
        let charging = info.charging ? " · " + t("Charging","Заряджаються") : ""
        let current = Audio.name(Audio.current())
        button.toolTip = description + charging + " · " + current
        if let statusView, statusView.window != nil {
            statusView.update(info, output:current, language:language)
        }
        if menuOpen, let balanceView {
            balanceView.isHidden = !linked
            if pendingBalance == nil { balanceView.update(linked ? info.balance : nil) }
        }
        visibleSettings?.updateDetails()
    }
    @discardableResult func item(_ text:String,_ action:Selector? = nil,_ symbol:String? = nil,in list:NSMenu? = nil) -> NSMenuItem {
        let entry = NSMenuItem(title:text,action:action,keyEquivalent:"")
        entry.target = self
        if let symbol { entry.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil) }
        (list ?? menu).addItem(entry)
        return entry
    }
    func menuWillOpen(_ menu: NSMenu) {
        menuOpen = true
        if info.battery != nil { poll() }
    }
    func menuDidClose(_ menu: NSMenu) {
        menuOpen = false
    }
    func changeBalance(_ value: Int) {
        guard !sleeping, receiverPresent, info.battery != nil,
              (0...100).contains(value), value % 10 == 0 else { return }
        pendingBalance = value
        poll()
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        let t = language.text
        menu.removeAllItems()
        let header = StatusView(info, output:Audio.name(Audio.current()), language:language)
        statusView = header
        let summary = NSMenuItem()
        summary.view = header
        menu.addItem(summary)
        menu.addItem(.separator())
        if info.battery != nil {
            let balance = BalanceView(language:language)
            balanceView = balance
            balance.update(pendingBalance ?? info.balance)
            balance.onChange = { [weak self] in self?.changeBalance($0) }
            let control = NSMenuItem()
            control.view = balance
            menu.addItem(control)
            menu.addItem(.separator())
            let times = NSMenu()
            for n in [0,1,2,5,15,30,60,180] {
                let opt = item(n == 0 ? t("Never","Ніколи") : "\(n) " + t("min","хв"),#selector(timerChanged(_:)),nil,in:times)
                opt.tag = n
                opt.state = info.minutes == n ? .on : .off
            }
            item(t("Auto Power Off","Автовимкнення"),nil,"timer").submenu = times
        }
        if updates.showInMenu {
            let entry = item(updates.title(language),updates.busy ? nil : #selector(updateApp(_:)),"arrow.down.circle")
            entry.representedObject = updates.action()
        }
        item(t("Settings…","Налаштування…"),#selector(showSettings),"gearshape").keyEquivalent = ","
        item(t("Quit InzoneMenu","Завершити InzoneMenu"),#selector(quit)).keyEquivalent = "q"
    }
    @MainActor @objc func updateApp(_ sender:NSMenuItem) { (sender.representedObject as? () -> Void)?() }
    @objc func showSettings() { settings.show() }
    @objc func timerChanged(_ sender:NSMenuItem) { setting = sender.tag; poll() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if case .installing = updates.state { return .terminateCancel }
        return .terminateNow
    }
    @objc func quit() { NSApp.terminate(nil) }
}

if CommandLine.arguments.contains("--probe") {
    print(Headset.read(), Audio.outputs().map(\.name),Audio.name(Audio.current()))
} else {
    let app = NSApplication.shared
    let delegate = MenuApp()
    app.delegate = delegate
    app.run()
}
