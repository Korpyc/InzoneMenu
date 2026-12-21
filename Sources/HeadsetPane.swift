import AppKit
import UserNotifications

final class HeadsetPane: NSView {
    override var isFlipped: Bool { true }
    private unowned let owner: MenuApp
    private let title = NSTextField(labelWithString:"")
    private let status = NSTextField(labelWithString:"")
    private let noiseLabel = NSTextField(labelWithString:"")
    private let modes = NSSegmentedControl(labels:["","",""],trackingMode:.selectOne,target:nil,action:nil)
    private let ambientLabel = NSTextField(labelWithString:"")
    private let ambient = VolumeSlider(value:1,minValue:1,maxValue:20,target:nil,action:nil)
    private let ambientNumber = NSTextField(labelWithString:"")
    private let focus = NSButton(checkboxWithTitle:"",target:nil,action:nil)
    private let sidetoneLabel = NSTextField(labelWithString:"")
    private let side = VolumeSlider(value:0,minValue:0,maxValue:10,target:nil,action:nil)
    private let sideNumber = NSTextField(labelWithString:"")
    private let cycleHint = NSTextField(labelWithString:"")
    private let startHint = NSTextField(labelWithString:"")
    private let cycleLabel = NSTextField(labelWithString:"")
    private let cycle = NSPopUpButton()
    private let startLabel = NSTextField(labelWithString:"")
    private let startup = NSPopUpButton()
    private let led = NSButton(checkboxWithTitle:"",target:nil,action:nil)
    private let alerts = NSButton(checkboxWithTitle:"",target:nil,action:nil)
    private let feedback = NSTextField(wrappingLabelWithString:"")
    private var localized: Language?
    private let permissions = NSButton(title:"",target:nil,action:nil)
    private var checking = false
    private var generation = 0
    private var requestError = false
    private var h9Views: [NSView] = []

    init(_ app: MenuApp) {
        owner = app
        super.init(frame:NSRect(x:0,y:0,width:402,height:535))
        func place(_ view: NSView,_ x:Int,_ y:Int,_ w:Int,_ h:Int) {
            view.frame = NSRect(x:x,y:y,width:w,height:h)
            addSubview(view)
        }
        @discardableResult func line(_ y:Int) -> NSBox {
            let box = NSBox()
            box.boxType = .separator
            place(box,0,y,402,1)
            return box
        }
        title.font = .systemFont(ofSize:15,weight:.semibold)
        status.textColor = .secondaryLabelColor
        feedback.font = .systemFont(ofSize:12)
        place(title,0,2,402,21)
        place(status,0,26,402,19)
        line(55)
        place(sidetoneLabel,0,69,350,18)
        place(sideNumber,337,69,65,18)
        place(side,0,91,402,23)
        line(127)
        place(noiseLabel,0,140,402,19)
        place(modes,0,162,402,28)
        modes.segmentDistribution = .fillEqually
        place(ambientLabel,0,203,335,18)
        place(ambientNumber,337,203,65,18)
        place(ambient,0,225,402,23)
        place(focus,0,256,402,20)
        for hint in [cycleHint,startHint] {
            hint.font = .systemFont(ofSize:11)
            hint.textColor = .secondaryLabelColor
        }
        place(cycleLabel,0,285,144,20)
        place(cycle,145,279,257,28)
        place(cycleHint,0,306,402,16)
        place(startLabel,0,331,144,20)
        place(startup,145,325,257,28)
        place(startHint,0,352,402,16)
        place(led,0,375,402,20)
        let bottomLine = line(400)
        place(alerts,0,418,402,22)
        place(feedback,0,450,402,64)
        h9Views = [bottomLine,cycleHint,startHint,noiseLabel,modes,ambientLabel,ambientNumber,ambient,focus,cycleLabel,cycle,startLabel,startup,led]
        for label in [ambientNumber,sideNumber] {
            label.alignment = .right
            label.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
        }
        for slider in [side,ambient] {
            slider.isContinuous = true
            slider.target = self
            slider.action = #selector(moved(_:))
        }
        for control in [modes as NSControl,cycle,startup,focus,led] {
            control.target = self
            control.action = #selector(changed(_:))
        }
        place(permissions,0,492,240,30)
        permissions.target = self
        permissions.action = #selector(openNotifications)
        permissions.isHidden = true
        for picker in [cycle,startup] {
            (picker.cell as? NSPopUpButtonCell)?.altersStateOfSelectedItem = false
            NotificationCenter.default.addObserver(self,selector:#selector(willOpenPicker(_:)),
                name:NSPopUpButton.willPopUpNotification,object:picker)
        }
        alerts.target = self
        alerts.action = #selector(changeAlerts)
    }

