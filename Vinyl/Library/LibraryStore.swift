import Combine
import MediaPlayer
import SwiftUI

/// Everything in the iPhone's Music library, read through MPMediaQuery. This is
/// the same library the Music app shows, including MP3s synced from a Mac.
struct LibrarySnapshot: @unchecked Sendable {
    var songs: [MPMediaItem] = []
    var albums: [MPMediaItemCollection] = []
    var artists: [MPMediaItemCollection] = []
    var genres: [MPMediaItemCollection] = []
    var playlists: [MPMediaItemCollection] = []
    var recentlyAdded: [MPMediaItemCollection] = []
    /// Newest `dateAdded` and `lastPlayedDate` of any song, per album persistent ID.
    var albumAdded: [UInt64: Date] = [:]
    var albumPlayed: [UInt64: Date] = [:]

    static func load() -> LibrarySnapshot {
        var s = LibrarySnapshot()
        s.songs = MPMediaQuery.songs().items ?? []
        s.albums = MPMediaQuery.albums().collections ?? []
        s.artists = MPMediaQuery.artists().collections ?? []
        s.genres = MPMediaQuery.genres().collections ?? []
        s.playlists = MPMediaQuery.playlists().collections ?? []
        for song in s.songs {
            let id = song.albumPersistentID
            guard id != 0 else { continue }
            if song.dateAdded > (s.albumAdded[id] ?? .distantPast) { s.albumAdded[id] = song.dateAdded }
            if let played = song.lastPlayedDate, played > (s.albumPlayed[id] ?? .distantPast) { s.albumPlayed[id] = played }
        }
        s.recentlyAdded = Array(
            s.albums
                .sorted { ($0.representativeItem?.dateAdded ?? .distantPast) > ($1.representativeItem?.dateAdded ?? .distantPast) }
                .prefix(30)
        )
        return s
    }
}

@MainActor
final class LibraryStore: ObservableObject {
    enum Phase { case needsPermission, denied, loading, ready }

    @Published private(set) var phase: Phase
    @Published private(set) var data = LibrarySnapshot()

    private var observer: NSObjectProtocol?

    init() {
        switch MPMediaLibrary.authorizationStatus() {
        case .authorized: phase = .loading
        case .notDetermined: phase = .needsPermission
        default: phase = .denied
        }
        if phase == .loading { start() }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func requestAccess() async {
        if await AppleMusicSource.requestAccess() {
            phase = .loading
            start()
        } else {
            phase = .denied
        }
    }

    private func start() {
        guard observer == nil else { return }
        MPMediaLibrary.default().beginGeneratingLibraryChangeNotifications()
        // Fires after a sync from the Mac finishes, so new songs just appear.
        observer = NotificationCenter.default.addObserver(
            forName: .MPMediaLibraryDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.reload() }
        }
        Task { await reload() }
    }

    func reload() async {
        let snapshot = await Task.detached(priority: .userInitiated) { LibrarySnapshot.load() }.value
        data = snapshot
        phase = .ready
    }

    var songs: [MPMediaItem] { data.songs }

    func albums(by artist: MPMediaItemCollection) -> [MPMediaItemCollection] {
        let name = artist.artistName
        return data.albums.filter { $0.albumArtistName == name }
    }
}
