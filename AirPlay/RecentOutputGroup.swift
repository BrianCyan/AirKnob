import CryptoKit
import Foundation

/// A single local preference for presentation only. All routing still uses
/// Music's current, verified outputs in their original connected order.
@MainActor final class RecentOutputGroup {
    static let key = "recentAirPlayGroup"
    private let defaults: UserDefaults
    private let salt: UUID
    private var members: Set<Data>
    private var previous: Set<Data>

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let saved = defaults.dictionary(forKey: Self.key),
           let value = saved["salt"] as? String, let salt = UUID(uuidString: value),
           let keys = saved["members"] as? [Data], Set(keys).count >= 2,
           keys.allSatisfy({ $0.count == SHA256.byteCount }) {
            self.salt = salt
            members = Set(keys)
        } else {
            salt = UUID()
            members = []
        }
        previous = members
    }

    // Neither names nor Music IDs are stored verbatim. Names alone collide,
    // and a fresh Music session may reuse an ID for a different receiver.
    private func token(_ output: MusicOutput) -> Data {
        let id = UInt32(truncatingIfNeeded: output.id)
        let name = output.name.precomposedStringWithCanonicalMapping
        let label = "\(salt.uuidString):\(id):\(output.kind):\(name)"
        return Data(SHA256.hash(data: Data(label.utf8)))
    }

    /// Call only with a confirmed snapshot. Removing speakers one at a time
    /// should leave the whole group available the next time the menu opens.
    func remember(_ outputs: [MusicOutput]) {
        let current = Set(outputs.connectedOutputs.map(token))
        defer { previous = current }
        guard current.count >= 2, current != members, !current.isSubset(of: previous) else { return }
        members = current
        defaults.set(["salt": salt.uuidString, "members": Array(members)], forKey: Self.key)
    }

    func ordered(_ outputs: [MusicOutput]) -> [MusicOutput] {
        var recent = [MusicOutput]()
        var remaining = [MusicOutput]()
        for output in outputs where output.available && !output.selected {
            if !members.isEmpty && members.contains(token(output)) { recent.append(output) }
            else { remaining.append(output) }
        }
        return outputs.connectedOutputs + recent + remaining + outputs.filter { !$0.available }
    }
}
