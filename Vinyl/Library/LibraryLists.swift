import MediaPlayer
import SwiftUI

struct AlbumsGrid: View {
    let albums: [MPMediaItemCollection]
    let title: String

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 20) {
                ForEach(albums, id: \.persistentID) { album in
                    NavigationLink { LibraryAlbumView(album: album) } label: { AlbumCard(album: album) }
                        .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayer()
    }
}

struct SongsList: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var nowPlaying: NowPlayingService

    var body: some View {
        List {
            Section { PlayShuffleButtons(items: store.songs).listRowBackground(Color.clear) }
            ForEach(Array(store.songs.enumerated()), id: \.element.persistentID) { index, item in
                SongRow(item: item) { nowPlaying.playLocal(store.songs, startingAt: index) }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Songs")
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayer()
    }
}

struct ArtistsList: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        List(store.data.artists, id: \.persistentID) { artist in
            NavigationLink { ArtistDetailView(artist: artist) } label: {
                HStack(spacing: 12) {
                    ArtworkThumb(item: artist.representativeItem, pixels: 120, corner: 23).frame(width: 46, height: 46)
                    Text(artist.artistName)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Artists")
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayer()
    }
}

struct GenresList: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        List(store.data.genres, id: \.persistentID) { genre in
            NavigationLink {
                TrackCollectionView(title: genre.genreName, items: genre.items.sorted { ($0.title ?? "") < ($1.title ?? "") })
            } label: {
                HStack {
                    Text(genre.genreName)
                    Spacer()
                    Text("\(genre.count)").foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Genres")
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayer()
    }
}

struct PlaylistsList: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        List(store.data.playlists, id: \.persistentID) { playlist in
            NavigationLink {
                TrackCollectionView(title: playlist.playlistName, items: playlist.items)
            } label: {
                HStack(spacing: 12) {
                    ArtworkThumb(item: playlist.representativeItem, pixels: 120, corner: 6).frame(width: 46, height: 46)
                    VStack(alignment: .leading) {
                        Text(playlist.playlistName).lineLimit(1)
                        Text("\(playlist.count) songs").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if store.data.playlists.isEmpty {
                ContentUnavailableView("No playlists", systemImage: "music.note.list",
                                       description: Text("Playlists synced from your Mac or made in Music appear here."))
            }
        }
        .navigationTitle("Playlists")
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayer()
    }
}

/// A flat list of songs (genre, playlist) with Play and Shuffle.
struct TrackCollectionView: View {
    let title: String
    let items: [MPMediaItem]
    @EnvironmentObject private var nowPlaying: NowPlayingService

    var body: some View {
        List {
            Section { PlayShuffleButtons(items: items).listRowBackground(Color.clear) }
            ForEach(Array(items.enumerated()), id: \.element.persistentID) { index, item in
                SongRow(item: item) { nowPlaying.playLocal(items, startingAt: index) }
            }
        }
        .listStyle(.plain)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayer()
    }
}

struct LibraryAlbumView: View {
    let album: MPMediaItemCollection
    @EnvironmentObject private var nowPlaying: NowPlayingService

    private var tracks: [MPMediaItem] { LibraryFormat.albumOrder(album.items) }

    var body: some View {
        List {
            VStack(spacing: 8) {
                ArtworkThumb(item: album.representativeItem, pixels: 900, corner: 14)
                    .frame(maxWidth: 280)
                    .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
                Text(album.albumTitle).font(.system(.title2, design: .serif).weight(.semibold)).multilineTextAlignment(.center)
                Text([album.albumArtistName, album.releaseYear.map(String.init)].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
                Text(LibraryFormat.summary(count: tracks.count, seconds: album.totalDuration))
                    .font(.caption).foregroundStyle(.secondary)
                PlayShuffleButtons(items: tracks).padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            ForEach(Array(tracks.enumerated()), id: \.element.persistentID) { index, item in
                SongRow(item: item, number: item.albumTrackNumber > 0 ? item.albumTrackNumber : index + 1) {
                    nowPlaying.playLocal(tracks, startingAt: index)
                }
            }
        }
        .listStyle(.plain)
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayer()
    }
}

struct ArtistDetailView: View {
    let artist: MPMediaItemCollection
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var nowPlaying: NowPlayingService

    private var songs: [MPMediaItem] { artist.items.sorted { ($0.title ?? "") < ($1.title ?? "") } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PlayShuffleButtons(items: songs)
                let albums = store.albums(by: artist)
                if !albums.isEmpty {
                    Text("Albums").font(.title3.weight(.semibold))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 20) {
                        ForEach(albums, id: \.persistentID) { album in
                            NavigationLink { LibraryAlbumView(album: album) } label: { AlbumCard(album: album) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                Text("Songs").font(.title3.weight(.semibold))
                LazyVStack(spacing: 10) {
                    ForEach(Array(songs.enumerated()), id: \.element.persistentID) { index, item in
                        SongRow(item: item) { nowPlaying.playLocal(songs, startingAt: index) }
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle(artist.artistName)
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayer()
    }
}
