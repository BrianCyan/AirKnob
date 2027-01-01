import Foundation

/// The measured Bluetooth Low Energy interface. Its VID/PID also occur on
/// unrelated keyboards and are never sufficient to identify this product.
enum AnticaterMini: KnobAdapter {
    static let name = "ANTICATER MINI"
    static let usage: (page: UInt32, value: UInt32) = (0x0c, 1)
    // The keyboard event service omits the model number on some macOS versions.
    // Its parent HID device must still pass the full identity check.
    private static let identifiers: [String: Any] = [
        "Product": "ANTICATER_MINI", "VendorID": 1452, "ProductID": 556,
        "Transport": "Bluetooth Low Energy"
    ]
    static let serviceIdentity: [String: Any]? = identifiers
    static let identity: [String: Any] = identifiers.merging([
        "Manufacturer": "CXKJ", "ModelNumber": "MINI_KEYBOARD",
        "PrimaryUsagePage": 1, "PrimaryUsage": 2
    ]) { first, _ in first }

    static func makeDecoder() -> any KnobReportDecoder { ConsumerDecoder() }
}

extension Turn {
    var consumerUsage: UInt64 {
        switch self {
        case .left: return 0xEA
        case .press: return 0xCD
        case .right: return 0xE9
        case .previous: return 0xB6
        case .next: return 0xB5
        }
    }
}

/// Report 3 carries one little-endian Consumer Control usage. macOS can
/// include the ID in the buffer as well as the separate ID argument.
struct ConsumerDecoder: KnobReportDecoder {
    private var held: UInt64?

    mutating func decode(id: UInt32, payload: UnsafeBufferPointer<UInt8>) -> Turn? {
        guard id == 3 else { return nil }
        let offset: Int
        switch payload.count {
        case 2: offset = 0
        case 3 where payload[0] == 3: offset = 1
        default: return nil
        }
        let value = UInt64(payload[offset]) | (UInt64(payload[offset + 1]) << 8)
        guard value != 0 else { held = nil; return nil }
        guard held != value, let turn = Turn.allCases.first(where: { $0.consumerUsage == value })
            else { return nil }
        held = value
        return turn
    }
}
