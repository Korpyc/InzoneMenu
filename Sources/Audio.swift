import CoreAudio
import Foundation

enum Audio {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static let input = kAudioHardwarePropertyDefaultInputDevice
    static let output = kAudioHardwarePropertyDefaultOutputDevice
    static let alerts = kAudioHardwarePropertyDefaultSystemOutputDevice

    static func address(_ key: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        .init(mSelector:key, mScope:scope, mElement:kAudioObjectPropertyElementMain)
    }
    static func current(_ key: AudioObjectPropertySelector = output) -> AudioObjectID {
        var id: UInt32 = 0, size: UInt32 = 4, a = address(key)
        _ = AudioObjectGetPropertyData(system,&a,0,nil,&size,&id)
        return id
    }
    static func name(_ id: AudioObjectID) -> String { text(id,kAudioObjectPropertyName) }

    private static func text(_ id: AudioObjectID, _ key: AudioObjectPropertySelector) -> String {
        guard id != 0 else { return "" }
        var text: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue:text)), a = address(key)
        guard AudioObjectGetPropertyData(id,&a,0,nil,&size,&text) == noErr else { return "" }
        return text?.takeRetainedValue() as String? ?? ""
    }
    private static func number(_ id: UInt32, _ key: AudioObjectPropertySelector,
                               scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var value: UInt32 = 0, size: UInt32 = 4, a = address(key,scope)
        guard AudioObjectGetPropertyData(id,&a,0,nil,&size,&value) == 0 else { return nil }
        return value
    }

    static func device(_ id: UInt32, scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioDevice? {
        guard id != 0, number(id,kAudioDevicePropertyDeviceIsAlive) == 1,
              number(id,kAudioDevicePropertyDeviceCanBeDefaultDevice,scope:scope) == 1
        else { return nil }
        let uid = text(id,kAudioDevicePropertyDeviceUID)
        let title = name(id)
        guard !uid.isEmpty, !title.isEmpty else { return nil }
        return AudioDevice(uid:uid, name:title, builtIn:number(id,kAudioDevicePropertyTransportType) == kAudioDeviceTransportTypeBuiltIn)
    }

    private static func devices(scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> [(id: UInt32, device: AudioDevice)] {
        var key = address(kAudioHardwarePropertyDevices)
        // A device can disappear between the size and data calls.
        for _ in 0..<2 {
            var bytes: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(system,&key,0,nil,&bytes) == 0,
                  bytes > 0, bytes % 4 == 0 else { return [] }
            var ids = [UInt32](repeating:0,count:Int(bytes)/4)
            guard AudioObjectGetPropertyData(system,&key,0,nil,&bytes,&ids) == 0 else { continue }
            return ids.prefix(Int(bytes)/4).compactMap { id in
                guard let entry = device(id,scope:scope) else { return nil }
                return (id,entry)
            }
        }
        return []
    }

    static func outputs() -> [AudioDevice] { devices().map(\.device) }
    static func selected() -> AudioDevice? { device(current()) }

    static func change(from old: AudioDevice, to target: AudioDevice) -> Bool {
        changeDefault(from:old,to:target,key:output,scope:kAudioDevicePropertyScopeOutput)
    }

    static func inputs() -> [AudioDevice] { devices(scope:kAudioDevicePropertyScopeInput).map(\.device) }
    static func selectedInput() -> AudioDevice? { device(current(input),scope:kAudioDevicePropertyScopeInput) }
    static func changeInput(from old: AudioDevice, to target: AudioDevice) -> Bool {
        changeDefault(from:old,to:target,key:input,scope:kAudioDevicePropertyScopeInput)
    }

    private static func changeDefault(from old: AudioDevice, to target: AudioDevice,
                                      key: AudioObjectPropertySelector, scope: AudioObjectPropertyScope) -> Bool {
        let source = current(key)
        guard old.uid != target.uid, device(source,scope:scope)?.uid == old.uid,
              let match = devices(scope:scope).first(where: { $0.device.uid == target.uid }) else { return false }
        let follow = key == output && current(alerts) == source
        var id = match.id, a = address(key)
        guard device(id,scope:scope)?.uid == target.uid, current(key) == source,
              AudioObjectSetPropertyData(system,&a,0,nil,4,&id) == 0 else { return false }
        if follow && current(alerts) == source && device(id)?.uid == target.uid {
            a = address(alerts)
            _ = AudioObjectSetPropertyData(system,&a,0,nil,4,&id)
        }
        return true
    }
}
