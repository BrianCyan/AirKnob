import Foundation
import IOKit
import IOKit.hid

/// An adapter owns the wire format. A decoder lives for one open HID session.
protocol KnobReportDecoder {
    mutating func decode(id: UInt32, payload: UnsafeBufferPointer<UInt8>) -> Turn?
}

protocol KnobAdapter {
    static var name: String { get }
    static var identity: [String: Any] { get }
    static var usage: (page: UInt32, value: UInt32) { get }
    static func makeDecoder() -> any KnobReportDecoder
    // Optional support for mapping the five standard Consumer Control usages.
    static var serviceIdentity: [String: Any]? { get }
}

extension KnobAdapter {
    static var serviceIdentity: [String: Any]? { nil }
}

/// These IDs are persisted on disk. Keep them stable when changing display names.
enum KnobModel: String, CaseIterable {
    case anticaterMini = "anticater-mini"

    var adapter: any KnobAdapter.Type {
        switch self {
        case .anticaterMini: return AnticaterMini.self
        }
    }

    var matching: CFDictionary {
        ["IOProviderClass": "IOHIDDevice", "IOPropertyMatch": adapter.identity] as CFDictionary
    }
}

/// An explicit, local selection survives reconnection. A registry ID, by contrast,
/// is only valid for one connection and protects the picker from stale selections.
struct KnobBinding: Hashable {
    let model: KnobModel
    let location: Int

    init?(model: KnobModel, location: Int) {
        guard location > 0, UInt32(exactly: location) != nil else { return nil }
        self.model = model
        self.location = location
    }

    static func locationValue(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number as? Int
    }

    init?(stored: Any?) {
        // Earlier releases stored the sole supported model's location as an integer.
        if let location = Self.locationValue(stored) {
            self.init(model: .anticaterMini, location: location)
            return
        }
        guard let record = stored as? [String: Any], let key = record["model"] as? String,
              let model = KnobModel(rawValue: key), let location = Self.locationValue(record["location"])
            else { return nil }
        self.init(model: model, location: location)
    }

    var record: [String: Any] { ["model": model.rawValue, "location": location] }
    var displayName: String { model.adapter.name + String(format: " · 0x%08X", UInt32(location)) }
}

struct KnobDevice: Identifiable, Hashable {
    private static let bindingKey = "boundKnobLocation"
    private static var bound: KnobBinding? {
        KnobBinding(stored: UserDefaults.standard.object(forKey: bindingKey))
    }
    static var boundLocation: Int? { bound?.location }
    static var boundDeviceName: String? { bound?.displayName }

    let binding: KnobBinding
    let registryID: UInt64
    var id: UInt64 { registryID }
    var location: Int { binding.location }
    var adapter: any KnobAdapter.Type { binding.model.adapter }
    var name: String { adapter.name }
    var displayName: String { binding.displayName }

    static func matches(_ identity: [String: Any], property: (String) -> Any?) -> Bool {
        !identity.isEmpty && identity.allSatisfy { key, value in
            (property(key) as? NSObject)?.isEqual(value) == true
        }
    }

    init?(model: KnobModel, registryID: UInt64, property: (String) -> Any?) {
        let adapter = model.adapter
        guard registryID != 0, Self.matches(adapter.identity, property: property),
              let location = KnobBinding.locationValue(property("LocationID")),
              let binding = KnobBinding(model: model, location: location),
              let usages = property("DeviceUsagePairs") as? [[String: Int]],
              usages.contains(where: {
                  $0["DeviceUsagePage"] == Int(adapter.usage.page) &&
                  $0["DeviceUsage"] == Int(adapter.usage.value)
              }) else { return nil }
        self.binding = binding
        self.registryID = registryID
    }

    /// Public picker data contains only exact matches with unique locations.
    /// Discovery reads the IORegistry without opening an IOHIDDevice.
    static func candidates() -> [KnobDevice] {
        let list = discover()
        return list.status == KERN_SUCCESS ? selectable(list.devices) : []
    }

    static func selectable(_ devices: [KnobDevice]) -> [KnobDevice] {
        Dictionary(grouping: devices, by: \.location).values
            .compactMap { $0.count == 1 ? $0.first : nil }
            .sorted { $0.location < $1.location }
    }

    /// Call only for a deliberate picker action, after stopping the previous mode.
    @discardableResult static func bind(_ candidate: KnobDevice) -> Bool {
        guard candidates().contains(candidate) else { return false }
        UserDefaults.standard.set(candidate.binding.record, forKey: bindingKey)
        return bound == candidate.binding
    }

    static func forget() {
        UserDefaults.standard.removeObject(forKey: bindingKey)
    }

    enum Scan: Equatable {
        case found(KnobDevice), absent, ambiguous, refused(Int32)
    }

    static func resolve(_ devices: [KnobDevice], bound: KnobBinding?) -> Scan {
        guard let bound else { return .absent }
        let matches = devices.filter { $0.location == bound.location }
        guard let target = matches.first else { return .absent }
        guard matches.count == 1, target.binding == bound else { return .ambiguous }
        return .found(target)
    }

    static func scan() -> Scan {
        guard let bound else { return .absent }
        let list = discover()
        guard list.status == KERN_SUCCESS else { return .refused(list.status) }
        return resolve(list.devices, bound: bound)
    }

    private static func discover() -> (devices: [KnobDevice], status: Int32) {
        var devices: [KnobDevice] = []
        for model in KnobModel.allCases {
            var iterator: io_iterator_t = 0
            let code = IOServiceGetMatchingServices(kIOMainPortDefault, model.matching, &iterator)
            guard code == KERN_SUCCESS else { return ([], code) }
            defer { IOObjectRelease(iterator) }
            while true {
                let entry = IOIteratorNext(iterator)
                guard entry != 0 else { break }
                defer { IOObjectRelease(entry) }
                var id: UInt64 = 0
                guard IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS else { continue }
                let device = KnobDevice(model: model, registryID: id) { key in
                    IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
                }
                if let device { devices.append(device) }
            }
        }
        return (devices, KERN_SUCCESS)
    }

    func makeInput() -> IOHIDDevice? {
        guard Self.bound == binding else { return nil }
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(registryID))
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let device = IOHIDDeviceCreate(kCFAllocatorDefault, entry),
              IOHIDDeviceConformsTo(device, adapter.usage.page, adapter.usage.value),
              IOHIDDeviceGetProperty(device, "LocationID" as CFString) as? Int == location,
              Self.matches(adapter.identity, property: { IOHIDDeviceGetProperty(device, $0 as CFString) })
              else { return nil }
        return device
    }

    // The mapping service must belong to this exact physical device, even if a
    // second service advertises the same VID, PID and public product name.
    func owns(serviceID: UInt64) -> Bool {
        var current = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(serviceID))
        guard current != 0 else { return false }
        defer { IOObjectRelease(current) }
        while true {
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(current, &id) == KERN_SUCCESS else { return false }
            if id == registryID { return true }
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent) == KERN_SUCCESS else { return false }
            IOObjectRelease(current)
            current = parent
        }
    }
}
