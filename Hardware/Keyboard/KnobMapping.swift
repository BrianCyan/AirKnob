import Foundation
import IOKit.hidsystem

// The compatibility mode maps only the event service owned by the selected knob.
final class KnobMapping {
    typealias Entries = [[String: UInt64]]
    enum Outcome: Equatable {
        case applied, missing, ambiguous, conflict, refused, cannotUndo
    }
    static let source = "HIDKeyboardModifierMappingSrc"
    static let destination = "HIDKeyboardModifierMappingDst"
    static let property = "UserKeyMapping" as CFString
    static let entries: Entries = Turn.allCases.map { action in
        let keyUsage: UInt64
        switch action {
        case .left: keyUsage = 0x6D      // F18
        case .press: keyUsage = 0x6E     // F19
        case .right: keyUsage = 0x6F     // F20
        case .previous: keyUsage = 0x6B  // F16
        case .next: keyUsage = 0x6C      // F17
        }
        return [source:0xC00000000 | action.consumerUsage, destination:0x700000000 | keyUsage]
    }
    private let system = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
    private var activeService: UInt64?
    private var inUse: Entries = []
    private var services: [IOHIDServiceClient] {
        IOHIDEventSystemClientCopyServices(system) as? [IOHIDServiceClient] ?? []
    }
    private func targets(for device: KnobDevice, identity: [String: Any]) -> [IOHIDServiceClient] {
        return services.filter { s in
            func get(_ key: String) -> Any? { IOHIDServiceClientCopyProperty(s, key as CFString) }
            let usage = device.adapter.usage
            return get("LocationID") as? Int == device.location
                && KnobDevice.matches(identity, property: get)
                && IOHIDServiceClientConformsTo(s, usage.page, usage.value) != 0
        }
    }
    private func id(_ s: IOHIDServiceClient) -> UInt64? {
        (IOHIDServiceClientGetRegistryID(s) as? NSNumber)?.uint64Value
    }
    private func read(_ s: IOHIDServiceClient) -> Entries? {
        guard let raw = IOHIDServiceClientCopyProperty(s, Self.property) else { return [] }
        return raw as? Entries
    }
    private func write(_ entries: Entries, to s: IOHIDServiceClient) -> Bool {
        IOHIDServiceClientSetProperty(s, Self.property, entries as CFArray)
    }
    static func equal(_ lhs: Entries?, _ rhs: Entries) -> Bool {
        guard let lhs else { return false }
        return lhs.count == rhs.count && rhs.allSatisfy { lhs.contains($0) }
    }
    // Deliberately decline if another tool has a nonempty map for this device.
    func enable(beforeWrite: () -> Bool = {true}) -> Outcome {
        let target: KnobDevice
        switch KnobDevice.scan() {
        case .found(let match): target = match
        case .absent: return disable() ? .missing : .cannotUndo
        case .ambiguous: return disable() ? .ambiguous : .cannotUndo
        case .refused: return disable() ? .refused : .cannotUndo
        }
        guard let identity = target.adapter.serviceIdentity else { return disable() ? .refused : .cannotUndo }
        let all = targets(for: target, identity: identity)
        guard !all.isEmpty else { return disable() ? .missing : .cannotUndo }
        guard all.count == 1, let s = all.first, let key = id(s), target.owns(serviceID: key)
            else { return disable() ? .ambiguous : .cannotUndo }
        if activeService != key, !disable() { return .cannotUndo }
        guard let current = read(s) else { return .conflict }
        if activeService == key && Self.equal(current, inUse) { return .applied }
        guard current.isEmpty else { return .conflict }
        guard beforeWrite() else { return .refused }
        let accepted = write(Self.entries, to: s)
        let after = read(s)
        if Self.equal(after, Self.entries) {
            activeService = key
            inUse = Self.entries
            return .applied
        }
        if accepted && (after == nil || after?.allSatisfy({ Self.entries.contains($0) }) == true) {
            _ = write([], to: s)
            guard read(s) == [] else { return .cannotUndo }
        }
        return .refused
    }
    @discardableResult func disable() -> Bool {
        guard let key = activeService else { return true }
        // Rollback must still work if another knob was just connected.
        guard let s = services.first(where: { id($0) == key }) else { activeService = nil; return true }
        guard let actual = read(s) else { return false }
        if Self.equal(actual,inUse) {
            _ = write([], to:s)
            guard read(s) == [] else { return false }
        }
        activeService = nil
        return true
    }
}
