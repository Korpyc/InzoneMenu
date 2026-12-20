import AppKit
import ServiceManagement

protocol LoginControl {
    var enabled: Bool { get }
    var needsApproval: Bool { get }
    func setEnabled(_ flag: Bool) throws
}

struct LoginItem: LoginControl {
    let legacyURL: URL

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        legacyURL = home.appendingPathComponent("Library/LaunchAgents/local.inzone.menu.plist")
    }

    // Recognize only the LaunchAgent shipped with earlier releases.
    var legacy: Bool {
        guard let data = try? Data(contentsOf: legacyURL),
              let plist = try? PropertyListSerialization.propertyList(from:data, format:nil) as? [String:Any] else { return false }
        return plist["Label"] as? String == "local.inzone.menu"
            && plist["ProgramArguments"] as? [String] == ["/Applications/InzoneMenu.app/Contents/MacOS/InzoneMenu"]
            && plist["RunAtLoad"] as? Bool == true
    }

    var enabled: Bool { legacy || SMAppService.mainApp.status == .enabled }
    var needsApproval: Bool { !legacy && SMAppService.mainApp.status == .requiresApproval }

    func setEnabled(_ flag: Bool) throws {
        if flag {
            if needsApproval { SMAppService.openSystemSettingsLoginItems() }
            else if !enabled { try SMAppService.mainApp.register() }
        } else {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            // Leave the running process alone. The old job expires at logout.
            if legacy { try FileManager.default.trashItem(at:legacyURL, resultingItemURL:nil) }
        }
    }
}

final class SettingsPanel: NSObject {
    private let window = NSWindow(contentRect:NSRect(x:0,y:0,width:420,height:330),
                                  styleMask:[.titled,.closable], backing:.buffered, defer:false)
    private let languageLabel = NSTextField(labelWithString:"")
    private let picker = NSPopUpButton()
    private let routing = NSButton(checkboxWithTitle:"",target:nil,action:nil)
    private let startup = NSButton(checkboxWithTitle:"",target:nil,action:nil)
    private let refreshButton = NSButton(title:"",target:nil,action:nil)
    private let refreshDescription = NSTextField(wrappingLabelWithString:"")
    private let details = NSTextField(wrappingLabelWithString:"")
    private let hint = NSTextField(wrappingLabelWithString:"")
    private let login: LoginControl
    private unowned let owner: MenuApp

    init(_ owner: MenuApp, login: LoginControl = LoginItem()) {
        self.login = login
        self.owner = owner
        super.init()
        window.isReleasedWhenClosed = false
        window.center()
        picker.target = self
        picker.action = #selector(changeLanguage)
        routing.target = self
        routing.action = #selector(changeRouting)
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
        let stack = NSStackView(views:[row, separator, routing, startup, hint, divider, details, refreshRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        let view = window.contentView!
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo:view.topAnchor,constant:22),
            stack.leadingAnchor.constraint(equalTo:view.leadingAnchor,constant:24),
            stack.trailingAnchor.constraint(equalTo:view.trailingAnchor,constant:-24),
            picker.widthAnchor.constraint(equalToConstant:200),
            separator.widthAnchor.constraint(equalTo:stack.widthAnchor),
            divider.widthAnchor.constraint(equalTo:stack.widthAnchor),
            details.widthAnchor.constraint(equalTo:stack.widthAnchor),
            refreshRow.widthAnchor.constraint(equalTo:stack.widthAnchor),
            hint.widthAnchor.constraint(equalTo:stack.widthAnchor)
        ])
        NotificationCenter.default.addObserver(self,selector:#selector(closed),name:NSWindow.willCloseNotification,object:window)
        NotificationCenter.default.addObserver(self,selector:#selector(update),name:NSWindow.didBecomeKeyNotification,object:window)
    }
    @objc private func closed() { owner.visibleSettings = nil }
    func updateDetails() {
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
        owner.visibleSettings = self
        update()
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
    }
    @objc func update() {
        let t = owner.language.text
        updateDetails()
        window.title = "InzoneMenu — " + t("Settings","Налаштування")
        languageLabel.stringValue = t("Language","Мова")
        picker.removeAllItems()
        picker.addItems(withTitles:[t("System Default","Як у macOS"),"English","Українська"])
        picker.selectItem(at:Language.allCases.firstIndex(of:owner.preference)!)
        routing.title = t("Automatically switch audio for INZONE","Автоматично перемикати звук для INZONE")
        routing.state = owner.enabled ? .on : .off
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
    @objc private func changeLanguage() {
        owner.preference = Language.allCases[picker.indexOfSelectedItem]
        update()
    }
    @objc private func changeRouting() { owner.enabled = routing.state == .on }
    @objc private func changeLogin() {
        do { try login.setEnabled(startup.state == .on) }
        catch { NSAlert(error:error).beginSheetModal(for:window) }
        update()
    }
}