    required init?(coder:NSCoder) { fatalError("Programmatic view") }

    private func localize(_ language: Language) {
        let t = language.text
        sidetoneLabel.stringValue = t("Sidetone · Hear your own voice","Sidetone · Чутність власного голосу")
        side.setAccessibilityLabel(sidetoneLabel.stringValue)
        noiseLabel.stringValue = t("Noise control","Керування шумом")
        let labels = [t("Off","Вимкнено"),"ANC",t("Ambient","Прозорість")]
        for i in 0..<3 { modes.setLabel(labels[i],forSegment:i) }
        modes.setAccessibilityLabel(noiseLabel.stringValue)
        ambientLabel.stringValue = t("Ambient sound level","Рівень прозорості")
        ambient.setAccessibilityLabel(ambientLabel.stringValue)
        focus.title = t("Voice Focus · Emphasize nearby voices","Voice Focus · Виділяти голоси навколо")
        cycleLabel.stringValue = t("NC/AMB button","Кнопка NC/AMB")
        cycleHint.stringValue = t("Press NC/AMB on the headset to cycle through these modes.","Кнопка NC/AMB на навушниках перемикає ці режими по колу.")
        cycle.setAccessibilityHelp(cycleHint.stringValue)
        cycle.setAccessibilityLabel(cycleLabel.stringValue)
        cycle.removeAllItems()
        cycle.addItems(withTitles:Feature.cycles.map { flags in
            [1,2,0].filter { flags[$0] == 1 }.map { labels[$0] }.joined(separator:" → ")
        })
        startLabel.stringValue = t("At power on","При ввімкненні")
        startHint.stringValue = t("Applies the next time you turn on the headset.","Цей режим діятиме з наступного ввімкнення навушників.")
        startup.setAccessibilityHelp(startHint.stringValue)
        startup.setAccessibilityLabel(startLabel.stringValue)
        startup.removeAllItems()
        startup.addItems(withTitles:labels + [t("Previous mode","Попередній режим")])
        led.title = t("Auto LED Off","Автоматично вимикати індикатори LED")
        alerts.title = t("Low battery alerts at 20%, 10% and 5%","Сповіщення про заряд на 20%, 10% і 5%")
        permissions.title = t("Notification Settings…","Параметри сповіщень…")
        localized = language
    }

    // AppKit selection and NSMenuItem checkmarks are separate state. Normalize
    // all rows, including when a hardware refresh leaves the index unchanged.
    private func select(_ picker: NSPopUpButton, index: Int) {
        if picker.indexOfSelectedItem != index { picker.selectItem(at:index) }
        for (i,item) in picker.itemArray.enumerated() {
            let state: NSControl.StateValue = i == index ? .on : .off
            if item.state != state { item.state = state }
        }
    }

    @objc private func willOpenPicker(_ note: Notification) {
        guard let picker = note.object as? NSPopUpButton else { return }
        select(picker,index:picker.indexOfSelectedItem)
    }

