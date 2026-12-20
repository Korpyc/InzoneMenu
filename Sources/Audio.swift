import CoreAudio
import Foundation

enum Audio {
    static let system = AudioObjectID(kAudioObjectSystemObject)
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
    static func name(_ id: AudioObjectID) -> String {
        var text: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout.size(ofValue:text)), a = address(kAudioObjectPropertyName)
        guard AudioObjectGetPropertyData(id,&a,0,nil,&size,&text) == noErr else { return "" }
        return text?.takeRetainedValue() as String? ?? ""
    }
    static func outputs() -> [AudioObjectID:String] {
        var a = address(kAudioHardwarePropertyDevices), bytes: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system,&a,0,nil,&bytes) == 0, bytes > 0 else { return [:] }
        var ids = [UInt32](repeating:0,count:Int(bytes)/4)
        guard AudioObjectGetPropertyData(system,&a,0,nil,&bytes,&ids) == 0 else { return [:] }
        var result = [UInt32:String]()
        for id in ids {
            var streams = address(kAudioDevicePropertyStreams,kAudioDevicePropertyScopeOutput)
            if AudioObjectGetPropertyDataSize(id,&streams,0,nil,&bytes) == 0 && bytes > 0 { result[id] = name(id) }
        }
        return result
    }
    static func change(from old: UInt32, to target: UInt32) -> Bool {
        let follow = current(alerts) == old
        var id = target, a = address(output)
        guard current() == old, AudioObjectSetPropertyData(system,&a,0,nil,4,&id) == 0 else { return false }
        if follow && current(alerts) == old {
            a = address(alerts)
            _ = AudioObjectSetPropertyData(system,&a,0,nil,4,&id)
        }
        return true
    }
}
