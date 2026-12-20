import Foundation

enum Language: String, CaseIterable {
    case system, en, uk

    func resolved(_ preferred: [String] = Locale.preferredLanguages) -> Language {
        guard self == .system else { return self }
        for tag in preferred {
            let code = tag.lowercased().prefix { $0 != "-" && $0 != "_" }
            if code == "uk" { return .uk }
            if code == "en" { return .en }
        }
        return .en
    }

    func text(_ english: String, _ ukrainian: String) -> String {
        self == .uk ? ukrainian : english
    }
}

enum ReceiverIssue {
    case port, usb, timer, discovery, notifications

    func message(_ language: Language) -> String {
        switch self {
        case .port: return language.text("Receiver port unavailable", "Порт приймача недоступний")
        case .usb: return language.text("USB error", "Помилка USB")
        case .timer: return language.text("Timer setting not confirmed", "Таймер не підтверджено")
        case .discovery: return language.text("Unable to check USB devices", "Не вдалося перевірити USB")
        case .notifications: return language.text("USB notifications unavailable. Open Settings and click Refresh.", "USB-сповіщення недоступні. Натисніть «Оновити» в налаштуваннях.")
        }
    }
}
