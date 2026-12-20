import IOKit
import Foundation

// Watch serial interfaces, which can appear after the USB device itself.
final class USBWatcher {
    private let port: IONotificationPortRef
    private var iterators: [io_iterator_t] = []
    private let changed: () -> Void

    private static func drain(_ iterator: io_iterator_t) {
        while true {
            let entry = IOIteratorNext(iterator)
            if entry == 0 { break }
            IOObjectRelease(entry)
        }
    }

    init?(_ changed: @escaping () -> Void) {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return nil }
        self.port = port
        self.changed = changed
        let context = Unmanaged.passUnretained(self).toOpaque()
        for event in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(port, event,
                IOServiceMatching("IOSerialBSDClient"), { ptr, iterator in
                    USBWatcher.drain(iterator)
                    guard let ptr else { return }
                    Unmanaged<USBWatcher>.fromOpaque(ptr).takeUnretainedValue().changed()
                }, context, &iterator)
            guard result == KERN_SUCCESS else { return nil }
            iterators.append(iterator)
            Self.drain(iterator)
        }
        IONotificationPortSetDispatchQueue(port, .main)
    }

    deinit {
        for iterator in iterators { IOObjectRelease(iterator) }
        IONotificationPortDestroy(port)
    }
}
