import AppKit

struct Headset {
    var battery: Int?
    var charging = false
    var firmware = ""
    var minutes: Int?
    var issue: ReceiverIssue?
    var present = false

    static func read(_ setting: Int? = nil, previous: Headset? = nil, cancellation: Progress? = nil) -> Headset {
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
    var detectReceiver: () -> Int32 = sonyPresent
    var readHeadset: (Int?, Headset?, Progress?) -> Headset = Headset.read
    var watcher: USBWatcher?
    var sleeping = false
    var receiverPresent = false
    var request: Progress?
    var pollTimer: Timer?
    var setting: Int?
    var nextRefresh = Date.distantPast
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
    var enabled: Bool {
        get { !defaults.bool(forKey:"manual") }
        set { defaults.set(!newValue,forKey:"manual") }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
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
        let requested = setting
        setting = nil
        let cached = Date() < nextRefresh ? info : nil
        worker.async { [readHeadset] in
            let result = readHeadset(requested,cached,token)
            DispatchQueue.main.async {
                guard self.request === token, !token.isCancelled else { return }
                self.request = nil
                if !result.present && result.issue == nil {
                    self.checkReceiver()
                    if !self.receiverPresent { return }
                }
                if cached == nil && result.battery != nil { self.nextRefresh = Date().addingTimeInterval(60) }
                self.apply(result)
                if self.setting != nil { self.poll(); return }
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
            let id = Audio.current()
            let devices = Audio.outputs()
            let prior = router
            if let target = router.update(live,current:devices[id] ?? "",available:Array(devices.values),enabled:enabled),
               let device = devices.first(where:{$0.value == target})?.key,
               !Audio.change(from:id,to:device), Audio.current() == id {
                router = prior
            }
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
        button.toolTip = info.issue?.message(language) ?? description + charging + " · " + Audio.name(Audio.current())
    }
    @discardableResult func item(_ text:String,_ action:Selector? = nil,_ symbol:String? = nil,in list:NSMenu? = nil) -> NSMenuItem {
        let entry = NSMenuItem(title:text,action:action,keyEquivalent:"")
        entry.target = self
        if let symbol { entry.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil) }
        (list ?? menu).addItem(entry)
        return entry
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        let t = language.text
        menu.removeAllItems()
        menu.addItem(.sectionHeader(title:"SONY INZONE  H9 / H7"))
        if let charge = info.battery {
            item("\(charge)%  ·  " + (info.charging ? t("Charging","Заряджаються") : t("Connected","Підключено")),nil,"headphones")
            item(t("Firmware  ","Прошивка  ") + info.firmware)
            let times = NSMenu()
            for n in [0,1,2,5,15,30,60,180] {
                let opt = item(n == 0 ? t("Never","Ніколи") : "\(n) " + t("min","хв"),#selector(timerChanged(_:)),nil,in:times)
                opt.tag = n
                opt.state = info.minutes == n ? .on : .off
            }
            item(t("Auto Power Off","Автовимкнення"),nil,"timer").submenu = times
        } else {
            item(info.present ? t("Headset not responding","Навушники не відповідають") : t("Connect the receiver in PC mode","Під’єднай приймач у режимі PC"),nil,"headphones")
        }
        if let message = info.issue { item(message.message(language),nil,"exclamationmark.triangle") }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title:t("macOS OUTPUT","ВИХІД macOS")))
        let current = Audio.name(Audio.current())
        item(current,nil,current == msi ? "display" : "speaker.wave.2")
        menu.addItem(.separator())
        item(t("Settings…","Налаштування…"),#selector(showSettings),"gearshape").keyEquivalent = ","
        item(t("Refresh","Оновити"),#selector(refresh),"arrow.clockwise")
        item(t("Quit InzoneMenu","Завершити InzoneMenu"),#selector(quit)).keyEquivalent = "q"
    }
    @objc func showSettings() { settings.show() }
    @objc func timerChanged(_ sender:NSMenuItem) { setting = sender.tag; poll() }
    @objc func quit() { NSApp.terminate(nil) }
}

if CommandLine.arguments.contains("--probe") {
    print(Headset.read(), Audio.outputs(),Audio.name(Audio.current()))
} else {
    let app = NSApplication.shared
    let delegate = MenuApp()
    app.delegate = delegate
    app.run()
}
