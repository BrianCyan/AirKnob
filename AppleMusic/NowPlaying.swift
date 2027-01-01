import AppKit
import ImageIO

struct Song: Equatable {
    let title: String
    let artist: String
    let album: String
    let identifier: String

    var lines: [String] { [title.isEmpty ? tr("Now Playing", "正在播放") : title, artist, album].filter { !$0.isEmpty } }
    var help: String { lines.joined(separator: "\n") }
}

// This snapshot belongs to the open panel only. Menu-bar text has its own preference.
struct NowPlaying {
    private(set) var song: Song?
    private(set) var artwork: NSImage?
    private(set) var favorite: Bool?
    private(set) var shuffle: Bool?
    private var retryAfter = Date.distantPast
    private var checkedAt = Date.distantPast

    static let musicIcon: NSImage = {
        let workspace = NSWorkspace.shared
        let url = MusicCommand.runningMusic?.bundleURL
            ?? workspace.urlForApplication(withBundleIdentifier: "com.apple.Music")
            ?? URL(fileURLWithPath: "/System/Applications/Music.app")
        return workspace.icon(forFile: url.path)
    }()

    static func script(withArtwork: Bool) -> String {
        let cover = withArtwork ? """
            set pictureData to missing value
            try
                set pictureData to raw data of artwork 1 of t
            end try
            if pictureData is missing value then
                try
                    set pictureData to data of artwork 1 of t
                end try
            end if
            return {songName, performer, recordName, trackKey, isFavorite, isShuffled, pictureData}
            """ : "return {songName, performer, recordName, trackKey, isFavorite, isShuffled}"
        return """
        on run
            with timeout of 2 seconds
                tell application id "com.apple.Music"
                    if not running then return {}
                    set isShuffled to missing value
                    try
                        set isShuffled to shuffle enabled
                    end try
                    set noSong to {"", "", "", "", missing value, isShuffled}
                    if player state is stopped then return noSong
                    try
                        set t to current track
                    on error
                        return noSong
                    end try
                    set songName to ""
                    set performer to ""
                    set recordName to ""
                    set trackKey to ""
                    set isFavorite to missing value
                    try
                        set songName to name of t
                    end try
                    try
                        set performer to artist of t
                    end try
                    try
                        set recordName to album of t
                    end try
                    try
                        set trackKey to persistent ID of t
                    end try
                    try
                        set isFavorite to «class pLov» of t
                    end try
                    \(cover)
                end tell
            end timeout
        end run
        """
    }

    private static let infoReader = NSAppleScript(source: script(withArtwork: false))
    private static let coverReader = NSAppleScript(source: script(withArtwork: true))

    private struct Snapshot {
        let song: Song?
        let favorite: Bool?
        let shuffle: Bool?
        let artwork: NSImage?
    }

    static func flag(_ descriptor: NSAppleEventDescriptor?) -> Bool? {
        guard let descriptor, [typeBoolean, typeTrue, typeFalse].contains(descriptor.descriptorType)
        else { return nil }
        return descriptor.booleanValue
    }

    private static func read(cover: Bool) -> Snapshot? {
        guard MusicCommand.runningMusic != nil else { return nil }
        let reader = cover ? coverReader : infoReader
        var error: NSDictionary?
        guard let row = reader?.executeAndReturnError(&error), error == nil, row.numberOfItems >= 6
        else { return nil }
        func field(_ index: Int) -> String {
            guard let value = row.atIndex(index), value.descriptorType != typeType,
                  let text = value.stringValue else { return "" }
            return text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        let song = Song(title: field(1), artist: field(2), album: field(3), identifier: field(4))
        let image = cover ? row.atIndex(7).flatMap { thumbnail($0.data) } : nil
        return Snapshot(song: song.title.isEmpty && song.identifier.isEmpty ? nil : song,
                        favorite: validID(song.identifier) ? flag(row.atIndex(5)) : nil,
                        shuffle: flag(row.atIndex(6)), artwork: image)
    }

    // Music's persistent IDs are hexadecimal. Never put a track name in a script.
    private static func validID(_ identifier: String) -> Bool {
        (1...16).contains(identifier.utf8.count) && identifier.allSatisfy(\.isHexDigit)
            && identifier.contains(where: { $0 != "0" })
    }

    enum Action {
        case favorite(String, Bool), shuffle(Bool)

        var script: String? {
            let command: String
            switch self {
            case let .favorite(id, enabled):
                guard NowPlaying.validID(id) else { return nil }
                // pLov is the track's favorite flag (called "loved" in older dictionaries).
                // Recheck the displayed song and keep its reference through the write.
                command = """
                if player state is stopped then return missing value
                set t to current track
                if (get persistent ID of t) is not "\(id)" then return missing value
                set «class pLov» of t to \(enabled)
                return (get «class pLov» of t)
                """
            case let .shuffle(enabled):
                command = """
                set shuffle enabled to \(enabled)
                return (get shuffle enabled)
                """
            }
            return """
            with timeout of 2 seconds
                tell application id "com.apple.Music"
                    if not running then return missing value
                    \(command)
                end tell
            end timeout
            """
        }
    }

    @discardableResult
    mutating func apply(_ action: Action) -> Bool {
        guard MusicCommand.runningMusic != nil, let source = action.script else { return false }
        var error: NSDictionary?
        let value = Self.flag(NSAppleScript(source: source)?.executeAndReturnError(&error))
        guard error == nil, let value else { refresh(minimumInterval: 0); return false }
        switch action {
        case let .favorite(_, expected):
            favorite = value
            return value == expected
        case let .shuffle(expected):
            shuffle = value
            return value == expected
        }
    }

    static func thumbnail(_ data: Data) -> NSImage? {
        guard !data.isEmpty, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 128,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    mutating func refresh(minimumInterval: TimeInterval = 0.15) {
        let now = Date()
        guard now.timeIntervalSince(checkedAt) >= minimumInterval else { return }
        checkedAt = now
        let needCover = song == nil || (artwork == nil && now >= retryAfter)
        guard var current = Self.read(cover: needCover) else { self = NowPlaying(); return }
        if !needCover, current.song != nil, current.song != song {
            // The song and artwork must come from the same track reference.
            if let fresh = Self.read(cover: true) { current = fresh }
        }
        if needCover || current.song != song {
            artwork = current.artwork
            retryAfter = now.addingTimeInterval(12)
        }
        song = current.song
        favorite = current.favorite
        shuffle = current.shuffle
    }
}
