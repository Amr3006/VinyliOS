import MediaPlayer
import SwiftUI

/// Two clearly separate scopes, never mixed: "On this iPhone" searches the
/// Music library; "Apple Music" searches the online catalog.
struct SearchTab: View {
    enum Scope: String, CaseIterable, Identifiable {
        case mine = "On This iPhone", catalog = "Apple Music"
        var id: String { rawValue }
    }

    @EnvironmentObject private var store: LibraryStore
    @State private var query = ""
    @State private var scope: Scope = .mine

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Scope", selection: $scope) {
                    ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)

                switch scope {
                case .mine: LocalResults(query: query)
                case .catalog: CatalogResults(query: query)
                }
            }
            .navigationTitle("Search")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: scope == .mine ? "Songs, albums, artists" : "Search Apple Music")
            .autocorrectionDisabled()
        }
        .miniPlayer()
    }
}

private struct LocalResults: View {
    let query: String
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var nowPlaying: NowPlayingService
    @State private var songs: [MPMediaItem] = []
    @State private var albums: [MPMediaItemCollection] = []
    @State private var artists: [MPMediaItemCollection] = []

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            if !artists.isEmpty {
                Section("Artists") {
                    ForEach(artists, id: \.persistentID) { artist in
                        NavigationLink { ArtistDetailView(artist: artist) } label: { Text(artist.artistName) }
                    }
                }
            }
            if !albums.isEmpty {
                Section("Albums") {
                    ForEach(albums, id: \.persistentID) { album in
                        NavigationLink { LibraryAlbumView(album: album) } label: {
                            HStack(spacing: 12) {
                                ArtworkThumb(item: album.representativeItem, pixels: 120, corner: 6).frame(width: 46, height: 46)
                                VStack(alignment: .leading) {
                                    Text(album.albumTitle).lineLimit(1)
                                    Text(album.albumArtistName).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            if !songs.isEmpty {
                Section("Songs") {
                    ForEach(Array(songs.enumerated()), id: \.element.persistentID) { index, item in
                        SongRow(item: item) { nowPlaying.playLocal(songs, startingAt: index) }
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if trimmed.isEmpty {
                ContentUnavailableView("Search your music", systemImage: "magnifyingglass",
                                       description: Text("Finds songs, albums and artists on this iPhone."))
            } else if songs.isEmpty && albums.isEmpty && artists.isEmpty {
                ContentUnavailableView.search(text: trimmed)
            }
        }
        .task(id: query) {
            try? await Task.sleep(nanoseconds: 180_000_000)   // debounce
            guard !Task.isCancelled else { return }
            run()
        }
    }

    private func run() {
        let q = trimmed
        guard !q.isEmpty else { songs = []; albums = []; artists = []; return }
        songs = Array(store.songs.filter {
            LibraryFormat.matches($0.title, q) || LibraryFormat.matches($0.artist, q) || LibraryFormat.matches($0.albumTitle, q)
        }.prefix(60))
        albums = Array(store.data.albums.filter {
            LibraryFormat.matches($0.albumTitle, q) || LibraryFormat.matches($0.albumArtistName, q)
        }.prefix(20))
        artists = Array(store.data.artists.filter { LibraryFormat.matches($0.artistName, q) }.prefix(10))
    }
}

private struct CatalogResults: View {
    let query: String
    @EnvironmentObject private var nowPlaying: NowPlayingService
    @State private var songs: [CatalogItem] = []
    @State private var albums: [CatalogItem] = []
    @State private var loading = false
    @State private var failed = false

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        List {
            if !albums.isEmpty {
                Section("Albums") {
                    ForEach(albums) { album in
                        Button { play(album) } label: { row(album, subtitle: [album.artist, album.year].compactMap { $0 }.joined(separator: " · ")) }
                            .buttonStyle(.plain)
                    }
                }
            }
            if !songs.isEmpty {
                Section("Songs") {
                    ForEach(songs) { song in
                        Button { play(song) } label: { row(song, subtitle: song.artist) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                if let id = song.trackId {
                                    Button {
                                        Task {
                                            let ok = await CatalogClient.addToLibrary(productID: String(id))
                                            nowPlaying.notice = ok ? "Added to your library" : "Couldn't add. Apple Music needs a subscription."
                                        }
                                    } label: { Label("Add to Library", systemImage: "plus") }
                                }
                            }
                    }
                }
            }
            if !songs.isEmpty || !albums.isEmpty {
                Section { Text("Plays in the Music app's player and needs an Apple Music subscription.")
                    .font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .listStyle(.plain)
        .overlay {
            if trimmed.isEmpty {
                ContentUnavailableView("Search Apple Music", systemImage: "music.note.tv",
                                       description: Text("Online results are listed separately from your own songs."))
            } else if loading && songs.isEmpty {
                ProgressView()
            } else if failed {
                ContentUnavailableView("Couldn't reach Apple Music", systemImage: "wifi.slash",
                                       description: Text("Check your connection and try again."))
            } else if songs.isEmpty && albums.isEmpty {
                ContentUnavailableView.search(text: trimmed)
            }
        }
        .task(id: query) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, !trimmed.isEmpty else { songs = []; albums = []; return }
            loading = true; failed = false
            do {
                async let s = CatalogClient.searchSongs(trimmed)
                async let a = CatalogClient.searchAlbums(trimmed)
                let (newSongs, newAlbums) = try await (s, a)
                guard !Task.isCancelled else { return }
                songs = newSongs; albums = newAlbums
            } catch {
                if !Task.isCancelled { failed = true }
            }
            loading = false
        }
    }

    private func row(_ item: CatalogItem, subtitle: String) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: item.artwork(pixels: 120)) { phase in
                if let image = phase.image { image.resizable().scaledToFill() } else { Color(.tertiarySystemFill) }
            }
            .frame(width: 46, height: 46)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }

    private func play(_ item: CatalogItem) {
        if item.isTrack, let id = item.trackId {
            nowPlaying.playStore(ids: [String(id)])
        } else if let collection = item.collectionId {
            Task {
                guard let tracks = try? await CatalogClient.albumTracks(collectionId: collection) else {
                    nowPlaying.notice = "Couldn't load that album."
                    return
                }
                nowPlaying.playStore(ids: tracks.compactMap { $0.trackId.map(String.init) })
            }
        }
    }
}
