import MediaPlayer

/// Small pure helpers, kept free of UI so they're unit-tested.
enum LibraryFormat {
    /// "12 songs · 48 min" (or "1 hr 5 min" past an hour).
    static func summary(count: Int, seconds: TimeInterval) -> String {
        let songs = count == 1 ? "1 song" : "\(count) songs"
        guard seconds >= 60 else { return songs }
        let minutes = Int((seconds / 60).rounded())
        let time = minutes >= 60 ? "\(minutes / 60) hr \(minutes % 60) min" : "\(minutes) min"
        return "\(songs) · \(time)"
    }

    static func clock(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Off → all → one → off, like the Music app.
    static func nextRepeat(_ mode: MPMusicRepeatMode) -> MPMusicRepeatMode {
        switch mode {
        case .none, .default: return .all
        case .all: return .one
        case .one: return .none
        @unknown default: return .none
        }
    }

    /// Disc, then track number, then title.
    static func albumOrder(_ items: [MPMediaItem]) -> [MPMediaItem] {
        items.sorted {
            if $0.discNumber != $1.discNumber { return $0.discNumber < $1.discNumber }
            if $0.albumTrackNumber != $1.albumTrackNumber { return $0.albumTrackNumber < $1.albumTrackNumber }
            return ($0.title ?? "").localizedStandardCompare($1.title ?? "") == .orderedAscending
        }
    }

    static func matches(_ text: String?, _ query: String) -> Bool {
        guard let text else { return false }
        return text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

extension MPMediaItemCollection {
    var albumTitle: String { representativeItem?.albumTitle ?? "Unknown Album" }
    var albumArtistName: String { representativeItem?.albumArtist ?? representativeItem?.artist ?? "Unknown Artist" }
    var artistName: String { representativeItem?.albumArtist ?? representativeItem?.artist ?? "Unknown Artist" }
    var genreName: String { representativeItem?.genre ?? "Unknown Genre" }
    var playlistName: String { (self as? MPMediaPlaylist)?.name ?? "Playlist" }
    var releaseYear: Int? {
        representativeItem?.releaseDate.map { Calendar.current.component(.year, from: $0) }
    }
    var totalDuration: TimeInterval { items.reduce(0) { $0 + $1.playbackDuration } }
}
