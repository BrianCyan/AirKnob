import Foundation

enum RecentOutputGroupChecks {
    @MainActor static func run() {
        let suite = "AirKnob.Tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        func row(_ id: Int, _ name: String, on: Bool = false, available: Bool = true,
                 level: Int = 40, kind: String = "kAPH") -> MusicOutput {
            MusicOutput(id: id, name: name, kind: kind, selected: on, active: false,
                        available: available, volume: on ? level : nil)
        }
        let a = row(1, "A", on: true)
        let b = row(2, "B", on: true)
        let c = row(3, "C", on: true)
        let off = [row(1, "A"), row(2, "B"), row(3, "C")]
        let other = row(4, "A")
        let offline = row(5, "Offline", on: true, available: false)
        let mac = row(6, "Mac", on: true, kind: "kAPC")
        let saved = RecentOutputGroup(defaults: defaults)
        saved.remember([a, offline])
        precondition(defaults.object(forKey: RecentOutputGroup.key) == nil)
        saved.remember([a, b, c])
        saved.remember([row(1, "A", on: true, level: 95), b, c])
        saved.remember([a, b])
        saved.remember([a])
        saved.remember([])

        // Simulate a relaunch, with a different current route and a duplicate name.
        let loaded = RecentOutputGroup(defaults: defaults)
        let rows = [mac, offline, other] + off
        precondition(loaded.ordered(rows).map(\.id) == [6, 1, 2, 3, 4, 5])
        let active = [b, mac, offline, other, off[0], off[2]]
        let ordered = loaded.ordered(active)
        precondition(ordered.map(\.id) == [2, 6, 1, 3, 4, 5])
        precondition(ordered.connectedOutputs == active.connectedOutputs)
        precondition(ordered.slot(of: b) == 1 && ordered.slot(of: mac) == 2)
        let changed = [other, row(1, "Renamed"), row(2, "B", kind: "kAPT"), row(3, "C", available: false)]
        precondition(loaded.ordered(changed) == changed)

        // Building a different group replaces the single saved preference.
        loaded.remember([c])
        loaded.remember([b, c])
        precondition(loaded.ordered(rows).map(\.id) == [6, 2, 3, 4, 1, 5])
        let store = defaults.dictionary(forKey: RecentOutputGroup.key)!
        precondition(Set(store.keys) == ["members", "salt"])
        let keys = store["members"] as! [Data]
        precondition(keys.count == 2 && keys.allSatisfy { $0.count == 32 })
        defaults.set(["salt": "bad", "members": keys], forKey: RecentOutputGroup.key)
        precondition(RecentOutputGroup(defaults: defaults).ordered([other] + off) == [other] + off)
        print("OK: recent output grouping, removals, local persistence, duplicate names and unchanged slots")
    }
}
