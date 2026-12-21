import AppKit
import ApplicationServices

enum VolumeRequest: Equatable {
    case set(Int)
    case keys(delta: Int, toggle: Bool)

    func target(level: Int, muted: Bool) -> (level: Int, muted: Bool) {
        switch self {
        case .set(let n): return (n, muted)
        case .keys(let delta,let toggle):
            return (min(30,max(0,level + delta)), muted != toggle)
        }
    }

    func adding(_ key: Int) -> VolumeRequest {
        let step = key == 0 ? 1 : key == 1 ? -1 : 0
        switch self {
        case let .keys(delta,toggle): return .keys(delta:min(30,max(-30,delta+step)),toggle:toggle != (key == 7))
        case .set(let n): return key == 7 ? .keys(delta:0,toggle:true) : .set(min(30,max(0,n+step)))
        }
    }
}

// Use actual hardware repeat events. Never synthesize a repeating timer
// that could keep raising the volume after a lost key-up.
struct VolumePress {
    private var pressed: [Int: TimeInterval] = [:]
    private var last: [Int: TimeInterval] = [:]

    mutating func accept(key: Int, down: Bool, repeating: Bool, time: TimeInterval) -> Bool {
        guard down else { pressed[key] = nil; last[key] = nil; return false }
        if repeating {
            guard key != 7, let start = pressed[key], time - start >= 0.25,
                  time - (last[key] ?? start) >= 0.065 else { return false }
        } else {
            if let prior = last[key], time - prior < 0.08 { return false }
            pressed[key] = time
        }
        last[key] = time
        return true
    }
}

// Only system-defined events. No ordinary keystrokes or text input.
final class VolumeKeys {
    private var press = VolumePress()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    var handle: ((Int, Bool) -> Bool)?
    var active: Bool { tap.map { CGEvent.tapIsEnabled(tap:$0) } ?? false }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(),source,.commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        press = VolumePress()
        source = nil
        tap = nil
    }

    deinit { stop() }

    func start() {
        guard !active else { return }
        stop()
        let mask = CGEventMask(1) << NSEvent.EventType.systemDefined.rawValue
        guard let port = CGEvent.tapCreate(tap:.cgSessionEventTap,place:.headInsertEventTap,
            options:.defaultTap,eventsOfInterest:mask,callback:{ _, type, event, context in
                let pass = Unmanaged.passUnretained(event)
                guard let context else { return pass }
                let keys = Unmanaged<VolumeKeys>.fromOpaque(context).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = keys.tap { CGEvent.tapEnable(tap:tap,enable:true) }
                    return pass
                }
                guard let e = NSEvent(cgEvent:event), e.type == .systemDefined, e.subtype.rawValue == 8,
                      !e.modifierFlags.contains(.option) else { return pass }
                let key = (e.data1 >> 16) & 0xffff
                guard key == 0 || key == 1 || key == 7 else { return pass }
                let down = (e.data1 >> 8) & 0xff == 0x0a
                let fire = keys.press.accept(key:key,down:down,repeating:(e.data1 & 1) != 0,time:e.timestamp)
                return keys.handle?(key,fire) == true ? nil : pass
            },userInfo:Unmanaged.passUnretained(self).toOpaque()) else { return }
        tap = port
        source = CFMachPortCreateRunLoopSource(nil,port,0)
        CFRunLoopAddSource(CFRunLoopGetMain(),source,.commonModes)
        CGEvent.tapEnable(tap:port,enable:true)
    }
}

// The classic macOS volume indicator is rendered by Apple's OSDUIHelper.
// Private interface. If unavailable, leave the menu slider as the readout.
@objc private protocol SystemVolumeOSD {
    @objc(showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:)
    func showImage(_ image: Int64, display: UInt32, priority: UInt32, duration: UInt32,
                   level: UInt32, total: UInt32, locked: Bool)
}

struct VolumeIndicator: Equatable {
    let level: UInt32
    let icon: Int64

    init(_ value: Int, muted: Bool) {
        level = muted ? 0 : UInt32(min(30,max(0,value)))
        icon = level == 0 ? 4 : 3
    }
}

final class SystemVolumeDisplay {
    private var connection: NSXPCConnection?
    private var last: VolumeIndicator?

    func show(_ value: Int, muted: Bool, confirmation: Bool) {
        let indicator = VolumeIndicator(value,muted:muted)
        guard !confirmation || indicator != last else { return }
        last = indicator
        if connection == nil {
            let service = NSXPCConnection(machServiceName:"com.apple.OSDUIHelper")
            service.remoteObjectInterface = NSXPCInterface(with:SystemVolumeOSD.self)
            service.invalidationHandler = { [weak self, weak service] in
                DispatchQueue.main.async {
                    if self?.connection === service { self?.connection = nil }
                }
            }
            connection = service
            service.resume()
        }
        guard let service = connection else { return }
        let endpoint = service.remoteObjectProxyWithErrorHandler { [weak service] _ in
            service?.invalidate()
        } as? SystemVolumeOSD
        endpoint?.showImage(indicator.icon,display:CGMainDisplayID(),priority:500,duration:1100,
                            level:indicator.level,total:30,locked:false)
    }

    func reset() {
        last = nil
        connection?.invalidate()
        connection = nil
    }

    deinit { connection?.invalidate() }
}
