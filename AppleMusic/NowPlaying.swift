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
            return {songName, performer, recordName, trackKey, pictureData}
            """ : "return {songName, performer, recordName, trackKey}"
        return """
        on run
            with timeout of 2 seconds
                tell application id "com.apple.Music"
                    if player state is not playing then return {}
                    set t to current track
                    set songName to ""
                    set performer to ""
                    set recordName to ""
                    set trackKey to ""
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
                    \(cover)
                end tell
            end timeout
        end run
        """
    }

    private static let infoReader = NSAppleScript(source: script(withArtwork: false))
    private static let coverReader = NSAppleScript(source: script(withArtwork: true))

    private static func read(cover: Bool) -> (Song, NSImage?)? {
        guard MusicCommand.runningMusic != nil else { return nil }
        let reader = cover ? coverReader : infoReader
        var error: NSDictionary?
        guard let row = reader?.executeAndReturnError(&error), error == nil, row.numberOfItems >= 4
        else { return nil }
        func field(_ index: Int) -> String {
            guard let value = row.atIndex(index), value.descriptorType != typeType,
                  let text = value.stringValue else { return "" }
            return text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        let song = Song(title: field(1), artist: field(2), album: field(3), identifier: field(4))
        guard cover, let data = row.atIndex(5)?.data else { return (song, nil) }
        return (song, thumbnail(data))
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
        // Read the song and its cover from the same track reference on a cache miss.
        if let song {
            guard let (current, _) = Self.read(cover: false) else { self = NowPlaying(); return }
            if current == song && (artwork != nil || Date() < retryAfter) { return }
        }
        guard let (current, image) = Self.read(cover: true) else { self = NowPlaying(); return }
        song = current
        artwork = image
        retryAfter = Date().addingTimeInterval(12)
    }
}
