import Foundation
import IOKit

// Observe only the exact registered hardware profiles. Never open an input stream here.
final class KnobConnection {
    private var port: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private var changed: (() -> Void)?

    @discardableResult
    func start(_ changed: @escaping () -> Void) -> Bool {
        stop()
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return false }
        self.port = port
        self.changed = changed
        IONotificationPortSetDispatchQueue(port, .main)
        for model in KnobModel.allCases {
            for event in [kIOFirstMatchNotification, kIOTerminatedNotification] {
                var iterator: io_iterator_t = 0
                let code = IOServiceAddMatchingNotification(port, event, model.matching, { context, iterator in
                    guard let context else { return }
                    let owner = Unmanaged<KnobConnection>.fromOpaque(context).takeUnretainedValue()
                    KnobConnection.drain(iterator)
                    owner.changed?()
                }, Unmanaged.passUnretained(self).toOpaque(), &iterator)
                guard code == KERN_SUCCESS else { stop(); return false }
                iterators.append(iterator)
                Self.drain(iterator) // Arm the notification. Model polls existing devices separately.
            }
        }
        return true
    }

    private static func drain(_ iterator: io_iterator_t) {
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { return }
            IOObjectRelease(service)
        }
    }

    func stop() {
        changed = nil
        if let port { IONotificationPortSetDispatchQueue(port, nil) }
        for iterator in iterators { IOObjectRelease(iterator) }
        iterators.removeAll()
        if let port { IONotificationPortDestroy(port) }
        port = nil
    }

    deinit { stop() }
}
