import ActivityKit
import Foundation

/// The Lock Screen / Dynamic Island Live Activity. Compiled into both the app
/// and the widget extension.
struct VinylActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var album: String
        var isPlaying: Bool
        /// When the track started (or would have, given the current position),
        /// so the widget can run its progress bar without updates from the app.
        var startedAt: Date
        /// Seconds; 0 when unknown.
        var duration: TimeInterval
        /// Position to show while paused.
        var pausedPosition: TimeInterval
        /// "Spotify" or "Apple Music".
        var source: String
        /// Spotify's device name ("Kitchen", "MacBook Pro"), when known.
        var device: String?
        /// A tiny JPEG of the cover. Live Activity updates are capped at 4 KB,
        /// and the extension can't load images from the network.
        var artwork: Data?
        /// Apple Music's shuffle and repeat (0 off, 1 all, 2 one); the buttons
        /// on the Live Activity toggle them.
        var shuffleOn: Bool = false
        var repeatMode: Int = 0
        /// Goes up by one with every update the app sends; the small record
        /// makes a turn each time (a Live Activity can't animate on its own).
        var spin: Int = 0

        var endsAt: Date { startedAt.addingTimeInterval(duration) }

        init(title: String, artist: String, album: String, isPlaying: Bool, startedAt: Date,
             duration: TimeInterval, pausedPosition: TimeInterval, source: String, device: String?,
             artwork: Data?, shuffleOn: Bool = false, repeatMode: Int = 0, spin: Int = 0) {
            self.title = title; self.artist = artist; self.album = album; self.isPlaying = isPlaying
            self.startedAt = startedAt; self.duration = duration; self.pausedPosition = pausedPosition
            self.source = source; self.device = device; self.artwork = artwork
            self.shuffleOn = shuffleOn; self.repeatMode = repeatMode; self.spin = spin
        }

        // Activities started by an older build have no shuffle/repeat/spin keys.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            title = try c.decode(String.self, forKey: .title)
            artist = try c.decode(String.self, forKey: .artist)
            album = try c.decode(String.self, forKey: .album)
            isPlaying = try c.decode(Bool.self, forKey: .isPlaying)
            startedAt = try c.decode(Date.self, forKey: .startedAt)
            duration = try c.decode(TimeInterval.self, forKey: .duration)
            pausedPosition = try c.decode(TimeInterval.self, forKey: .pausedPosition)
            source = try c.decode(String.self, forKey: .source)
            device = try c.decodeIfPresent(String.self, forKey: .device)
            artwork = try c.decodeIfPresent(Data.self, forKey: .artwork)
            shuffleOn = try c.decodeIfPresent(Bool.self, forKey: .shuffleOn) ?? false
            repeatMode = try c.decodeIfPresent(Int.self, forKey: .repeatMode) ?? 0
            spin = try c.decodeIfPresent(Int.self, forKey: .spin) ?? 0
        }
    }
}
