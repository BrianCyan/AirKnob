import Foundation

/// Synthetic fixtures only. No registry, user defaults or live peripherals.
enum DeviceChecks {
    private static let profile: [String: Any] = [
        "Product": "ANTICATER_MINI", "Manufacturer": "CXKJ", "ModelNumber": "MINI_KEYBOARD",
        "VendorID": 1452, "ProductID": 556, "Transport": "Bluetooth Low Energy",
        "PrimaryUsagePage": 1, "PrimaryUsage": 2, "LocationID": 0x21,
        "DeviceUsagePairs": [
            ["DeviceUsagePage": 1, "DeviceUsage": 2],
            ["DeviceUsagePage": 12, "DeviceUsage": 1]
        ]
    ]

    private static func fixture(_ registryID: UInt64, changing key: String = "LocationID",
                                to value: Any? = 0x21) -> KnobDevice? {
        var properties = profile
        properties[key] = value
        return KnobDevice(model: .anticaterMini, registryID: registryID) { properties[$0] }
    }

    static func run() {
        let first = fixture(10)!
        let other = fixture(11, to: 0x22)!
        let repeated = fixture(12)!
        precondition(first.name == "ANTICATER MINI" && first.displayName != other.displayName)
        precondition(first.binding.displayName == first.displayName)
        precondition(KnobBinding(stored: first.binding.record) == first.binding)
        precondition(KnobBinding(stored: first.location) == first.binding)
        precondition(KnobBinding(stored: ["model": "unsupported", "location": 0x21]) == nil)
        precondition(KnobBinding(stored: ["model": "anticater-mini"]) == nil)
        precondition(KnobBinding(stored: nil) == nil)
        precondition(fixture(0) == nil)
        for invalid: Any? in [nil, 0, -1, Int.max, NSNumber(value: true), "33", 33.5] {
            precondition(fixture(10, to: invalid) == nil)
            precondition(KnobBinding(stored: invalid) == nil)
        }
        for key in profile.keys {
            precondition(fixture(10, changing: key, to: nil) == nil)
        }
        precondition(fixture(10, changing: "Product", to: "Keyboard") == nil)
        precondition(fixture(10, changing: "Manufacturer", to: "Unrelated") == nil)
        precondition(fixture(10, changing: "Transport", to: "USB") == nil)
        precondition(fixture(10, changing: "PrimaryUsage", to: 6) == nil)
        precondition(fixture(10, changing: "DeviceUsagePairs", to: [
            ["DeviceUsagePage": 1, "DeviceUsage": 1],
            ["DeviceUsagePage": 12, "DeviceUsage": 2]
        ]) == nil)
        precondition(!KnobDevice.matches([:]) { _ in nil })
        precondition(KnobDevice.selectable([other, first]) == [first, other])
        precondition(KnobDevice.selectable([other, first, repeated]) == [other])
        precondition(KnobDevice.resolve([first], bound: nil) == .absent)
        precondition(KnobDevice.resolve([first, other], bound: nil) == .absent)
        precondition(KnobDevice.resolve([], bound: first.binding) == .absent)
        precondition(KnobDevice.resolve([other], bound: first.binding) == .absent)
        precondition(KnobDevice.resolve([first, other], bound: other.binding) == .found(other))
        precondition(KnobDevice.resolve([first, repeated], bound: first.binding) == .ambiguous)
        precondition(KnobDevice.resolve([first, other, repeated], bound: other.binding) == .found(other))
        // A stale popup selection cannot bind a new connection. An existing
        // deliberate binding can resume at the same location after reconnect.
        precondition(!KnobDevice.selectable([repeated]).contains(first))
        precondition(KnobDevice.resolve([repeated], bound: first.binding) == .found(repeated))
        print("OK: exact HID identity, explicit selection, collisions, reconnection and legacy bindings")

        var session = first.adapter.makeDecoder()
        func signal(_ bytes: [UInt8], id: UInt32 = 3) -> Turn? {
            bytes.withUnsafeBufferPointer { session.decode(id: id, payload: $0) }
        }
        let cases: [(UInt8, Turn)] = [(0xea, .left), (0xe9, .right), (0xcd, .press),
                                      (0xb6, .previous), (0xb5, .next)]
        for (byte, turn) in cases {
            precondition(turn.consumerUsage == UInt64(byte))
            precondition(signal([byte, 0]) == turn)
            precondition(signal([0, 0], id: 2) == nil)
            precondition(signal([3, byte, 0]) == nil)
            precondition(signal([3, 0, 0]) == nil)
            precondition(signal([3, byte, 0]) == turn)
            precondition(signal([0, 0]) == nil)
        }
        precondition(signal([0xcd, 0]) == .press)
        session = repeated.adapter.makeDecoder()
        precondition(signal([0xcd, 0]) == .press)
        print("OK: adapter dispatch, physical gestures, report framing and session isolation")
    }
}
