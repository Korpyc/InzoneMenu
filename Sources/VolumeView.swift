import AppKit

final class VolumeSlider: NSSlider {
    private(set) var dragging = false
    var lastSent: Int?

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        lastSent = integerValue
        dragging = true
        super.mouseDown(with:event)
        dragging = false
        lastSent = nil
    }
}

final class VolumeView: NSView {
    let slider = VolumeSlider()
    private let value = NSTextField(labelWithString:"—")
    private let icon = NSImageView(frame:NSRect(x:14,y:33,width:18,height:17))
    private let language: Language
    private var muted = false
    var onChange: ((Int) -> Void)?

    init(language: Language) {
        self.language = language
        super.init(frame:NSRect(x:0,y:0,width:260,height:55))
        let title = NSTextField(labelWithString:language.text("Headset volume","Гучність навушників"))
        title.frame = NSRect(x:34,y:33,width:156,height:17)
        title.font = .systemFont(ofSize:12,weight:.medium)
        icon.contentTintColor = .secondaryLabelColor
        value.frame = NSRect(x:189,y:33,width:58,height:17)
        value.alignment = .right
        value.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
        value.textColor = .secondaryLabelColor
        slider.frame = NSRect(x:13,y:6,width:234,height:23)
        slider.minValue = 0
        slider.maxValue = 30
        slider.isContinuous = true
        slider.setAccessibilityLabel(title.stringValue)
        slider.target = self
        slider.action = #selector(changed)
        for view in [icon as NSView,title,value,slider] { addSubview(view) }
        update(nil)
    }

    required init?(coder: NSCoder) { fatalError("Programmatic view") }

    private func display(_ level: Int?) {
        let symbol = muted || level == 0 ? "speaker.slash.fill" :
            "speaker.wave.\(min(3,max(1,((level ?? 1)+9)/10))).fill"
        icon.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
        value.stringValue = level.map { "\(($0 * 100 + 15) / 30)%" } ?? "—"
        slider.toolTip = level.map { "\($0) / 30" + (muted ? language.text(" · Muted"," · Звук вимкнено") : "") }
        slider.setAccessibilityValueDescription(value.stringValue)
    }

    @objc private func changed() {
        guard slider.isEnabled else { return }
        let level = Int(slider.doubleValue.rounded())
        slider.integerValue = level
        display(level)
        if slider.dragging {
            guard slider.lastSent != level else { return }
            slider.lastSent = level
        }
        onChange?(level)
    }

    func update(_ level: Int?, muted: Bool = false) {
        guard let level, (0...30).contains(level) else {
            slider.isEnabled = false
            slider.integerValue = 0
            self.muted = false
            display(nil)
            return
        }
        guard !slider.dragging else { return }
        self.muted = muted
        slider.isEnabled = true
        slider.integerValue = level
        display(level)
    }
}
