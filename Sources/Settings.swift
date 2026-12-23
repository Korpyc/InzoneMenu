import AppKit
import CoreAudio
import ServiceManagement

protocol LoginControl {
    var enabled: Bool { get }
    var needsApproval: Bool { get }
    func setEnabled(_ flag: Bool) throws
}

struct LoginItem: LoginControl {
    var enabled: Bool { SMAppService.mainApp.status == .enabled }
    var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    enum Action { case register, unregister, openSettings }

    static func action(enabled: Bool, status: SMAppService.Status) -> Action? {
        switch status {
        case .enabled: return enabled ? nil : .unregister
        case .requiresApproval: return enabled ? .openSettings : nil
        case .notRegistered, .notFound: return enabled ? .register : nil
        @unknown default: return nil
        }
    }

    func setEnabled(_ flag: Bool) throws {
        let service = SMAppService.mainApp
        switch Self.action(enabled:flag,status:service.status) {
        case .register: try service.register()
        case .unregister: try service.unregister()
        case .openSettings: SMAppService.openSystemSettingsLoginItems()
        case nil: break
        }
    }

    var loginStatus: String {
        let state: String
        switch SMAppService.mainApp.status {
        case .enabled: state = "enabled"
        case .requiresApproval: state = "requiresApproval"
        case .notRegistered: state = "notRegistered"
        case .notFound: state = "notFound"
        @unknown default: state = "unknown"
        }
        return "native=\(state)"
    }
}

final class SettingsPanel: NSObject {
    private let window = NSWindow(contentRect:NSRect(x:0,y:0,width:450,height:606),
                                  styleMask:[.titled,.closable], backing:.buffered, defer:false)
    private let languageLabel = NSTextField(labelWithString:"")
    private let picker = NSPopUpButton()
    private let microphone = NSButton(checkboxWithTitle:"",target:nil,action:nil)
    private let routing = NSButton(checkboxWithTitle:"",target:nil,action:nil)
    private let returnLabel = NSTextField(labelWithString:"")
    private let returnPicker = NSPopUpButton()
    private let returnHint = NSTextField(wrappingLabelWithString:"")
    private let inputLabel = NSTextField(labelWithString:"")
    private let inputPicker = NSPopUpButton()
    private let inputHint = NSTextField(wrappingLabelWithString:"")
    private var outputListener: AudioObjectPropertyListenerBlock?
    private let automatic = NSButton(checkboxWithTitle:"",target:nil,action:nil)
    private let versionButton = NSButton(title:"",target:nil,action:nil)
    private let legal = NSButton(title:"",target:nil,action:nil)
    private let versionLabel = NSTextField(wrappingLabelWithString:"")
    private var selectedAction: (() -> Void)?
    private let keys = NSButton(checkboxWithTitle:"",target:nil,action:nil)
    private var permissionTimer: Timer?
    private let keyAccess = NSButton(title:"",target:nil,action:nil)
    private let startup = NSButton(checkboxWithTitle:"",target:nil,action:nil)
    private let refreshButton = NSButton(title:"",target:nil,action:nil)
    private let refreshDescription = NSTextField(wrappingLabelWithString:"")
    private let details = NSTextField(wrappingLabelWithString:"")
    private let hint = NSTextField(wrappingLabelWithString:"")
    private let login: LoginControl
    private let tabs = NSSegmentedControl(labels:["General","Headset"],trackingMode:.selectOne,target:nil,action:nil)
    private let headsetPane: HeadsetPane
    private var general: NSStackView!
    var headsetVisible: Bool { tabs.selectedSegment == 1 }
    private unowned let owner: MenuApp

