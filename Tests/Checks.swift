import Foundation

@main struct Checks {
    @MainActor static func main() async throws {
        DeviceChecks.run()
        ShortcutChecks.run()
        PreferenceChecks.run()
        try AirPlayChecks.run()
        RecentOutputGroupChecks.run()
        try await OutputEditChecks.run()
        try KnobGestureChecks.run()
        try await VolumeChecks.run()
        let all = Turn.allCases
        precondition(Set(all.map { $0.key.1 }).count == 5)
        precondition(MusicCommand.from(.press, step: 3, pressPlays: false) == .mute)
        precondition(MusicCommand.from(.press, step: 3, pressPlays: true) == .playPause)
        precondition(Set(all.map { $0.functionKey.1 }).count == 5)
        precondition(all.map { $0.functionKey.0 } == ["F18", "F19", "F20", "F16", "F17"])
        let map = KnobMapping.entries
        let captured: [UInt64] = [0xEA,0xE9,0xE9,0xCD,0xB6,0xB5]
        let expected: [Turn] = [.left,.right,.right,.press,.previous,.next]
        precondition(map.count == 5)
        precondition(map.compactMap { $0[KnobMapping.source] } == [0xC000000EA, 0xC000000CD, 0xC000000E9, 0xC000000B6, 0xC000000B5])
        precondition(map.compactMap { $0[KnobMapping.destination] } == [0x70000006D, 0x70000006E, 0x70000006F, 0x70000006B, 0x70000006C])
        precondition(KnobMapping.equal(Array(map.reversed()), map))
        precondition(!KnobMapping.equal([], map) && !KnobMapping.equal(nil, map))
        var duplicate = map
        duplicate[1] = map[0]
        precondition(!KnobMapping.equal(duplicate, map))
        let hotkeys=Shortcuts()
        var output: [Turn] = []
        hotkeys.perform = {output.append($0)}
        for usage in captured {
            let key = Turn.allCases.first { $0.consumerUsage == usage }!
            hotkeys.receive(key,down:true)
            hotkeys.receive(key,down:true) // same down event cannot trigger twice
            hotkeys.receive(key,down:false)
        }
        precondition(output == expected)
        var decoder = ConsumerDecoder()
        func feed(_ id: UInt32, _ payload: [UInt8]) -> Turn? {
            payload.withUnsafeBufferPointer { decoder.decode(id: id, payload: $0) }
        }
        // Replay measured HID events using both supported framing styles.
        for prefix: [UInt8] in [[],[3]] {
            var raw: [Turn] = []
            for usage in captured {
                let packet = prefix + [UInt8(usage),0]
                if let t=feed(3,packet) {raw.append(t)}
                precondition(feed(3,packet) == nil)
                precondition(feed(3,prefix + [0,0]) == nil)
            }
            precondition(raw == expected)
        }
        for bad in [[UInt8](),[0xea],[2,0xea,0],[0xea,1],[0xe2,0],[0x6f,0],[0,0,0,0]] {
            precondition(feed(3,bad) == nil)
        }
        precondition(feed(1,[0xea,0]) == nil && feed(2,[0xea,0]) == nil)
        print("OK: exclusive mode packet replay, unknown usage filtering and release handling")
        let commands = output.map { MusicCommand.from($0,step:3,pressPlays:true) }
        precondition(commands == [.change(-3),.change(3),.change(3),.playPause,.previous,.next])
        precondition(commands.suffix(3).map { $0.instructions } == ["playpause","previous track","next track"])
        hotkeys.receive(.left,down:true)
        hotkeys.stop()
        hotkeys.receive(.left,down:true)
        precondition(output.count == expected.count+2)
        print("OK: 5 measured usages, 6 captured actions, release/reset handling, Apple Music routing")
        var cases = 0
        for step in 1...10 {
            for (turn, delta) in [(Turn.left, -step), (.right, step)] {
                let command = MusicCommand.from(turn, step: step, pressPlays: false)
                precondition(command == .change(delta))
                // Run just the arithmetic from the app's script. No Apple events are sent to Music.
                let script = NSAppleScript(source: """
                    set vs to {}
                    repeat with i from 0 to 100
                        set v to i as integer
                        \(MusicCommand.adjust(delta))
                        set end of vs to v
                    end repeat
                    return vs
                    """)!
                var error: NSDictionary?
                let vs = script.executeAndReturnError(&error)
                if let error { fatalError("Arithmetic script error: \(error)") }
                for v in 0...100 {
                    precondition(Int(vs.atIndex(v+1)!.int32Value) == max(0, min(100,v+delta)))
                    cases += 1
                }
            }
        }
        print("OK: \(cases) volume checks and both press modes")
        precondition(MusicCommand.setVolume(-5).instructions == "set sound volume to 0")
        precondition(MusicCommand.setVolume(110).instructions == "set sound volume to 100")
        let a = MusicOutput(id: 1, name: "Room", kind: "kAPH", selected: true,
                            active: false, available: true, volume: 30)
        let b = MusicOutput(id: 2, name: "Room", kind: "kAPX", selected: true,
                            active: true, available: true, volume: 60)
        let absent = MusicOutput(id: 3, name: "TV", kind: "kAPT", selected: true,
                                 active: false, available: false, volume: nil)
        precondition(a.canToggle(in: [a,b]) && b.canToggle(in: [a,b]))
        precondition(!a.canToggle(in: [a]) && !a.canToggle(in: [a,absent]))
        let off = MusicOutput(id: 4, name: "Room", kind: "kAPH", selected: false,
                              active: false, available: true, volume: 10)
        let fixed = MusicOutput(id: 5, name: "TV", kind: "kAPT", selected: true,
                                active: true, available: true, volume: nil)
        let devices = [a, b, absent, off, fixed]
        let cache = PanelOutputCache()
        let start = ContinuousClock.now
        precondition(cache.recent(pid: 1).isEmpty)
        cache.remember(devices, pid: 1, now: start)
        precondition(cache.recent(pid: 1, now: start.advanced(by: .seconds(119))) == devices)
        precondition(cache.recent(pid: 1, now: start.advanced(by: .seconds(120))).isEmpty)
        cache.remember(devices, pid: 1)
        precondition(cache.recent(pid: 2).isEmpty && cache.recent(pid: 1).isEmpty)
        cache.remember(devices, pid: 2)
        precondition(cache.recent(pid: nil).isEmpty)
        cache.remember([a], pid: 2)
        cache.remember([], pid: 2)
        precondition(cache.recent(pid: 2).isEmpty)
        precondition(devices.filter(\.canMatchVolume) == [a, b])
        for target in [0, 30, 44, 100] {
            var writes: [Int: Int] = [:]
            try AirPlay.applyLevel(target, to: devices, read: { devices }, write: {
                precondition(writes.updateValue($1, forKey: $0) == nil)
            })
            precondition(writes == (target == 30 ? [2: 30] : [1: target, 2: target]))
        }
        // One rejection must not prevent the other speaker from being updated.
        var attempted = [Int]()
        try AirPlay.applyLevel(52, to: devices, read: { devices }, write: { id, level in
            attempted.append(id)
            if id == 1 { throw AirPlay.Failure(message: "拒绝写入") }
            precondition(level == 52)
        })
        precondition(attempted == [1, 2])
        var reads = 0
        let dropped = MusicOutput(id: 2, name: "Room", kind: "kAPX", selected: false,
                                  active: false, available: true, volume: 60)
        try AirPlay.applyLevel(71, to: [a,b], read: {
            reads += 1
            return reads == 1 ? [a, b] : [a, dropped]
        }, write: { id, level in precondition(id == 1 && level == 71) })
        precondition(reads == 2)
        try AirPlay.applyLevel(15, to: [a,b], read: { [] }, write: { _, _ in fatalError("Stale device") })
        precondition(AirPlay.matched([a,off], with: [a,off], level: 30))
        precondition(!AirPlay.matched([a,b], with: [a,dropped], level: 30))
        precondition(AirPlay.matched([a], with: [a], level: 31))
        precondition(!AirPlay.matched([a], with: [a], level: 32))
        precondition(!AirPlay.matched([a,absent], with: [a,absent], level: 30))
        precondition(!AirPlay.matched([], with: [], level: 30))
        print("OK: master volume match, selected devices, unavailable, fixed, changed selection, partial failure and rounding")
        func speaker(_ id: Int, _ level: Int) -> MusicOutput {
            MusicOutput(id: id, name: "Room", kind: "kAPH", selected: true, active: true,
                        available: true, volume: level)
        }
        // Real Music behavior: master 32, speakers 25/31. Writing 32 would raise
        // the group to 33. A repeat click must have nothing left to write.
        for (master, left, right, expected) in [(32,25,31,31), (32,31,31,31), (45,43,43,43),
                                                (45,43,44,44), (41,31,40,40), (100,0,99,99),
                                                (0,0,0,0), (1,0,1,1)] {
            var group = [speaker(1, left), speaker(2, right), off, absent, fixed]
            var writes = 0
            for click in 0..<10 {
                let goal = try AirPlay.matchTarget(master: master, selected: group)
                precondition(goal == expected)
                let adjustable = group.filter(\.canMatchVolume)
                if !AirPlay.matched(adjustable, with: group, level: goal) {
                    try AirPlay.applyLevel(goal, to: adjustable, read: { group }, write: { id, level in
                        precondition(click == 0 && id == 1 && level <= right && level <= master)
                        group[0] = speaker(1, level)
                        writes += 1
                    })
                }
            }
            precondition(writes == (right - left > 1 || (left == 0 && right == 1) ? 1 : 0))
        }
        print("OK: 80 repeated sync attempts, stable group ceiling and no gain creep")
        let commandsToCheck: [MusicCommand] = [.read, .change(-3), .change(3), .setVolume(48), .mute, .playPause, .previous, .next]
        let full = Song(title: "曲目", artist: "歌手", album: "专辑", identifier: "")
        let noArtist = Song(title: "曲目", artist: "", album: "专辑", identifier: "")
        precondition(full.lines == ["曲目", "歌手", "专辑"])
        precondition(noArtist.lines == ["曲目", "专辑"] && noArtist.help == "曲目\n专辑")
        precondition(Song(title: "", artist: "", album: "", identifier: "").lines == [tr("Now Playing", "正在播放")])
        precondition(NowPlaying.thumbnail(Data()) == nil)
        precondition(NowPlaying.thumbnail(Data([1, 2, 3])) == nil)
        precondition(!NowPlaying.script(withArtwork: false).contains("artwork 1"))
        precondition(NowPlaying.flag(nil) == nil && NowPlaying.flag(.null()) == nil)
        precondition(NowPlaying.flag(.init(string: "false")) == nil)
        for badID in ["", "0", "0000000000000000", "ABC\n", "1\" & \"A", "0123456789ABCDEF0"] {
            precondition(NowPlaying.Action.favorite(badID, true).script == nil)
        }
        var controls = [String]()
        for value in [true, false] {
            precondition(NowPlaying.flag(.init(boolean: value)) == value)
            let favorite = NowPlaying.Action.favorite("0123456789ABCDEF", value).script!
            precondition(favorite.contains("if (get persistent ID of t) is not \"0123456789ABCDEF\" then return missing value"))
            controls += [favorite, NowPlaying.Action.shuffle(value).script!]
        }
        let scripts = commandsToCheck.flatMap { [$0.script, $0.script(includeTrack: true)] }
            + [NowPlaying.script(withArtwork: false), NowPlaying.script(withArtwork: true)]
            + [MusicCommand.change(-3).turnScript, MusicCommand.change(3).turnScript]
            + controls
        precondition(!MusicCommand.change(3).turnScript.contains("current track"))
        for source in scripts {
            // No script may route a command to the frontmost player or System Events.
            let targets = source.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.hasPrefix("tell ") }
            precondition(targets == ["tell application id \"com.apple.Music\""])
            var error: NSDictionary?
            guard NSAppleScript(source: source)?.compileAndReturnError(&error) == true else {
                print("Music command compile error: \(String(describing: error))")
                exit(1)
            }
        }
        print("OK: output selection safeguards and \(scripts.count) Music scripts compiled without executing them")
        let sync = AirPlaySync { _ in [a, b] }
        var delivered = [Int]()
        for index in 0..<50 {
            sync.request(12, volumeChanged: true) { result in
                precondition((try? result.get().compactMap(\.volume)) == [30, 60])
                delivered.append(index)
            }
        }
        try await Task.sleep(for: .milliseconds(500))
        precondition(delivered == [49, 49])
        let slow = AirPlaySync { _ in
            Thread.sleep(forTimeInterval: 0.08)
            return [a]
        }
        slow.request(12, volumeChanged: true) { _ in fatalError("Stale read reached a closed panel") }
        try await Task.sleep(for: .milliseconds(10))
        slow.cancel()
        try await Task.sleep(for: .milliseconds(300))
        print("OK: coalesced burst, per-device values, final read and cancellation")
    }
}
