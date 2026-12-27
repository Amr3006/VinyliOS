import MediaPlayer
import SwiftUI

/// Library, Search and Queue in one full-screen sheet over the vinyl scene.
struct LibraryView: View {
    @EnvironmentObject private var nowPlaying: NowPlayingService
    @StateObject private var store = LibraryStore()

    var body: some View {
        TabView {
            LibraryHome()
                .tabItem { Label("Library", systemImage: "music.note.house.fill") }
            SearchTab()
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
            QueueView()
                .tabItem { Label("Queue", systemImage: "list.bullet") }
        }
        .environmentObject(store)
        .overlay(alignment: .top) {
            if let notice = nowPlaying.notice {
                NoticeBanner(text: notice)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: notice) {
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                        withAnimation { nowPlaying.notice = nil }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: nowPlaying.notice)
        // The system look: black and white, following the iPhone's light or dark
        // setting (not the app's orange accent).
        .tint(.primary)
        .preferredColorScheme(UIScreen.main.traitCollection.userInterfaceStyle == .dark ? .dark : .light)
    }
}

// MARK: - Home

private struct LibraryHome: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var nowPlaying: NowPlayingService
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch store.phase {
                case .needsPermission: PermissionView(denied: false)
                case .denied: PermissionView(denied: true)
                case .loading: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                case .ready: content
                }
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Label("Close", systemImage: "chevron.down") }
                }
            }
        }
        .miniPlayer()
    }

    private var content: some View {
        List {
            if !nowPlaying.recent.isEmpty {
                Section("Recently Played") {
                    shelf {
                        ForEach(nowPlaying.recent.prefix(20)) { album in
                            RecentCover(album: album) { dismiss() }
                        }
                    }
                }
            }
            if !store.data.recentlyAdded.isEmpty {
                Section("Recently Added") {
                    shelf {
                        ForEach(store.data.recentlyAdded, id: \.persistentID) { album in
                            NavigationLink { LibraryAlbumView(album: album) } label: {
                                AlbumCard(album: album, width: 132)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            Section {
                row("Playlists", "music.note.list", store.data.playlists.count) { PlaylistsList() }
                row("Artists", "music.mic", store.data.artists.count) { ArtistsList() }
                row("Albums", "square.stack", store.data.albums.count) { AlbumsGrid(albums: store.data.albums, title: "Albums") }
                row("Songs", "music.note", store.data.songs.count) { SongsList() }
                row("Genres", "guitars", store.data.genres.count) { GenresList() }
            }
            if store.data.songs.isEmpty {
                Section {
                    ContentUnavailableView(
                        "No music on this iPhone",
                        systemImage: "music.note",
                        description: Text("Sync songs from your Mac (Finder → iPhone → Music) or add them in the Music app.")
                    )
                }
            }
        }
    }

    private func shelf<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) { content() }
                .padding(.vertical, 4)
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
    }

    private func row<D: View>(_ title: String, _ symbol: String, _ count: Int, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Text("\(count)").foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }
}

private struct PermissionView: View {
    @EnvironmentObject private var store: LibraryStore
    let denied: Bool

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "music.note.house").font(.system(size: 44, weight: .light))
            Text(denied ? "Music access is off" : "Play your music library")
                .font(.system(.title2, design: .serif).weight(.semibold))
            Text("Vinyl reads the Music library on this iPhone, including songs you sync from your Mac, so you can browse and play them. Nothing leaves your device.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            if denied {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("Allow Access to Music") { Task { await store.requestAccess() } }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Shared pieces

struct AlbumCard: View {
    let album: MPMediaItemCollection
    var width: CGFloat? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ArtworkThumb(item: album.representativeItem, pixels: 360, corner: 10)
            Text(album.albumTitle).font(.subheadline.weight(.medium)).lineLimit(1)
            Text(album.albumArtistName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: width)
    }
}

private struct RecentCover: View {
    let album: RecentAlbum
    let played: () -> Void
    @EnvironmentObject private var nowPlaying: NowPlayingService

    var body: some View {
        Button {
            Task {
                if let uri = album.albumURI, await nowPlaying.playAlbum(uri: uri) { played() }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                AsyncImage(url: ArtworkStore.shared.url(forFile: album.artworkFile)) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { Color(.tertiarySystemFill) }
                }
                .frame(width: 132, height: 132)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(album.title).font(.subheadline.weight(.medium)).lineLimit(1)
                Text(album.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: 132)
        }
        .buttonStyle(.plain)
        .disabled(album.albumURI == nil)
    }
}

struct SongRow: View {
    let item: MPMediaItem
    var number: Int? = nil
    var showArtwork = true
    let action: () -> Void
    @EnvironmentObject private var nowPlaying: NowPlayingService

    private var isCurrent: Bool { nowPlaying.now.track?.id == "am:\(item.persistentID)" }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let number {
                    Text("\(number)").font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(width: 26)
                } else if showArtwork {
                    ArtworkThumb(item: item, pixels: 120, corner: 6).frame(width: 46, height: 46)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title ?? "Unknown").lineLimit(1)
                        .foregroundStyle(isCurrent ? Color.accentColor : .primary)
                    Text(item.artist ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if isCurrent { Image(systemName: "waveform").foregroundStyle(Color.accentColor) }
                Text(LibraryFormat.clock(item.playbackDuration))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { nowPlaying.enqueue([item], next: true) } label: { Label("Play Next", systemImage: "text.insert") }
            Button { nowPlaying.enqueue([item], next: false) } label: { Label("Add to Queue", systemImage: "text.append") }
        }
    }
}

struct PlayShuffleButtons: View {
    let items: [MPMediaItem]
    @EnvironmentObject private var nowPlaying: NowPlayingService

    var body: some View {
        HStack(spacing: 12) {
            Button { nowPlaying.playLocal(items) } label: {
                Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(Color(uiColor: .systemBackground))
            Button { nowPlaying.playLocal(items, shuffle: true) } label: {
                Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .disabled(items.isEmpty)
        .sensoryFeedback(.impact(weight: .light), trigger: nowPlaying.now.track?.id)
    }
}

/// Mini player above the tab bar: what's playing, with play/pause.
private struct MiniPlayer: ViewModifier {
    @EnvironmentObject private var nowPlaying: NowPlayingService

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if let track = nowPlaying.now.track {
                HStack(spacing: 12) {
                    AsyncImage(url: nowPlaying.artworkFile.map { ArtworkStore.shared.url(forFile: $0) }) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() } else { Color(.tertiarySystemFill) }
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title).font(.subheadline.weight(.medium)).lineLimit(1)
                        Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button { Task { await nowPlaying.perform(.toggle) } } label: {
                        Image(systemName: nowPlaying.now.state == .playing ? "pause.fill" : "play.fill")
                            .font(.title3).frame(width: 40, height: 40)
                    }
                    Button { Task { await nowPlaying.perform(.next) } } label: {
                        Image(systemName: "forward.fill").font(.title3).frame(width: 40, height: 40)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 12).padding(.bottom, 6)
                .buttonStyle(.plain)
            }
        }
    }
}

extension View {
    func miniPlayer() -> some View { modifier(MiniPlayer()) }
}
