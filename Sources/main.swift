import AppKit
import CoreAudio

enum BalanceRequest: Equatable {
    case skip, read, set(Int)
}

struct Headset {
    var battery: Int?
    var charging = false
    var firmware = ""
    var minutes: Int?
    var balance: Int?
    var volume: Int?
    var muted = false
    var volumeByte: UInt8?
    var volumeTime: TimeInterval = 0

    mutating func receiveVolume(_ bytes: [UInt8]) {
        guard bytes.count == 3, bytes[0] <= 1, bytes[1] <= 30 else { return }
        volume = Int(bytes[1])
        muted = bytes[0] == 1
        volumeByte = bytes[2]
        volumeTime = ProcessInfo.processInfo.systemUptime
    }
    var issue: ReceiverIssue?
    var present = false

    static func read(_ setting: Int? = nil, previous: Headset? = nil, cancellation: Progress? = nil, balance: BalanceRequest = .skip, volume: VolumeRequest? = nil) -> Headset {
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
        // User commands have priority over periodic status reads. The receiver
        // returns the resulting value in the SET acknowledgement.
        if let volume {
            var bytes: [UInt8]
            if let previous, let n = previous.volume, let extra = previous.volumeByte,
               ProcessInfo.processInfo.systemUptime - previous.volumeTime < 1.5 {
                bytes = [previous.muted ? 1 : 0, UInt8(n), extra]
            } else {
                bytes = query(33)
            }
            guard bytes.count == 3, bytes[0] <= 1, bytes[1] <= 30,
                  cancellation?.isCancelled != true else { return info }
            let goal = volume.target(level:Int(bytes[1]),muted:bytes[0] == 1)
            guard (0...30).contains(goal.level) else { return info }
            bytes[0] = goal.muted ? 1 : 0
            if sonySetVolume(fd,Int32(goal.level),&bytes) != 3 {
                bytes = query(33)
            }
            info.receiveVolume(bytes)
            return info
        }
        if case let .set(value) = balance, (0...100).contains(value) {
            var mix = query(34,value)
            if mix.count != 1 { mix = query(34) }
            if mix.count == 1, mix[0] <= 100 { info.balance = Int(mix[0]) }
            return info
        }
        let b = query(4)
        guard b.count >= 2, b[1] <= 100 else { return info }
        info.battery = Int(b[1])
        info.charging = b[0] == 1
        if balance != .skip || previous?.battery == nil {
            info.receiveVolume(query(33))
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

// Keep the native template symbol so macOS handles menu bar tint and highlights.
final class MicrophoneDot: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    var dotRect: NSRect {
        guard let button = superview as? NSStatusBarButton,
              let image = button.cell?.imageRect(forBounds:button.bounds) else { return .zero }
        let icon = convert(image,from:button)
        return NSRect(x:(icon.maxX - 5).rounded(), y:max(1,convert(button.bounds,from:button).midY - 8).rounded(),width:6,height:6)
    }

    override func draw(_ dirtyRect: NSRect) {
        let circle = NSBezierPath(ovalIn:dotRect)
        NSColor.black.withAlphaComponent(0.70).setStroke()
        circle.lineWidth = 2
        circle.stroke()
        NSColor.systemGreen.setFill()
        circle.fill()
    }
}

final class MenuApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let status = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    private let micDot = MicrophoneDot()
    let menu = NSMenu()
    let worker = DispatchQueue(label:"sony.serial")
    var router = Router()
    var inputRouter = Router(headsetName:chat)
    var selectedInput: () -> AudioDevice? = Audio.selectedInput
    var inputList: () -> [AudioDevice] = Audio.inputs
    var switchInput: (AudioDevice,AudioDevice) -> Bool = Audio.changeInput
    var info = Headset()
    weak var volumeView: VolumeView?
    var pendingVolume: VolumeRequest?
    let volumeKeys = VolumeKeys()
    private let volumeDisplay = SystemVolumeDisplay()
    private var activeVolume: VolumeRequest?
    private var readingStatus = false

    private func previewKeys() {
        guard var level = info.volume, Bundle.main.bundleIdentifier == "local.inzone.menu" else { return }
        var muted = info.muted
        for step in [activeVolume,pendingVolume].compactMap({ $0 }) {
            (level,muted) = step.target(level:level,muted:muted)
        }
        volumeDisplay.show(level,muted:muted,confirmation:activeVolume == nil && pendingVolume == nil)
    }
    var keysEnabled: Bool {
        get { !defaults.bool(forKey:"disableVolumeKeys") }
        set { defaults.set(!newValue,forKey:"disableVolumeKeys"); configureKeys() }
    }
    func configureKeys() {
        guard Bundle.main.bundleIdentifier == "local.inzone.menu" else { return }
        guard keysEnabled else { volumeKeys.stop(); return }
        volumeKeys.handle = { [weak self] key, down in
            guard let self, !self.sleeping, self.receiverPresent, self.info.battery != nil else { return false }
            return self.handleVolumeKey(key,down:down,output:Audio.name(Audio.current()))
        }
        volumeKeys.start()
    }
    func handleVolumeKey(_ key: Int, down: Bool, output: String) -> Bool {
        guard keysEnabled, !sleeping, receiverPresent, info.battery != nil,
              output == game || output == chat, [0,1,7].contains(key) else { return false }
        if down {
            pendingVolume = (pendingVolume ?? .keys(delta:0,toggle:false)).adding(key)
            previewKeys()
            poll()
        }
        return true
    }
    weak var balanceView: BalanceView?
    var menuOpen = false
    var pendingBalance: Int?
    weak var statusView: StatusView?
    let features = HeadsetFeatures()
    let alerts = BatteryAlerts()
    private var trackingNoise = false
    private var readMix: Bool { menuOpen && !trackingNoise }
    private weak var noiseItem: NSMenuItem?
    private var headsetItems: [NSMenuItem] = []
    private weak var timerMenu: NSMenu?
    weak var visibleSettings: SettingsPanel?
    var detectReceiver: () -> Int32 = sonyPresent
    var readHeadset: (Int?, Headset?, Progress?, BalanceRequest, VolumeRequest?) -> Headset = Headset.read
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
    var outputList: () -> [AudioDevice] = Audio.outputs
    private func savedMode(_ key: String) -> ReturnMode {
        guard let data = defaults.data(forKey:key),
              let mode = try? JSONDecoder().decode(ReturnMode.self,from:data) else { return .auto }
        return mode
    }
    var returnMode: ReturnMode {
        get { savedMode("returnMode") }
        set { defaults.set(try? JSONEncoder().encode(newValue),forKey:"returnMode") }
    }
    var inputReturnMode: ReturnMode {
        get { savedMode("inputReturnMode") }
        set { defaults.set(try? JSONEncoder().encode(newValue),forKey:"inputReturnMode") }
    }
    var enabled: Bool {
        get { !defaults.bool(forKey:"manual") }
        set {
            // Inherit the existing routing preference once, then keep the controls independent.
            if defaults.object(forKey:"switchMicrophone") == nil {
                defaults.set(enabled,forKey:"switchMicrophone")
            }
            defaults.set(!newValue,forKey:"manual")
        }
    }
    var switchMicrophone: Bool {
        get { (defaults.object(forKey:"switchMicrophone") as? Bool) ?? enabled }
        set {
            defaults.set(newValue,forKey:"switchMicrophone")
            if !newValue {
                defaults.removeObject(forKey:"previousInputUID")
                inputRouter.previous = nil
            }
            if newValue && info.battery != nil {
                inputRouter = Router(headsetName:chat)
                routeInput(true)
            }
        }
    }

    func routeInput(_ live: Bool) {
        if inputRouter.linked == nil {
            inputRouter.previous = defaults.string(forKey:"previousInputUID")
            // A saved UID belongs to an existing session. A user may have
            // selected another mic before restarting InzoneMenu.
            if live && inputRouter.previous != nil { inputRouter.linked = true }
        }
        let saved = inputRouter.previous
        // Only restore a microphone this app actually switched away from.
        inputRouter.update(live,enabled:switchMicrophone && (live || saved != nil),mode:inputReturnMode,
                           current:selectedInput,available:inputList,change:switchInput)
        if inputRouter.linked == false && inputRouter.settled { inputRouter.previous = nil }
        if inputRouter.previous != saved { defaults.set(inputRouter.previous,forKey:"previousInputUID") }
    }

    private var followsOutput = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        updates.changed = { [weak self] in self?.visibleSettings?.updateVersion() }
        updates.schedule()
        if defaults.bool(forKey:"batteryAlertsPending") || defaults.bool(forKey:"batteryAlerts") { settings.syncAlerts() }
        configureKeys()
        menu.delegate = self
        status.menu = menu
        status.button?.imagePosition = .imageLeading
        // Keep the tooltip current even with no USB receiver or status polls.
        var key = Audio.address(Audio.output)
        followsOutput = AudioObjectAddPropertyListenerBlock(Audio.system,&key,.main) { [weak self] _,_ in
            self?.render()
        } == noErr
        render()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self,selector:#selector(willSleep),name:NSWorkspace.willSleepNotification,object:nil)
        center.addObserver(self,selector:#selector(wake),name:NSWorkspace.didWakeNotification,object:nil)
        refresh()
    }
    func stopPolling() {
        features.reset()
        pollTimer?.invalidate()
        pollTimer = nil
        request?.cancel()
        request = nil
        readingStatus = false
        activeVolume = nil
        volumeDisplay.reset()
        pendingBalance = nil
        pendingVolume = nil
        setting = nil
    }
    @objc func willSleep() {
        sleeping = true
        stopPolling()
    }
    @objc func wake() {
        sleeping = false
        configureKeys()
        refresh()
    }
    @objc func refresh() {
        guard !sleeping else { return }
        if watcher == nil {
            watcher = USBWatcher { [weak self] in self?.checkReceiver() }
        }
        router.misses = 0
        inputRouter.misses = 0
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
            inputRouter = Router(headsetName:chat)
            defaults.removeObject(forKey:"previousInputUID")
            info = Headset()
            if watcher == nil { info.issue = .notifications }
            render()
        }
    }
    func poll() {
        guard !sleeping, receiverPresent else { return }
        let control = pendingVolume != nil || pendingBalance != nil
        if control && readingStatus {
            // Finish only the packet already on the wire.
            request?.cancel()
            request = nil
        }
        guard request == nil else { return }
        pollTimer?.invalidate()
        pollTimer = nil
        let token = Progress(totalUnitCount:1)
        request = token
        let started = ProcessInfo.processInfo.systemUptime
        let volume = pendingVolume
        activeVolume = volume
        pendingVolume = nil
        let mix: BalanceRequest
        if volume == nil, let value = pendingBalance {
            mix = .set(value)
            pendingBalance = nil
        } else { mix = readMix && !control ? .read : .skip }
        let requested = control ? nil : setting
        if !control { setting = nil }
        readingStatus = !control && requested == nil
        let cached = control || Date() < nextRefresh ? info : nil
        worker.async { [readHeadset] in
            let result = readHeadset(requested,cached,token,mix,volume)
            // Keep USB completions moving during AppKit's nested slider tracking loop.
            CFRunLoopPerformBlock(CFRunLoopGetMain(),CFRunLoopMode.commonModes.rawValue) {
                guard self.request === token, !token.isCancelled else { return }
                self.request = nil
                self.readingStatus = false
                self.activeVolume = nil
                if control {
                    if volume != nil {
                        if let level = result.volume {
                            self.info.volume = level
                            self.info.muted = result.muted
                            self.info.volumeByte = result.volumeByte
                            self.info.volumeTime = result.volumeTime
                            if case .keys = volume { self.previewKeys() }
                        } else {
                            self.info.volumeTime = 0
                            self.pendingVolume = nil
                            self.volumeDisplay.reset()
                        }
                    } else if let balance = result.balance { self.info.balance = balance }
                    self.render()
                } else {
                    if !result.present && result.issue == nil {
                        self.checkReceiver()
                        if !self.receiverPresent { return }
                    }
                    if cached == nil && result.battery != nil { self.nextRefresh = Date().addingTimeInterval(60) }
                    self.apply(result)
                }
                if self.setting != nil || self.pendingBalance != nil || self.pendingVolume != nil ||
                    (!control && self.readMix && mix == .skip && result.battery != nil) { self.poll(); return }
                self.pollFeature()
                // Measure from request start so a 450 ms timeout counts toward the interval.
                let elapsed = ProcessInfo.processInfo.systemUptime - started
                let delay = max(0.05, self.router.pollInterval - elapsed)
                let timer = Timer(timeInterval:delay, repeats:false) { [weak owner = self] _ in owner?.poll() }
                timer.tolerance = 0.025
                self.pollTimer = timer
                RunLoop.main.add(timer, forMode:.common)
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
    }
    func apply(_ snapshot: Headset) {
        let live = snapshot.battery != nil
        if snapshot.issue == nil || live {
            if inputRouter.needsUpdate(live) { routeInput(live) }
            if router.needsUpdate(live) {
                if router.linked == nil { router.previous = defaults.string(forKey:"previousOutputUID") }
                let saved = router.previous
                router.update(live, enabled:enabled, mode:returnMode, current:Audio.selected,
                              available:outputList, change:Audio.change)
                if router.previous != saved { defaults.set(router.previous,forKey:"previousOutputUID") }
            }
        }
        let batteryChanged = info.battery != snapshot.battery || info.charging != snapshot.charging
        if live {
            var next = snapshot
            if next.volume == nil {
                next.volume = info.volume
                next.muted = info.muted
                next.volumeTime = info.volumeTime
                next.volumeByte = info.volumeByte
            }
            if next.balance == nil { next.balance = info.balance }
            info = next
            if batteryChanged { alerts.check(info,defaults:defaults,language:language) }
        } else if router.linked != true || snapshot.issue != nil {
            if info.battery != nil { features.reset() }
            info = snapshot
        }
        // Mic changes render on feature completion. Keep open controls live,
        // and fall back to polling the tooltip if CoreAudio registration failed.
        guard batteryChanged || menuOpen || visibleSettings != nil || !followsOutput else { return }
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
        let muted = linked ? features.micMuted : nil
        let microphone = muted.map { $0 ? t("Microphone muted","Мікрофон вимкнено") : t("Microphone on","Мікрофон увімкнено") }
        if micDot.superview == nil {
            micDot.frame = button.bounds
            micDot.autoresizingMask = [.width,.height]
            button.addSubview(micDot)
        }
        micDot.isHidden = muted != false
        button.toolTip = [description + charging,microphone,current].compactMap { $0 }.joined(separator:" · ")
        button.setAccessibilityLabel([description,microphone].compactMap { $0 }.joined(separator:", "))
        if menuOpen {
            statusView?.update(info, output:current, language:language, features:features)
            updateHeadsetItems()
        }
        if menuOpen, let volumeView {
            if pendingVolume == nil { volumeView.update(linked ? info.volume : nil, muted:info.muted) }
        }
        if menuOpen, let balanceView {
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
    private func updateHeadsetItems() {
        let hidden = info.battery == nil
        for entry in headsetItems where entry.isHidden != hidden { entry.isHidden = hidden }
        noiseItem?.isHidden = hidden || !features.h9
        let mode = features.display(.ambient)?.first
        if let entry = noiseItem {
            let t = language.text
            let choices = [t("Off","Вимкнено"),"ANC",t("Ambient","Прозорість")]
            let label = t("Noise Control","Керування шумом")
            let title = mode.map { label + " · " + choices[Int($0)] } ?? label
            if entry.title != title { entry.title = title }
        }
        for option in noiseItem?.submenu?.items ?? [] {
            option.state = mode == UInt8(option.tag) ? .on : .off
            option.isEnabled = mode != nil
        }
        for entry in timerMenu?.items ?? [] {
            let state: NSControl.StateValue = entry.tag == info.minutes ? .on : .off
            if entry.state != state { entry.state = state }
        }
    }
    func menuWillOpen(_ menu: NSMenu) {
        menuOpen = true
        trackingNoise = false
        refreshNoise()
        poll()
    }
    private func refreshNoise() {
        guard features.h9 else { return }
        features.prioritizeNoise = true
        pollFeature()
    }

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        guard menu === self.menu, menuOpen else { return }
        let highlighted = item != nil && item === noiseItem
        guard highlighted != trackingNoise else { return }
        trackingNoise = highlighted
        // The current mix stays visible while the user inspects the noise modes.
        if highlighted { refreshNoise() }
    }

    func menuDidClose(_ menu: NSMenu) {
        trackingNoise = false
        features.prioritizeNoise = false
        menuOpen = false
    }
    func changeVolume(_ value: Int) {
        guard !sleeping, receiverPresent, info.battery != nil, info.volume != nil,
              (0...30).contains(value) else { return }
        pendingVolume = .set(value)
        poll()
    }
    func changeBalance(_ value: Int) {
        guard !sleeping, receiverPresent, info.battery != nil,
              (0...100).contains(value), value % 10 == 0 else { return }
        pendingBalance = value
        poll()
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        let t = language.text
        headsetItems.removeAll()
        menu.removeAllItems()
        let header = StatusView(info, output:Audio.name(Audio.current()), language:language)
        header.update(info,output:Audio.name(Audio.current()),language:language,features:features)
        statusView = header
        let summary = NSMenuItem()
        summary.view = header
        menu.addItem(summary)
        menu.addItem(.separator())
        // Keep the menu structure stable throughout AppKit tracking, even
        // when the headset connects after the menu was opened.
        let start = menu.numberOfItems
        let volume = VolumeView(language:language)
        volumeView = volume
        volume.update(info.volume,muted:info.muted)
        volume.onChange = { [weak self] in self?.changeVolume($0) }
        let volumeItem = NSMenuItem()
        volumeItem.view = volume
        menu.addItem(volumeItem)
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
        }
        item(t("Auto Power Off","Автовимкнення"),nil,"timer").submenu = times
        timerMenu = times
        headsetItems = Array(menu.items.dropFirst(start))
        let noise = NSMenu()
        noise.autoenablesItems = false
        let modes = [t("Off","Вимкнено"),t("Noise cancelling","Шумозаглушення"),t("Ambient sound","Прозорість")]
        for (index,title) in modes.enumerated() {
            item(title,#selector(selectNoise(_:)),nil,in:noise).tag = index
        }
        noiseItem = item(t("Noise Control","Керування шумом"),nil,"waveform")
        noiseItem?.submenu = noise
        updateHeadsetItems()
        if updates.showInMenu {
            let entry = item(updates.title(language),updates.busy ? nil : #selector(updateApp(_:)),"arrow.down.circle")
            entry.representedObject = updates.action()
        }
        item(t("Settings…","Налаштування…"),#selector(showSettings),"gearshape").keyEquivalent = ","
        item(t("Quit InzoneMenu","Завершити InzoneMenu"),#selector(quit)).keyEquivalent = "q"
    }
    @MainActor @objc func updateApp(_ sender:NSMenuItem) { (sender.representedObject as? () -> Void)?() }
    @objc func selectNoise(_ sender:NSMenuItem) { changeFeature(.ambient,value:sender.tag) }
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
} else if CommandLine.arguments.contains("--login-status") {
    print(LoginItem().loginStatus)
} else {
    let app = NSApplication.shared
    let delegate = MenuApp()
    app.delegate = delegate
    app.run()
}
