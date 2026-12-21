import AppKit

/// A single noninteractive menu header. Native menu actions follow the separator.
final class StatusView: NSView {
    override var isFlipped: Bool { true }
    private let title = NSTextField(labelWithString:"")
    private let mic = NSImageView()
    private let state = NSTextField(labelWithString:"")
    private let indicator = NSImageView()
    private let level = NSTextField(labelWithString:"")
    private let battery = NSImageView()
    private let output = NSTextField(labelWithString:"")
    private let outputIcon = NSImageView()
    private let caption = NSTextField(labelWithString:"")

    init(_ info: Headset, output name: String, language: Language) {
        super.init(frame:NSRect(x:0,y:0,width:260,height:101))
        let headset = NSImageView()
        for (view, rect) in [
            (headset as NSView, NSRect(x:13,y:15,width:23,height:23)),
            (title, NSRect(x:43,y:7,width:170,height:18)),
            (mic,NSRect(x:224,y:7,width:20,height:17)),
            (indicator, NSRect(x:45,y:30,width:8,height:8)),
            (state, NSRect(x:56,y:26,width:115,height:17)),
            (battery, NSRect(x:178,y:25,width:26,height:18)),
            (level, NSRect(x:204,y:26,width:43,height:17)),
            (outputIcon, NSRect(x:13,y:63,width:23,height:23)),
            (output, NSRect(x:43,y:55,width:205,height:18)),
            (caption, NSRect(x:43,y:74,width:205,height:17))
        ] {
            view.frame = rect
            addSubview(view)
        }
        for field in [title,output] {
            field.font = .systemFont(ofSize:13,weight:.semibold)
            field.textColor = .labelColor
            field.lineBreakMode = .byTruncatingTail
        }
        for field in [state,caption] {
            field.font = .systemFont(ofSize:12)
            field.textColor = .secondaryLabelColor
        }
        level.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
        level.alignment = .right
        for icon in [headset,outputIcon,battery,indicator] {
            icon.contentTintColor = .labelColor
            icon.symbolConfiguration = .init(pointSize:icon == indicator ? 8 : 17,weight:icon == indicator ? .bold : .regular)
        }
        headset.image = NSImage(systemSymbolName:"headphones",accessibilityDescription:nil)
        update(info, output:name, language:language)
    }

    required init?(coder: NSCoder) { fatalError("Programmatic view") }

    func update(_ info: Headset, output name: String, language: Language, features: HeadsetFeatures? = nil) {
        let t = language.text
        let linked = info.battery != nil
        title.stringValue = linked ? features?.model ?? "INZONE H9 / H7" : "INZONE H9 / H7"
        mic.isHidden = !linked || features?.micMuted == nil
        if let muted = features?.micMuted {
            mic.toolTip = muted ? t("Microphone muted","Мікрофон вимкнено") : t("Microphone on","Мікрофон увімкнено")
            mic.image = NSImage(systemSymbolName:muted ? "mic.slash.fill" : "mic.fill",accessibilityDescription:mic.toolTip)
            mic.contentTintColor = muted ? .secondaryLabelColor : .systemGreen
        }
        let failed = info.issue != nil
        state.stringValue = failed ? t("Check settings","До налаштувань") :
            linked ? t("Connected","Підключено") : t("Disconnected","Не підключено")
        indicator.image = NSImage(systemSymbolName:linked || failed ? "circle.fill" : "circle",accessibilityDescription:nil)
        indicator.contentTintColor = failed ? .systemRed : linked ? .systemGreen : .secondaryLabelColor
        level.stringValue = info.battery.map { "\($0)%" } ?? ""
        battery.isHidden = !linked
        if let percent = info.battery {
            let step = min(100, ((percent + 12) / 25) * 25)
            let symbol = info.charging ? "battery.100percent.bolt" : "battery.\(step)percent"
            battery.image = NSImage(systemSymbolName:symbol,accessibilityDescription:info.charging ? t("Charging","Заряджаються") : nil)
            battery.contentTintColor = info.charging ? .systemGreen : .labelColor
            level.textColor = percent <= 10 ? .systemRed : .labelColor
        }
        output.stringValue = name == game ? "INZONE Game" : name == chat ? "INZONE Chat" :
            name.isEmpty ? t("No audio output","Немає аудіовиходу") : name
        output.toolTip = name
        let symbol = (name == game || name == chat || name.hasPrefix("WH-")) ? "headphones" : "speaker.wave.2.fill"
        outputIcon.image = NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
        caption.stringValue = t("Current audio output","Поточний аудіовихід")
        setAccessibilityLabel([title.stringValue,state.stringValue,level.stringValue,caption.stringValue,output.stringValue].joined(separator:", "))
    }
}