    func refresh() {
        let f = owner.features
        let t = owner.language.text
        if localized != owner.language { localize(owner.language) }
        let linked = owner.info.battery != nil
        title.stringValue = f.model ?? "INZONE H9 / H7"
        status.stringValue = !linked ? t("Connect your headset to change its settings.","Підключіть навушники, щоб змінити налаштування.") :
            (f.micMuted.map { $0 ? t("Microphone muted","Мікрофон вимкнено") : t("Microphone on","Мікрофон увімкнено") } ?? t("Reading headset…","Отримання даних…"))
        func available(_ feature: Feature) -> Bool {
            linked && f.values[feature] != nil
        }
        func slider(_ control:VolumeSlider, _ number:NSTextField, _ value:UInt8?, _ enabled:Bool) {
            control.isEnabled = enabled
            guard !control.dragging else { return }
            if let value { control.integerValue = Int(value) }
            number.stringValue = value.map { "\($0) / \(Int(control.maxValue))" } ?? "—"
        }
        slider(side,sideNumber,f.display(.sidetone)?.first,available(.sidetone))
        for view in h9Views { view.isHidden = !f.h9 }
        alerts.frame.origin.y = f.h9 ? 418 : 146
        feedback.frame.origin.y = alerts.frame.origin.y + 29
        feedback.frame.size.height = 43
        permissions.frame.origin.y = feedback.frame.maxY + 1
        let data = f.display(.ambient)
        let ambientOn = data?.first == 2
        modes.selectedSegment = data.map { Int($0[0]) } ?? -1
        modes.isEnabled = available(.ambient)
        slider(ambient,ambientNumber,data?[1],ambientOn && available(.ambient))
        focus.state = data?[3] == 1 ? .on : .off
        focus.isEnabled = ambientOn && available(.ambient)
        select(cycle,index:f.display(.cycle).flatMap { Feature.cycles.firstIndex(of:$0) } ?? -1)
        cycle.isEnabled = available(.cycle)
        select(startup,index:f.display(.startup).map { Int($0[0]) } ?? -1)
        startup.isEnabled = available(.startup)
        led.state = f.display(.led)?.first == 1 ? .on : .off
        led.isEnabled = available(.led)
        let blocked = owner.defaults.bool(forKey:"batteryAlertsPending")
        alerts.state = blocked || owner.defaults.bool(forKey:"batteryAlerts") ? .on : .off
        permissions.isHidden = !blocked
        feedback.textColor = .secondaryLabelColor
        if blocked {
            feedback.stringValue = checking
                ? t("Allow notifications in the macOS banner or open Notification Settings below.","Дозвольте сповіщення в банері macOS або відкрийте параметри сповіщень нижче.")
                : requestError
                ? t("The permission request failed. Check Notification Settings.","Помилка запиту дозволу. Перевірте параметри сповіщень.")
                : t("Alerts are paused. Allow notifications for InzoneMenu in System Settings.","Сповіщення призупинено. Дозвольте їх для InzoneMenu в Системних параметрах.")
        } else if f.failed != nil {
            feedback.textColor = .systemOrange
            feedback.stringValue = t("The headset did not confirm the change. Check the connection and try again.","Навушники не підтвердили зміну. Перевірте підключення і повторіть спробу.")
        } else {
            feedback.stringValue = f.h9 && !ambientOn ? t("Select Ambient to adjust its level and Voice Focus.","Увімкніть прозорість, щоб змінити її рівень і Voice Focus.") : ""
        }
    }

    @objc private func moved(_ sender:VolumeSlider) {
        let value = Int(sender.doubleValue.rounded())
        guard !sender.dragging || sender.lastSent != value else { return }
        if sender.dragging { sender.lastSent = value }
        let number = sender === side ? sideNumber : ambientNumber
        number.stringValue = "\(value) / \(Int(sender.maxValue))"
        owner.changeFeature(sender === side ? .sidetone : .ambient,index:sender === side ? 0 : 1,value:value)
    }
    @objc private func changed(_ sender:NSControl) {
        if let picker = sender as? NSPopUpButton { select(picker,index:picker.indexOfSelectedItem) }
        if sender === modes { owner.changeFeature(.ambient,value:modes.selectedSegment) }
        if sender === focus { owner.changeFeature(.ambient,index:3,value:focus.state == .on ? 1 : 0) }
        if sender === cycle { owner.changeFeature(.cycle,value:cycle.indexOfSelectedItem) }
        if sender === startup { owner.changeFeature(.startup,value:startup.indexOfSelectedItem) }
        if sender === led { owner.changeFeature(.led,value:led.state == .on ? 1 : 0) }
    }
    @objc private func openNotifications() {
        if let url = URL(string:"x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=local.inzone.menu"),
           NSWorkspace.shared.open(url) { return }
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
    }

    @objc private func changeAlerts() {
        generation += 1
        requestError = false
        checking = false
        owner.defaults.removeObject(forKey:"batteryThreshold")
        owner.defaults.set(false,forKey:"batteryAlerts")
        owner.defaults.set(alerts.state == .on,forKey:"batteryAlertsPending")
        if alerts.state == .off {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers:["headset.low"])
        } else {
            syncPermission(request:true)
        }
        refresh()
    }

    func syncPermission(request: Bool = false) {
        let defaults = owner.defaults
        guard Bundle.main.bundleIdentifier == "local.inzone.menu",
              defaults.bool(forKey:"batteryAlertsPending") || defaults.bool(forKey:"batteryAlerts") else { return }
        if request { checking = true }
        let revision = generation
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                guard let self, self.generation == revision else { return }
                if request && settings.authorizationStatus == .notDetermined {
                    center.requestAuthorization(options:[.alert]) { [weak self] _,error in
                        DispatchQueue.main.async {
                            guard let self, self.generation == revision else { return }
                            self.checking = false
                            self.requestError = error != nil
                            self.syncPermission()
                        }
                    }
                    return
                }
                if self.checking && settings.authorizationStatus == .notDetermined { return }
                let allowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
                self.checking = false
                defaults.set(allowed,forKey:"batteryAlerts")
                defaults.set(!allowed,forKey:"batteryAlertsPending")
                if allowed {
                    self.owner.alerts.check(self.owner.info,defaults:defaults,language:self.owner.language)
                }
                self.refresh()
            }
        }
    }
}
