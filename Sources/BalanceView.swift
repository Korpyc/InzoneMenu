import AppKit

final class BalanceSlider: NSSlider {
    var commit: ((Int) -> Void)?
    var trackingMouse = false
    var lastDrag: Int?
    var firstPosition: Int?
    private var delayedClick: Timer?

    var editing: Bool { trackingMouse || delayedClick != nil }

    func cancelClick() {
        delayedClick?.invalidate()
        delayedClick = nil
    }

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        cancelClick()
        if event.clickCount == 2 {
            integerValue = 50
            commit?(50)
            return
        }
        let initial = integerValue
        firstPosition = nil
        lastDrag = nil
        trackingMouse = true
        super.mouseDown(with:event)
        trackingMouse = false
        guard isEnabled else { return }
        if let lastDrag {
            if integerValue != lastDrag { commit?(integerValue) }
            return
        }
        guard integerValue != initial else { return }
        // A double click anywhere on the track must not send the first position.
        let value = integerValue
        let timer = Timer(timeInterval:NSEvent.doubleClickInterval,repeats:false) { [weak self] _ in
            guard let self else { return }
            self.delayedClick = nil
            if self.isEnabled { self.commit?(value) }
        }
        delayedClick = timer
        RunLoop.main.add(timer,forMode:.common)
    }
}

final class BalanceView: NSView {
    let slider = BalanceSlider()
    private let value = NSTextField(labelWithString:"—")
    private let language: Language
    var onChange: ((Int) -> Void)?

    init(language: Language) {
        self.language = language
        super.init(frame:NSRect(x:0,y:0,width:260,height:62))
        let t = language.text
        for (symbol, title, x) in [("gamecontroller.fill",t("Game","Гра"),14),("bubble.left.fill",t("Chat","Чат"),194)] {
            let icon = NSImageView(frame:NSRect(x:x,y:37,width:17,height:17))
            icon.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
            icon.contentTintColor = .secondaryLabelColor
            addSubview(icon)
            let label = NSTextField(labelWithString:title)
            label.frame = NSRect(x:x+20,y:37,width:44,height:17)
            label.font = .systemFont(ofSize:12,weight:.medium)
            addSubview(label)
        }
        value.frame = NSRect(x:80,y:37,width:100,height:17)
        value.alignment = .center
        value.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
        value.textColor = .secondaryLabelColor
        addSubview(value)
        slider.frame = NSRect(x:13,y:6,width:234,height:27)
        slider.minValue = 0
        slider.maxValue = 100
        slider.numberOfTickMarks = 11
        slider.allowsTickMarkValuesOnly = true
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(changed)
        slider.toolTip = t("Double-click to center","Подвійний клік повертає баланс у центр")
        slider.setAccessibilityLabel(t("Game / Chat balance","Баланс гри й чату"))
        slider.setAccessibilityHelp(slider.toolTip)
        slider.commit = { [weak self] position in
            self?.display(position)
            self?.onChange?(position)
        }
        addSubview(slider)
        update(nil)
    }

    required init?(coder: NSCoder) { fatalError("Programmatic view") }

    private func display(_ position: Int) {
        let offset = Double(position - 50)/10
        value.stringValue = position == 50 ? language.text("Center","Центр") :
            String(format:position % 10 == 0 ? "%+.0f" : "%+.1f",offset)
    }

    @objc private func changed() {
        guard slider.isEnabled else { return }
        display(slider.integerValue)
        if slider.trackingMouse {
            if slider.firstPosition == nil { slider.firstPosition = slider.integerValue }
            if NSApp.currentEvent?.type == .leftMouseDragged || slider.firstPosition != slider.integerValue || slider.lastDrag != nil,
               slider.lastDrag != slider.integerValue {
                slider.lastDrag = slider.integerValue
                slider.commit?(slider.integerValue)
            }
        } else {
            slider.cancelClick()
            slider.commit?(slider.integerValue)
        }
    }

    func update(_ position: Int?) {
        guard let position, (0...100).contains(position) else {
            slider.cancelClick()
            slider.isEnabled = false
            slider.integerValue = 50
            value.stringValue = "—"
            return
        }
        guard !slider.editing else { return }
        slider.isEnabled = true
        slider.integerValue = position
        display(position)
    }
}
