import AppKit
import UserNotifications

enum Feature: UInt8, CaseIterable {
    case model = 2, sidetone = 35, mic = 36, ambient = 65, cycle = 66, startup = 67, led = 130
    var h9Only: Bool { rawValue >= 65 }
    static let cycles: [[UInt8]] = [[1,1,1],[0,1,1],[1,0,1],[1,1,0]]

    func valid(_ bytes: [UInt8]) -> Bool {
        switch self {
        case .model: return !bytes.isEmpty && bytes[0] <= 1
        case .sidetone: return bytes.count == 2 && bytes[0] <= 10
        case .mic: return bytes.count == 3 && bytes[0] <= 1
        case .ambient: return bytes.count == 4 && bytes[0] <= 2 && (1...20).contains(bytes[1]) && bytes[3] <= 1
        case .cycle: return Self.cycles.contains(bytes)
        case .startup: return bytes.count == 1 && bytes[0] <= 3
        case .led: return bytes.count == 1 && bytes[0] <= 1
        }
    }

    func modified(_ bytes: [UInt8], index: Int, value: Int) -> [UInt8]? {
        guard valid(bytes), let n = UInt8(exactly:value) else { return nil }
        var next = bytes
        switch self {
        case .model,.mic: return nil
        case .cycle: return Self.cycles.indices.contains(value) ? Self.cycles[value] : nil
        case .ambient:
            guard index == 0 || ((index == 1 || index == 3) && bytes[0] == 2) else { return nil }
        default: guard index == 0 else { return nil }
        }
        next[index] = n
        return valid(next) ? next : nil
    }
}

struct FeatureChange {
    let feature: Feature
    let index: Int
    let value: Int
}

struct FeatureResult {
    var data: [UInt8]?
    var confirmed = false

    static func perform(_ feature: Feature, _ change: FeatureChange?, _ token: Progress) -> Self {
        guard !token.isCancelled else { return Self() }
        let fd = sonyOpen()
        guard fd >= 0 else { return Self() }
        defer { close(fd) }
        func read() -> [UInt8]? {
            guard !token.isCancelled else { return nil }
            var buf = [UInt8](repeating:0,count:256)
            let n = sonyQuery(fd,feature.rawValue,-1,&buf)
            guard n > 0 else { return nil }
            let bytes = Array(buf.prefix(feature == .model ? 1 : Int(n)))
            return feature.valid(bytes) ? bytes : nil
        }
        guard let current = read() else { return Self() }
        guard let change else { return Self(data:current,confirmed:true) }
        guard !token.isCancelled, change.feature == feature,
              let target = feature.modified(current,index:change.index,value:change.value)
        else { return Self(data:current) }
        if target == current { return Self(data:current,confirmed:true) }
        // Some mode changes report a notification instead of an ACK.
        // Re-read the actual setting before updating any visible controls.
        _ = sonySetFeature(fd,feature.rawValue,target,Int32(target.count))
        return Self(data:target,confirmed:true)
    }
}

final class HeadsetFeatures {
    var values: [Feature:[UInt8]] = [:]
    var failed: Feature?
    var pending = [FeatureChange]()
    var active: FeatureChange?
    var busy: Feature? { active?.feature }

    // Keep the requested position visible until verification completes.
    func display(_ feature: Feature) -> [UInt8]? {
        guard let current = values[feature] else { return nil }
        guard let edit = pending.last(where:{ $0.feature == feature }) ?? active,
              edit.feature == feature else { return current }
        return feature.modified(current,index:edit.index,value:edit.value) ?? current
    }
    var token: Progress?
    var lastRead: [Feature:Date] = [:]
    var model: String? {
        guard let id = values[.model]?.first else { return nil }
        return id == 0 ? "INZONE H9" : "INZONE H7"
    }
    var h9: Bool { values[.model]?.first == 0 }
    var micMuted: Bool? { values[.mic]?.first.map { $0 == 1 } }
    func supports(_ feature: Feature) -> Bool {
        model != nil && (!feature.h9Only || h9)
    }
    func next(menu: Bool, settings: Bool, now: Date = Date()) -> Feature? {
        if model == nil {
            guard let last = lastRead[.model] else { return .model }
            return now.timeIntervalSince(last) >= 5 ? .model : nil
        }
        var list: [Feature] = [.mic,.ambient,.sidetone]
        if settings { list += [.cycle,.startup,.led] }
        return list.filter { f in
            guard supports(f) else { return false }
            guard let date = lastRead[f] else { return true }
            if f == .mic { return now.timeIntervalSince(date) >= (values[f] == nil ? 2 : 0.7) }
            if values[f] == nil { return (menu || settings) && now.timeIntervalSince(date) > 5 }
            if f == .ambient { return (menu || settings) && now.timeIntervalSince(date) >= 0.8 }
            return settings && now.timeIntervalSince(date) >= 12
        }.min { (lastRead[$0] ?? .distantPast) < (lastRead[$1] ?? .distantPast) }
    }
    func reset() {
        token?.cancel()
        token = nil
        values.removeAll()
        lastRead.removeAll()
        pending.removeAll()
        active = nil
        failed = nil
    }
}

