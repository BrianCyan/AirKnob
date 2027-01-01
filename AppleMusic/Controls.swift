import AppKit
import Carbon.HIToolbox

struct MusicReading: Equatable {
    let message: String
    var volume: Int?
    var muted = false
    var playing = false
    var nowPlaying = ""
}

enum MusicCommand: Equatable {
    case read, change(Int), setVolume(Int), mute, playPause, previous, next

    static func from(_ action: Turn, step: Int, pressPlays: Bool) -> Self {
        switch action {
        case .left: return .change(-step)
        case .right: return .change(step)
        case .press: return pressPlays ? .playPause : .mute
        case .previous: return .previous
        case .next: return .next
        }
    }

    var instructions: String {
        switch self {
        case .read: return ""
        case .mute: return "set mute to not (get mute)"
        case .playPause: return "playpause"
        case .previous: return "previous track"
        case .next: return "next track"
        case let .setVolume(value): return "set sound volume to \(min(100, max(0, value)))"
        case let .change(delta):
            return """
            set v to (get sound volume)
            \(Self.adjust(delta))
            set sound volume to v
            """
        }
    }
    static func adjust(_ delta: Int) -> String {
        """
        set v to v + (\(delta))
        if v > 100 then set v to 100
        if v < 0 then set v to 0
        """
    }
    var script: String { script(includeTrack: false) }
    func script(includeTrack: Bool) -> String {
        let track = includeTrack ? """
            if isPlayingNow then
                try
                    set itemNow to current track
                    set titleNow to name of itemNow
                    set artistNow to artist of itemNow
                end try
                if titleNow is missing value then set titleNow to ""
                if artistNow is missing value then set artistNow to ""
            end if
            """ : ""
        return """
        with timeout of 3 seconds
            tell application id "com.apple.Music"
                \(instructions)
                set isPlayingNow to (player state is playing)
                set titleNow to ""
                set artistNow to ""
                \(track)
                return {(get sound volume), (get mute), isPlayingNow, titleNow, artistNow}
            end tell
        end timeout
        """
    }

    private static let volumeReader = NSAppleScript(source: MusicCommand.read.script)
    private static let trackReader = NSAppleScript(source: MusicCommand.read.script(includeTrack: true))
    // Rotations only change volume. Keep the two scripts for the current step
    // and let the playback observer refresh title, artist and player state.
    private static var turnReaders: [Int: NSAppleScript] = [:]
    var turnScript: String {
        """
        with timeout of 3 seconds
            tell application id "com.apple.Music"
                \(instructions)
                return {(get sound volume), (get mute)}
            end tell
        end timeout
        """
    }

    private func turnReader(_ delta: Int) -> NSAppleScript? {
        if let reader = Self.turnReaders[delta] { return reader }
        if Self.turnReaders.count >= 2 { Self.turnReaders.removeAll(keepingCapacity: true) }
        let reader = NSAppleScript(source: turnScript)
        Self.turnReaders[delta] = reader
        return reader
    }

    static var runningMusic: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
            .first(where: { !$0.isTerminated && $0.isFinishedLaunching })
    }

    enum Access: String {
        case allowed, needsConsent, denied, notRunning, unknown

        init(status: OSStatus) {
            switch status {
            case noErr: self = .allowed
            case OSStatus(errAEEventWouldRequireUserConsent): self = .needsConsent
            case OSStatus(errAEEventNotPermitted): self = .denied
            case OSStatus(procNotFound): self = .notRunning
            default: self = .unknown
            }
        }
    }

    // Check a running target on a worker thread. Never send an event or
    // request consent while probing a new installation's permissions.
    static func access(_ pid: pid_t) -> Access {
        let target = NSAppleEventDescriptor(processIdentifier: pid)
        guard let address = target.aeDesc else { return .unknown }
        return Access(status: AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, false))
    }

    // All calls are serial on the main thread so quick turns do not lose updates.
    func execute(includeTrack: Bool, previous: MusicReading? = nil) -> MusicReading {
        guard Self.runningMusic != nil else {
            return MusicReading(message: tr("Open Music on your Mac to get started.", "请先打开 Mac 上的「音乐」"))
        }
        var error: NSDictionary?
        let reader: NSAppleScript?
        let cached: MusicReading?
        if case let .change(delta) = self, let previous, previous.volume != nil {
            reader = turnReader(delta)
            cached = previous
        } else {
            cached = nil
            reader = self == .read
                ? (includeTrack ? Self.trackReader : Self.volumeReader)
                : NSAppleScript(source: script(includeTrack: includeTrack))
        }
        let result = reader?.executeAndReturnError(&error)
        if let code = error?[NSAppleScript.errorNumber] as? NSNumber {
            if code.intValue == -1743 {
                return MusicReading(message: tr("Allow AirKnob to control Music in Privacy & Security → Automation.",
                                                "请在「隐私与安全性 → 自动化」中允许 AirKnob 控制「音乐」。"))
            }
            return MusicReading(message: tr("Music did not respond (\(code)).", "音乐没有响应（\(code)）"))
        }
        guard let result, let v = result.atIndex(1)?.int32Value, let muted = result.atIndex(2)?.booleanValue
            else { return MusicReading(message: tr("Couldn’t read the volume. Try again.", "未读取到音量，请重试")) }
        let playing = cached?.playing ?? (result.atIndex(3)?.booleanValue == true)
        let status = tr("Music volume  \(v)%", "音乐音量  \(v)%")
            + (muted ? tr("  ·  Muted", "  ·  已静音") : "")
            + (playing ? tr("  ·  Playing", "  ·  播放中") : tr("  ·  Not playing", "  ·  未播放"))
        var reading = MusicReading(message: status, volume: Int(v), muted: muted, playing: playing)
        if includeTrack && playing, let cached {
            reading.nowPlaying = cached.nowPlaying
        } else if includeTrack && playing {
            reading.nowPlaying = [4, 5].compactMap { index -> String? in
                guard let text = result.atIndex(index)?.stringValue else { return nil }
                let clean = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                return clean.isEmpty ? nil : clean
            }.joined(separator: " · ")
        }
        return reading
    }
}
