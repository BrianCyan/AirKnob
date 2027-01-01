import Foundation
import IOKit
import IOKit.hid
import IOKit.hidsystem

final class KnobInput {
    enum Result: Equatable {
        case live, absent, permission, ambiguous, refused(Int32)
    }
    enum Access: String {
        case allowed, denied, unknown

        init(_ value: IOHIDAccessType) {
            switch value {
            case kIOHIDAccessTypeGranted: self = .allowed
            case kIOHIDAccessTypeDenied: self = .denied
            default: self = .unknown
            }
        }
    }
    static var access: Access { Access(IOHIDCheckAccess(kIOHIDRequestTypeListenEvent)) }
    static var authorized: Bool { access == .allowed }
    static func ask() {
        guard case .found = KnobDevice.scan(), !authorized else { return }
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }
    private let flags = IOOptionBits(kIOHIDOptionsTypeSeizeDevice)
    private var device: IOHIDDevice?
    private var registryID: UInt64?
    private var decoder: (any KnobReportDecoder)?
    private static let capacity = 64
    private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: KnobInput.capacity)
    private var generation: UInt64 = 0
    private var removed = false
    var isLive: Bool { device != nil && !removed }
    /// Physical input before any user-defined action mapping. Learning reuses
    /// this callback and never registers a second listener or receives key codes.
    var perform: ((Turn) -> Void)?

    // Matching is in the registry before opening anything. There is no generic keyboard fallback.
    func update() -> Result {
        let target: KnobDevice
        switch KnobDevice.scan() {
        case .found(let match): target = match
        case .absent: stop(); return .absent
        case .ambiguous: stop(); return .ambiguous
        case .refused(let code): stop(); return .refused(code)
        }
        guard Self.authorized else { stop(); return .permission }
        if !removed, registryID == target.registryID, device != nil { return .live }
        stop()
        guard let d = target.makeInput() else { return .absent }
        // Never switch to a shared listener. Doing so would also change system volume.
        let opened = IOHIDDeviceOpen(d,flags)
        guard opened == kIOReturnSuccess else { return .refused(opened) }
        decoder = target.adapter.makeDecoder()
        device = d
        registryID = target.registryID
        removed = false
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(d,buffer,Self.capacity,{ context, result, _, type, rid, data, count in
            guard let context, result == kIOReturnSuccess, type == kIOHIDReportTypeInput,
                  count > 0, count <= KnobInput.capacity else { return }
            let owner = Unmanaged<KnobInput>.fromOpaque(context).takeUnretainedValue()
            guard !owner.removed, owner.device != nil,
                  let turn = owner.decoder?.decode(id:rid,payload:UnsafeBufferPointer(start:data,count:count))
                  else { return }
            let token = owner.generation
            DispatchQueue.main.async { [weak owner] in
                guard let owner, !owner.removed, owner.generation == token else { return }
                owner.perform?(turn)
            }
        },ctx)
        IOHIDDeviceRegisterRemovalCallback(d,{ context, _, _ in
            guard let context else { return }
            Unmanaged<KnobInput>.fromOpaque(context).takeUnretainedValue().removed = true
        },ctx)
        IOHIDDeviceScheduleWithRunLoop(d,CFRunLoopGetMain(),CFRunLoopMode.commonModes.rawValue)
        return .live
    }
    func stop() {
        generation &+= 1
        removed = true
        decoder = nil
        registryID = nil
        guard let d = device else { return }
        device = nil
        IOHIDDeviceUnscheduleFromRunLoop(d,CFRunLoopGetMain(),CFRunLoopMode.commonModes.rawValue)
        IOHIDDeviceRegisterRemovalCallback(d,nil,nil)
        IOHIDDeviceRegisterInputReportCallback(d,buffer,Self.capacity,nil,nil)
        IOHIDDeviceClose(d,flags)
    }
    deinit {
        stop()
        buffer.deallocate()
    }
}