    init(_ owner: MenuApp, login: LoginControl = LoginItem()) {
        self.login = login
        self.owner = owner
        headsetPane = HeadsetPane(owner)
        super.init()
        window.isReleasedWhenClosed = false
        window.center()
        picker.target = self
        picker.action = #selector(changeLanguage)
        microphone.target = self
        microphone.action = #selector(changeMicrophone)
        routing.target = self
        routing.action = #selector(changeRouting)
        func deviceRow(_ label: NSTextField, _ picker: NSPopUpButton, _ hint: NSTextField, _ id: String) -> NSStackView {
            picker.target = self
            picker.action = #selector(changeReturn(_:))
            picker.identifier = .init(id)
            picker.menu?.autoenablesItems = false
            picker.cell?.lineBreakMode = .byTruncatingMiddle
            picker.setContentCompressionResistancePriority(.defaultLow, for:.horizontal)
            hint.font = .systemFont(ofSize:NSFont.smallSystemFontSize)
            hint.textColor = .secondaryLabelColor
            let row = NSStackView(views:[label,picker])
            row.orientation = .horizontal
            row.spacing = 12
            label.setContentCompressionResistancePriority(.required, for:.horizontal)
            NotificationCenter.default.addObserver(self,selector:#selector(updateOutputs),
                name:NSPopUpButton.willPopUpNotification,object:picker)
            return row
        }
        let outputRow = deviceRow(returnLabel,returnPicker,returnHint,"returnOutput")
        let inputRow = deviceRow(inputLabel,inputPicker,inputHint,"returnInput")
        automatic.target = self
        automatic.action = #selector(changeChecks)
        versionButton.target = self
        versionButton.action = #selector(updateApp)
        versionButton.setContentCompressionResistancePriority(.required, for:.horizontal)
        versionLabel.font = .systemFont(ofSize:NSFont.smallSystemFontSize)
        versionLabel.textColor = .secondaryLabelColor
        legal.target = self
        legal.action = #selector(showLegal)
        legal.controlSize = .small
        let versionRow = NSStackView(views:[versionButton, versionLabel, legal])
        versionRow.spacing = 12
        let line = NSBox()
        line.boxType = .separator
        keys.target = self
        keys.action = #selector(changeKeys)
        keyAccess.target = self
        keyAccess.action = #selector(requestAccess)
        let keyRow = NSStackView(views:[keys,keyAccess])
        keyRow.spacing = 8
        startup.target = self
        startup.action = #selector(changeLogin)
        refreshButton.target = owner
        refreshButton.action = #selector(MenuApp.refresh)
        refreshButton.image = NSImage(systemSymbolName:"arrow.clockwise", accessibilityDescription:nil)
        refreshButton.imagePosition = .imageLeading
        hint.font = .systemFont(ofSize:NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor
        refreshDescription.font = hint.font
        refreshDescription.textColor = .secondaryLabelColor
        refreshButton.setContentCompressionResistancePriority(.required, for:.horizontal)
        let refreshRow = NSStackView(views:[refreshButton, refreshDescription])
        refreshRow.orientation = .horizontal
        refreshRow.alignment = .centerY
        refreshRow.spacing = 12
        let row = NSStackView(views:[languageLabel,picker])
        row.orientation = .horizontal
        row.spacing = 16
        let separator = NSBox()
        separator.boxType = .separator
        let divider = NSBox()
        divider.boxType = .separator
        details.font = .systemFont(ofSize:12)
        let stack = NSStackView(views:[row, separator, routing, outputRow, returnHint, microphone, inputRow, inputHint, keyRow, startup, hint, divider, details, refreshRow, line, automatic, versionRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 11
        stack.translatesAutoresizingMaskIntoConstraints = false
        let view = window.contentView!
        general = stack
        view.addSubview(stack)
        tabs.target = self
        tabs.action = #selector(changeTab)
        tabs.selectedSegment = 0
        tabs.segmentDistribution = .fillEqually
        headsetPane.isHidden = true
        for child in [tabs as NSView,headsetPane] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        NSLayoutConstraint.activate([
            tabs.centerXAnchor.constraint(equalTo:view.centerXAnchor),
            tabs.topAnchor.constraint(equalTo:view.topAnchor,constant:14),
            tabs.widthAnchor.constraint(equalToConstant:260),
            headsetPane.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:24),
            headsetPane.topAnchor.constraint(equalTo:view.topAnchor,constant:60),
            headsetPane.widthAnchor.constraint(equalToConstant:402),
            headsetPane.heightAnchor.constraint(equalToConstant:535),
            stack.topAnchor.constraint(equalTo:view.topAnchor,constant:62),
            stack.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:24),
            stack.trailingAnchor.constraint(equalTo:view.trailingAnchor,constant:-24),
            picker.widthAnchor.constraint(equalToConstant:200),
            outputRow.widthAnchor.constraint(equalTo:stack.widthAnchor),
            inputRow.widthAnchor.constraint(equalTo:stack.widthAnchor),
            inputHint.widthAnchor.constraint(equalTo:stack.widthAnchor),
            returnHint.widthAnchor.constraint(equalTo:stack.widthAnchor),
            separator.widthAnchor.constraint(equalTo:stack.widthAnchor),
            divider.widthAnchor.constraint(equalTo:stack.widthAnchor),
            details.widthAnchor.constraint(equalTo:stack.widthAnchor),
            versionRow.widthAnchor.constraint(equalTo:stack.widthAnchor),
            line.widthAnchor.constraint(equalTo:stack.widthAnchor),
            refreshRow.widthAnchor.constraint(equalTo:stack.widthAnchor),
            hint.widthAnchor.constraint(equalTo:stack.widthAnchor)
        ])
        NotificationCenter.default.addObserver(self,selector:#selector(closed),name:NSWindow.willCloseNotification,object:window)
        NotificationCenter.default.addObserver(self,selector:#selector(update),name:NSWindow.didBecomeKeyNotification,object:window)
    }
    @objc private func closed() {
        owner.visibleSettings = nil
        if let listener = outputListener {
            var key = Audio.address(kAudioHardwarePropertyDevices)
            AudioObjectRemovePropertyListenerBlock(Audio.system,&key,.main,listener)
            outputListener = nil
        }
    }

    @objc func updateOutputs() {
        let t = owner.language.text
        returnLabel.stringValue = t("Return audio to","Повертати звук на")
        inputLabel.stringValue = t("Fallback microphone","Резервний мікрофон")
        returnPicker.setAccessibilityLabel(returnLabel.stringValue)
        inputPicker.setAccessibilityLabel(inputLabel.stringValue)
        populate(returnPicker,returnHint,owner.returnMode,owner.outputList())
        populate(inputPicker,inputHint,owner.inputReturnMode,owner.inputList())
        returnPicker.isEnabled = owner.enabled
        inputPicker.isEnabled = owner.switchMicrophone
    }
    private func populate(_ returnPicker: NSPopUpButton, _ returnHint: NSTextField,
                          _ selected: ReturnMode, _ devices: [AudioDevice]) {
        let input = returnPicker === inputPicker
        let t = owner.language.text
        returnPicker.removeAllItems()
        func add(_ title: String, _ mode: ReturnMode, disabled: Bool = false) {
            let item = NSMenuItem(title:title,action:nil,keyEquivalent:"")
            item.representedObject = mode
            item.isEnabled = !disabled
            item.toolTip = title
            returnPicker.menu?.addItem(item)
            if mode == selected { returnPicker.select(item) }
        }
        add(t("Auto · Previous device","Авто · Попередній пристрій"),.auto)
        add(t("System default",input ? "Системний вхід" : "Системний вихід"),.system)
        let choices = devices.filter(\.canReturn).sorted {
            if $0.name == $1.name { return $0.uid < $1.uid }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        if !choices.isEmpty { returnPicker.menu?.addItem(.separator()) }
        var counts = [String:Int]()
        for device in choices {
            counts[device.name,default:0] += 1
            let index = counts[device.name] ?? 1
            let title = index == 1 ? device.name : "\(device.name) (\(index))"
            let mode = ReturnMode.device(uid:device.uid,name:device.name)
            if case let .device(uid, _) = selected, uid == device.uid {
                add(title,selected)
            } else {
                add(title,mode)
            }
        }
        switch selected {
        case .auto:
            returnHint.stringValue = input ? t("Uses the previous microphone, then the built-in microphone.",
                "Спочатку попередній мікрофон, якщо він недоступний — вбудований.") : t("Returns to the previous output, or built-in audio if it’s unavailable.",
                "Якщо попередній вихід недоступний, звук повернеться на вбудований.")
        case .system:
            returnHint.stringValue = input ? t("macOS chooses the input. It may stay on INZONE Chat.",
                "Вхід вибирає macOS. Може залишитися INZONE Chat.") : t("Leaves the output to macOS. It may stay on INZONE Game while the USB receiver is connected.",
                "Вихід вибирає macOS. З під’єднаним USB-приймачем звук може залишитися на INZONE Game.")
        case let .device(uid,name):
            if !choices.contains(where: { $0.uid == uid }) {
                add(name + t(" (unavailable)"," (недоступний)"),selected,disabled:true)
            }
            returnHint.stringValue = input ? t("If unavailable, uses the previous microphone, then the built-in one.",
                "Якщо недоступний, вибирається попередній мікрофон, потім вбудований.") : t("If unavailable, uses the previous output, then built-in audio.",
                "Якщо пристрій недоступний, спочатку використовується попередній вихід, потім вбудований.")
        }
    }
    @objc private func changeReturn(_ sender: NSPopUpButton) {
        guard let choice = sender.selectedItem?.representedObject as? ReturnMode else { return }
        if sender === inputPicker { owner.inputReturnMode = choice }
        else { owner.returnMode = choice }
        updateOutputs()
    }
    func syncAlerts() { headsetPane.syncPermission() }
    @objc private func changeTab() {
        general.isHidden = headsetVisible
        headsetPane.isHidden = !headsetVisible
        if headsetVisible { headsetPane.refresh(); headsetPane.syncPermission(); owner.pollFeature() }
    }
    func updateDetails() {
        if headsetVisible { headsetPane.refresh() }
        let t = owner.language.text
        let info = owner.info
        let receiver = info.present ? t("USB receiver connected","USB-приймач підключено") :
            t("Connect the USB receiver in PC mode","Під’єднайте USB-приймач у режимі PC")
        var lines = [receiver]
        if !info.firmware.isEmpty { lines.append(t("Firmware ","Прошивка ") + info.firmware) }
        if let issue = info.issue { lines.append(issue.message(owner.language)) }
        let text = lines.joined(separator:"\n")
        if details.stringValue != text { details.stringValue = text }
    }
    func show() {
        if outputListener == nil {
            let listener: AudioObjectPropertyListenerBlock = { [weak self] _,_ in
                guard let self, self.window.isVisible else { return }
                self.updateOutputs()
            }
            var key = Audio.address(kAudioHardwarePropertyDevices)
            if AudioObjectAddPropertyListenerBlock(Audio.system,&key,.main,listener) == 0 {
                outputListener = listener
            }
        }
        owner.visibleSettings = self
        update()
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
    }
    @MainActor @objc private func changeChecks() { owner.updates.automatic = automatic.state == .on }
    @objc private func updateApp() { selectedAction?() }
    @MainActor func updateVersion() {
        let updates = owner.updates
        legal.title = owner.language.text("License…","Ліцензія…")
        automatic.title = owner.language.text("Check daily for updates on GitHub","Щодня перевіряти оновлення на GitHub")
        automatic.state = updates.automatic ? .on : .off
        versionButton.title = updates.title(owner.language)
        versionButton.isEnabled = !updates.busy
        versionLabel.stringValue = updates.detail(owner.language)
        selectedAction = updates.action()
    }
    @objc func update() {
        if headsetVisible { headsetPane.syncPermission() }
        tabs.setLabel(owner.language.text("General","Загальні"),forSegment:0)
        tabs.setLabel(owner.language.text("Headset","Навушники"),forSegment:1)
        MainActor.assumeIsolated { updateVersion() }
        let t = owner.language.text
        updateDetails()
        window.title = "InzoneMenu — " + t("Settings","Налаштування")
        languageLabel.stringValue = t("Language","Мова")
        picker.removeAllItems()
        picker.addItems(withTitles:[t("System Default","Як у macOS"),"English","Українська"])
        picker.selectItem(at:Language.allCases.firstIndex(of:owner.preference)!)
        routing.title = t("Automatically switch audio for INZONE","Автоматично перемикати звук для INZONE")
        microphone.title = t("Automatically switch microphone for INZONE","Автоматично перемикати мікрофон для INZONE")
        microphone.toolTip = t("Use INZONE Chat while connected and apply your fallback choice on disconnect.",
                               "Вибирати INZONE Chat при підключенні й враховувати вибір резервного мікрофона при відключенні.")
        microphone.state = owner.switchMicrophone ? .on : .off
        routing.state = owner.enabled ? .on : .off
        updateOutputs()
        owner.configureKeys()
        keys.title = t("Use volume keys for INZONE","Клавіші гучності для INZONE")
        keys.state = owner.keysEnabled ? .on : .off
        keys.toolTip = t("Only when Game or Chat is the active output.","Лише коли активний вихід Game або Chat.")
        keyAccess.title = t("Accessibility…","Доступ…")
        keyAccess.toolTip = t("Open System Settings and allow InzoneMenu in Accessibility.","Відкрийте Системні параметри й дозвольте InzoneMenu в розділі «Універсальний доступ».")
        keyAccess.isHidden = !owner.keysEnabled || owner.volumeKeys.active
        startup.title = t("Open at login","Запускати при вході в систему")
        startup.state = login.enabled ? .on : .off
        refreshButton.title = t("Refresh","Оновити")
        refreshDescription.stringValue = t(
            "Checks the USB receiver and updates the headset’s connection and battery status.",
            "Перевіряє USB-приймач і оновлює стан підключення та заряд навушників."
        )
        refreshButton.setAccessibilityHelp(refreshDescription.stringValue)
        hint.stringValue = login.needsApproval
            ? t("Allow InzoneMenu in System Settings → Login Items.","Дозвольте InzoneMenu у параметрах macOS → Об’єкти входу.")
            : t("Changes take effect immediately.","Зміни застосовуються одразу.")
    }
    @objc private func changeKeys() {
        owner.keysEnabled = keys.state == .on
        update()
    }
    @objc private func requestAccess() {
        let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        if !NSWorkspace.shared.open(url) {
            let alert = NSAlert()
            alert.messageText = owner.language.text("Open System Settings → Privacy & Security → Accessibility and add InzoneMenu.",
                "Відкрийте Системні параметри → Приватність і безпека → Універсальний доступ і додайте InzoneMenu.")
            alert.beginSheetModal(for:window)
        }
        permissionTimer?.invalidate()
        let deadline = Date().addingTimeInterval(180)
        permissionTimer = Timer.scheduledTimer(withTimeInterval:1,repeats:true) { [weak self] timer in
            guard let self, self.owner.keysEnabled, Date() < deadline else { timer.invalidate(); return }
            guard AXIsProcessTrusted() else { return }
            self.owner.configureKeys()
            if self.owner.volumeKeys.active {
                timer.invalidate()
                self.keyAccess.isHidden = true
            }
        }
    }
    @objc private func changeLanguage() {
        owner.preference = Language.allCases[picker.indexOfSelectedItem]
        update()
    }
    @objc private func showLegal() {
        let t = owner.language.text
        let dialog = NSAlert()
        dialog.messageText = "InzoneMenu · MIT License"
        dialog.informativeText = "Copyright © 2026 Korpyc\n\n" + t(
            "InzoneMenu is an independent project. Sony Corporation does not sponsor, endorse or maintain it. Sony and INZONE are trademarks of their respective owners.",
            "InzoneMenu — незалежний проєкт. Sony Corporation не фінансує, не схвалює та не супроводжує його. Торговельні марки Sony та INZONE належать відповідним власникам.")
        dialog.addButton(withTitle:t("Close","Закрити"))
        dialog.addButton(withTitle:t("MIT License","Ліцензія MIT"))
        dialog.addButton(withTitle:t("Credits","Подяки"))
        dialog.beginSheetModal(for:window) { response in
            let name: String
            switch response {
            case .alertSecondButtonReturn: name = "LICENSE"
            case .alertThirdButtonReturn: name = "THIRD_PARTY_NOTICES.md"
            default: return
            }
            guard let url = Bundle.main.resourceURL?.appendingPathComponent(name) else { return }
            NSWorkspace.shared.open([url],withApplicationAt:URL(fileURLWithPath:"/System/Applications/TextEdit.app"),
                                    configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil)
        }
    }
    @objc private func changeMicrophone() {
        owner.switchMicrophone = microphone.state == .on
        updateOutputs()
    }
    @objc private func changeRouting() {
        owner.enabled = routing.state == .on
        updateOutputs()
    }
    @objc private func changeLogin() {
        do { try login.setEnabled(startup.state == .on) }
        catch { NSAlert(error:error).beginSheetModal(for:window) }
        update()
    }
}