extension MenuApp {
    func changeFeature(_ feature: Feature, index: Int = 0, value: Int) {
        guard !sleeping, receiverPresent, info.battery != nil, features.supports(feature),
              let bytes = features.values[feature],
              feature.modified(bytes,index:index,value:value) != nil else { return }
        features.pending.removeAll { $0.feature == feature && $0.index == index }
        features.pending.append(FeatureChange(feature:feature,index:index,value:value))
        features.failed = nil
        pollFeature()
        visibleSettings?.updateDetails()
    }

    // One optional read at a time on the same serial queue as battery and
    // volume. Only mic status needs periodic refresh with both views closed.
    func pollFeature() {
        guard Bundle.main.bundleIdentifier == "local.inzone.menu", !sleeping, receiverPresent,
              info.battery != nil, features.token == nil, pendingVolume == nil, pendingBalance == nil else { return }
        let change = features.pending.first
        guard let feature = change?.feature ?? features.next(menu:menuOpen,settings:visibleSettings?.headsetVisible == true) else { return }
        if change != nil { features.pending.removeFirst(); features.active = change }
        let token = Progress(totalUnitCount:1)
        features.token = token
        let finish: (FeatureResult) -> Void = { [weak self] result in
            CFRunLoopPerformBlock(CFRunLoopGetMain(),CFRunLoopMode.commonModes.rawValue) {
                guard let self, self.features.token === token, !token.isCancelled else { return }
                let f = self.features
                let previous = f.values[feature]
                f.token = nil
                f.active = nil
                f.lastRead[feature] = Date()
                if let bytes = result.data { f.values[feature] = bytes }
                else if feature == .mic { f.values[feature] = nil }
                if change != nil { f.failed = result.confirmed ? nil : feature }
                if feature != .mic || previous != f.values[feature] { self.render() }
                if !f.pending.isEmpty || self.request == nil { self.pollFeature() }
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
        let queue = worker
        queue.async {
            let result = FeatureResult.perform(feature,change,token)
            guard change != nil, result.confirmed else { finish(result); return }
            // The receiver may echo the target before the headset applies it.
            // Leave the queue available for volume and connection checks.
            queue.asyncAfter(deadline:.now()+0.9) {
                let actual = FeatureResult.perform(feature,nil,token)
                finish(FeatureResult(data:actual.data,confirmed:actual.data == result.data))
            }
        }
    }
}

struct BatteryThreshold {
    static func next(_ level: Int, charging: Bool, last: Int) -> Int {
        if charging || level > 20 { return 0 }
        let threshold = level <= 5 ? 5 : level <= 10 ? 10 : 20
        return last == 0 ? threshold : min(last,threshold)
    }
}

final class BatteryAlerts: NSObject, UNUserNotificationCenterDelegate {
    func check(_ info: Headset, defaults: UserDefaults, language: Language) {
        guard let level = info.battery, defaults.bool(forKey:"batteryAlerts"),
              Bundle.main.bundleIdentifier == "local.inzone.menu" else { return }
        let previous = defaults.integer(forKey:"batteryThreshold")
        let next = BatteryThreshold.next(level,charging:info.charging,last:previous)
        guard previous != next else { return }
        defaults.set(next,forKey:"batteryThreshold")
        guard next != 0 else { return }
        let content = UNMutableNotificationContent()
        content.title = language.text("INZONE battery low","Низький заряд INZONE")
        content.body = language.text("Headset battery at \(level)%.","Заряд навушників — \(level)%.")
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.add(UNNotificationRequest(identifier:"headset.low",content:content,trigger:nil))
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner,.list])
    }
}
