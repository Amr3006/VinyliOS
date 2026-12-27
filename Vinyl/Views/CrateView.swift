import MediaPlayer
import QuartzCore
import SwiftUI
import UIKit

/// One album on the shelf.
struct CrateItem: Identifiable, Equatable {
    enum Cover: Equatable {
        case file(URL)
        case remote(URL?)
        /// An album in this iPhone's Music library; artwork comes from the song.
        case media(MPMediaItem)
    }

    var id: String
    var title: String
    var artist: String
    var cover: Cover
    /// `Track.albumURI`; nil for albums played before Vinyl recorded it.
    var uri: String?
    /// When it joined the library, and when it was last played (nil: never).
    var added: Date? = nil
    var played: Date? = nil
}

/// How the shelf is ordered.
enum CrateSort: String, CaseIterable, Identifiable {
    case history, added, alphabetical
    var id: String { rawValue }

    var title: String {
        switch self {
        case .history: return "History"
        case .added: return "Last Added"
        case .alphabetical: return "A to Z"
        }
    }

    var symbol: String {
        switch self {
        case .history: return "clock.arrow.circlepath"
        case .added: return "plus.circle"
        case .alphabetical: return "textformat.abc"
        }
    }

    /// History: what you played most recently comes first; albums never played
    /// follow, side by side, newest additions first.
    func sorted(_ items: [CrateItem]) -> [CrateItem] {
        func byTitle(_ a: CrateItem, _ b: CrateItem) -> Bool {
            let c = a.title.localizedStandardCompare(b.title)
            return c == .orderedSame ? a.artist.localizedStandardCompare(b.artist) == .orderedAscending : c == .orderedAscending
        }
        func newer(_ a: CrateItem, _ b: CrateItem) -> Bool {
            switch (a.added, b.added) {
            case let (x?, y?): return x != y ? x > y : byTitle(a, b)
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return byTitle(a, b)
            }
        }
        switch self {
        case .alphabetical:
            return items.sorted(by: byTitle)
        case .added:
            return items.sorted(by: newer)
        case .history:
            let played = items.filter { $0.played != nil }.sorted { ($0.played ?? .distantPast) > ($1.played ?? .distantPast) }
            let unplayed = items.filter { $0.played == nil }.sorted(by: newer)
            return played + unplayed
        }
    }
}

/// The record crate: albums standing on a shelf you flick through, Cover
/// Flow style. Tap the one in front to open it and see its songs.
struct CrateView: View {
    @EnvironmentObject private var nowPlaying: NowPlayingService
    @EnvironmentObject private var spotify: SpotifyAuth
    @ObservedObject private var library = SpotifyLibrary.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @EnvironmentObject private var prefs: Preferences
    @StateObject private var music = LibraryStore()
    @AppStorage("crateSort") private var sortRaw = CrateSort.history.rawValue
    @State private var showSettings = false
    @State private var showLibrary = false
    /// Phones in landscape: the shelf fills the screen and the controls float over it.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var searchOpen = false
    @FocusState private var searchFocused: Bool

    private var landscape: Bool { verticalSizeClass == .compact }

    enum Shelf: String, CaseIterable, Identifiable {
        case music = "My Music"
        case library = "Spotify"
        var id: String { rawValue }
    }

    private var sort: CrateSort { CrateSort(rawValue: sortRaw) ?? .history }

    @State private var shelf: Shelf = .music
    @State private var search = ""
    // Held without observing it: the shelf moves up to 120 times a second, and
    // only the carousel needs that. This view hears about it when the album in
    // front changes.
    @State private var motion = ShelfMotion()
    /// The shelf's albums, rebuilt only when the source, search or library changes.
    @State private var items: [CrateItem] = []
    @State private var centeredIndex = 0
    /// Trails `centeredIndex` until the shelf settles, so a fast flick doesn't
    /// start a full-screen blur for every album it passes.
    @State private var backdropItem: CrateItem?
    @State private var openItem: CrateItem?
    @Namespace private var covers

    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop(item: backdropItem)
                content
                if landscape && searchOpen {
                    landscapeSearchField
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                if let openItem {
                    AlbumDetailView(item: openItem, namespace: covers, close: closeDetail, played: { dismiss() })
                        .zIndex(10)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: searchOpen)
            .navigationTitle(landscape ? "" : "Crate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .modifier(CrateSearch(text: $search))
            .toolbar {
                // Standard toolbar buttons are Liquid Glass on iOS 26; older
                // systems get a frosted capsule.
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape.fill").modifier(GlassFallback())
                    }
                    .accessibilityLabel("Settings")
                }
                if spotify.isConnected {
                    ToolbarItem(placement: .principal) {
                        Picker("Shelf", selection: $shelf) {
                            ForEach(Shelf.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 190)
                    }
                }
                if landscape {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            searchOpen.toggle()
                            if searchOpen { searchFocused = true } else { search = "" }
                        } label: {
                            Image(systemName: searchOpen ? "xmark" : "magnifyingglass").modifier(GlassFallback())
                        }
                        .accessibilityLabel("Search")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sortRaw) {
                            ForEach(CrateSort.allCases) { Label($0.title, systemImage: $0.symbol).tag($0.rawValue) }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down").modifier(GlassFallback())
                    }
                    .accessibilityLabel("Sort")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showLibrary = true } label: {
                        Label("Library", systemImage: "music.note.list").modifier(GlassFallback())
                    }
                    .accessibilityLabel("Apple Music library")
                }
            }
            .safeAreaInset(edge: .bottom) { noticeBanner }
        }
        .preferredColorScheme(.dark)
        // Swipe down to put the crate away (swipe up on the player brought it up).
        .simultaneousGesture(
            DragGesture(minimumDistance: 30)
                .onEnded { value in
                    guard openItem == nil else { return }
                    let dx = value.translation.width, dy = value.translation.height
                    if dy > 110, dy > abs(dx) * 1.6 { dismiss() }
                }
        )
        .accessibilityAction(.escape) { dismiss() }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(prefs)
                .environmentObject(nowPlaying)
                .environmentObject(spotify)
        }
        .fullScreenCover(isPresented: $showLibrary) {
            LibraryView()
                .environmentObject(prefs)
                .environmentObject(nowPlaying)
        }
        .onAppear {
            motion.onCenterChange = { index in centeredIndex = index }
            rebuildItems(resetPosition: false)
        }
        .onChange(of: shelf) { _, _ in rebuildItems(resetPosition: true) }
        .onChange(of: search) { _, _ in rebuildItems(resetPosition: true) }
        .onChange(of: nowPlaying.recent) { _, _ in if shelf == .music { rebuildItems(resetPosition: false) } }
        .onChange(of: music.data.albums.count) { _, _ in if shelf == .music { rebuildItems(resetPosition: false) } }
        .onChange(of: music.phase) { _, _ in if shelf == .music { rebuildItems(resetPosition: false) } }
        .onChange(of: sortRaw) { _, _ in rebuildItems(resetPosition: true) }
        .onChange(of: library.albums) { _, _ in if shelf == .library { rebuildItems(resetPosition: false) } }
        .onChange(of: centeredIndex) { _, index in
            if shelf == .library, index > items.count - 8 { Task { await library.loadMore() } }
        }
        .task(id: centeredItem?.id) {
            // Change the room's colour once the shelf comes to rest.
            if backdropItem != nil { try? await Task.sleep(nanoseconds: 250_000_000) }
            guard !Task.isCancelled else { return }
            backdropItem = centeredItem
        }
        .task(id: shelf) {
            if shelf == .library, spotify.canReadLibrary, library.albums.isEmpty { await library.loadMore() }
        }
        .task(id: search) {
            // Searching covers the whole library, not just the pages loaded so far.
            guard shelf == .library else { return }
            while !search.isEmpty && library.hasMore && library.error == nil && !Task.isCancelled {
                await library.loadMore()
            }
        }
    }

    // MARK: Items

    private func rebuildItems(resetPosition: Bool) {
        items = makeItems()
        motion.count = items.count
        if resetPosition { motion.jump(to: 0) }
        centeredIndex = min(max(0, motion.position.safeInt), max(0, items.count - 1))
    }

    private func makeItems() -> [CrateItem] {
        let all: [CrateItem]
        switch shelf {
        case .music:
            all = sort.sorted(musicItems())
        case .library:
            all = library.albums.map {
                CrateItem(id: $0.uri, title: $0.title, artist: $0.artist, cover: .remote($0.artworkURL), uri: $0.uri)
            }
        }
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return all }
        return all.filter { $0.title.localizedCaseInsensitiveContains(query) || $0.artist.localizedCaseInsensitiveContains(query) }
    }

    /// Every album on this iPhone, plus albums played from elsewhere (Spotify).
    private func musicItems() -> [CrateItem] {
        let data = music.data
        var items: [CrateItem] = []
        var seenURIs = Set<String>()
        var seenNames = Set<String>()
        let vinylPlays = Dictionary(nowPlaying.recent.compactMap { r in r.albumURI.map { ($0, r.lastPlayed) } },
                                    uniquingKeysWith: { a, _ in a })

        for album in data.albums {
            guard let rep = album.representativeItem else { continue }
            let id = rep.albumPersistentID
            let uri = "am-album:\(id)"
            let title = rep.albumTitle ?? "Unknown Album"
            let artist = rep.albumArtist ?? rep.artist ?? "Unknown Artist"
            let played = [vinylPlays[uri] ?? nil, data.albumPlayed[id]].compactMap { $0 }.max()
            items.append(CrateItem(id: uri, title: title, artist: artist, cover: .media(rep), uri: uri,
                                   added: data.albumAdded[id], played: played))
            seenURIs.insert(uri)
            seenNames.insert("\(title)|\(artist)".lowercased())
        }
        for (index, r) in nowPlaying.recent.enumerated() {
            if let uri = r.albumURI, seenURIs.contains(uri) { continue }
            if seenNames.contains("\(r.title)|\(r.artist)".lowercased()) { continue }
            // Older entries have no date: keep their order, ahead of nothing newer.
            let played = r.lastPlayed ?? Date(timeIntervalSince1970: 86_400 - Double(index))
            items.append(CrateItem(id: r.key, title: r.title, artist: r.artist,
                                   cover: .file(ArtworkStore.shared.url(forFile: r.artworkFile)),
                                   uri: r.albumURI, added: nil, played: played))
        }
        return items
    }

    private var centeredItem: CrateItem? {
        items.indices.contains(centeredIndex) ? items[centeredIndex] : nil
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if shelf == .library && !spotify.canReadLibrary {
            EmptyShelf(symbol: "lock.open",
                       title: "Allow access to your library",
                       message: "Vinyl needs one more permission to show the albums saved in your Spotify library. Reconnect Spotify to grant it.") {
                Button {
                    Task {
                        await spotify.connect()
                        library.reset()
                        await library.loadMore()
                    }
                } label: {
                    Label("Reconnect Spotify", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.12, green: 0.73, blue: 0.33))
            }
        } else if shelf == .music && music.phase == .needsPermission {
            EmptyShelf(symbol: "music.note.house", title: "Your music, on the shelf",
                       message: "Vinyl needs access to the Music library on this iPhone, including songs synced from your Mac.") {
                Button("Allow Access to Music") { Task { await music.requestAccess() } }
                    .buttonStyle(.borderedProminent)
            }
        } else if shelf == .music && music.phase == .denied {
            EmptyShelf(symbol: "lock", title: "Music access is off",
                       message: "Allow Vinyl to read your Music library in Settings.") {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if items.isEmpty {
            emptyState
        } else if landscape {
            // The shelf takes the whole screen; the title and the Play / Songs
            // buttons float over its lower edge.
            ZStack(alignment: .bottom) {
                carousel
                    .frame(maxHeight: .infinity)
                    .padding(.bottom, 62)
                    .ignoresSafeArea(edges: .top)
                if let item = centeredItem {
                    landscapeCaption(for: item)
                }
            }
        } else {
            VStack(spacing: 0) {
                carousel
                    .frame(maxHeight: .infinity)

                if let item = centeredItem {
                    caption(for: item)
                        .padding(.bottom, 28)
                }
            }
        }
    }

    private var carousel: some View {
        ShelfCarousel(
            items: items,
            motion: motion,
            openID: openItem?.id,
            playingURI: nowPlaying.now.state == .playing ? nowPlaying.now.track?.albumURI : nil,
            namespace: covers,
            reduceMotion: reduceMotion,
            open: openDetail
        )
    }

    private func landscapeCaption(for item: CrateItem) -> some View {
        HStack(alignment: .bottom, spacing: 16) {
            Button {
                Task {
                    guard let uri = item.uri else {
                        nowPlaying.notice = "Play this album once more and Vinyl will be able to start it from here."
                        return
                    }
                    if await nowPlaying.playAlbum(uri: uri) { dismiss() }
                }
            } label: {
                Label("Play", systemImage: "play.fill").font(.subheadline.weight(.semibold)).frame(minWidth: 70)
            }
            .buttonStyle(.borderedProminent)
            .tint(.white)
            .foregroundStyle(.black)
            .controlSize(.regular)

            VStack(spacing: 2) {
                Text(item.title).font(.headline.weight(.bold)).lineLimit(1)
                Text(item.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            .truncationMode(.tail)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .id(item.id)
            .transition(.opacity)

            Button { openDetail(item) } label: {
                Label("Songs", systemImage: "list.bullet").font(.subheadline.weight(.semibold)).frame(minWidth: 70)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .liquidGlass(in: Capsule())
        }
        .animation(.easeOut(duration: 0.18), value: item.id)
        .padding(.horizontal, 24)
        .padding(.bottom, 10)
    }

    private var landscapeSearchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Albums or artists", text: $search)
                .focused($searchFocused)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: 380)
        .liquidGlass(in: Capsule())
    }

    @ViewBuilder
    private var emptyState: some View {
        if shelf == .library {
            if library.isLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = library.error {
                EmptyShelf(symbol: "exclamationmark.triangle", title: "Couldn't load your library", message: error) {
                    Button("Try Again") { Task { await library.loadMore() } }
                }
            } else if !search.isEmpty {
                EmptyShelf(symbol: "magnifyingglass", title: "No matches", message: "None of your saved albums match “\(search)”.")
            } else {
                EmptyShelf(symbol: "heart", title: "No saved albums", message: "Albums you save in Spotify show up here.")
            }
        } else if music.phase == .loading {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !search.isEmpty {
            EmptyShelf(symbol: "magnifyingglass", title: "No matches", message: "No album or artist matches “\(search)”.")
        } else {
            EmptyShelf(symbol: "square.stack", title: "Nothing here yet",
                       message: "Sync music from your Mac or add it in the Music app, and it shows up here.")
        }
    }

    private func caption(for item: CrateItem) -> some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text(item.title)
                    .font(.title2.weight(.bold))
                    .tracking(-0.3)
                Text(item.artist)
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(2)
            .truncationMode(.tail)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 30)
            .id(item.id)
            .transition(.opacity)

            HStack(spacing: 12) {
                Button {
                    Task {
                        guard let uri = item.uri else {
                            nowPlaying.notice = "Play this album once more and Vinyl will be able to start it from here."
                            return
                        }
                        if await nowPlaying.playAlbum(uri: uri) { dismiss() }
                    }
                } label: {
                    Label("Play", systemImage: "play.fill")
                        .font(.headline)
                        .frame(minWidth: 110)
                }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(.black)

                Button { openDetail(item) } label: {
                    Label("Songs", systemImage: "list.bullet")
                        .font(.headline)
                        .frame(minWidth: 110)
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
            .controlSize(.large)
        }
        .animation(.easeOut(duration: 0.18), value: item.id)
    }

    @ViewBuilder
    private var noticeBanner: some View {
        if let notice = nowPlaying.notice {
            Text(notice)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 12)
                .padding(.horizontal, 20)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: notice) {
                    try? await Task.sleep(nanoseconds: 4_500_000_000)
                    withAnimation { nowPlaying.notice = nil }
                }
        }
    }

    // MARK: Detail

    private func openDetail(_ item: CrateItem) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.88)) {
            openItem = item
        }
    }

    private func closeDetail() {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.9)) {
            openItem = nil
        }
    }
}

// MARK: - Shelf

/// Drives the shelf: 1:1 drag, momentum projected from the release velocity,
/// and an under-damped spring to the nearest album that starts from wherever
/// the shelf is on screen, so it can be caught mid-flight.
@MainActor
final class ShelfMotion: NSObject, ObservableObject {
    /// Index of the album in front; fractional while moving.
    @Published private(set) var position: CGFloat = 0 {
        didSet {
            let index = min(max(0, position.safeInt), max(0, count - 1))
            if index != lastCenter {
                lastCenter = index
                onCenterChange?(index)
            }
        }
    }
    var count = 0
    /// Called when a different album comes to the front (not every frame).
    var onCenterChange: ((Int) -> Void)?
    private var lastCenter = 0

    private var velocity: CGFloat = 0 // albums per second
    private var target: CGFloat = 0
    private var link: CADisplayLink?
    private var dragOrigin: CGFloat?
    private var samples: [(time: CFTimeInterval, position: CGFloat)] = []

    // Momentum interactions earn a little bounce (damping 0.86, response 0.42 s).
    private let response: Double = 0.42
    private let damping: Double = 0.86

    func jump(to index: CGFloat) {
        stop()
        position = index
    }

    /// Touch-down: catch the shelf exactly where it is.
    func dragChanged(byAlbums delta: CGFloat) {
        if dragOrigin == nil {
            stop()
            dragOrigin = position
            samples = []
        }
        let raw = (dragOrigin ?? 0) - delta
        position = rubberBanded(raw)
        let now = CACurrentMediaTime()
        samples.append((now, position))
        samples.removeAll { now - $0.time > 0.1 }
    }

    func dragEnded() {
        dragOrigin = nil
        var v: CGFloat = 0
        if let first = samples.first, let last = samples.last, last.time > first.time {
            v = (last.position - first.position) / CGFloat(last.time - first.time)
        }
        // Apple's projection (deceleration 0.998): where a flick would come to rest.
        let projected = position + v * 0.998 / (1 - 0.998) / 1000
        settle(on: projected.rounded(), velocity: v)
    }

    /// Glide to an album (taps, accessibility).
    func go(to index: Int) {
        settle(on: CGFloat(index), velocity: velocity)
    }

    private func settle(on index: CGFloat, velocity v: CGFloat) {
        target = min(max(0, index), CGFloat(max(0, count - 1)))
        velocity = v
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stop() {
        link?.invalidate()
        link = nil
        velocity = 0
    }

    @objc private func step(_ link: CADisplayLink) {
        let dt = min(1.0 / 30, link.targetTimestamp - link.timestamp)
        let stiffness = pow(2 * .pi / response, 2)
        let friction = 4 * .pi * damping / response
        // A few sub-steps keep the spring stable at any frame rate.
        var x = Double(position), v = Double(velocity)
        let t = Double(target)
        for _ in 0..<4 {
            let h = dt / 4
            v += (-stiffness * (x - t) - friction * v) * h
            x += v * h
        }
        if abs(x - t) < 0.0005 && abs(v) < 0.005 {
            position = target
            stop()
        } else {
            position = CGFloat(x)
            velocity = CGFloat(v)
        }
    }

    /// Past either end the shelf resists progressively instead of stopping dead.
    private func rubberBanded(_ value: CGFloat) -> CGFloat {
        let upper = CGFloat(max(0, count - 1))
        func band(_ over: CGFloat) -> CGFloat { over * 1.2 * 0.55 / (1.2 + 0.55 * over) }
        if value < 0 { return -band(-value) }
        if value > upper { return upper + band(value - upper) }
        return value
    }
}

struct ShelfCarousel: View {
    let items: [CrateItem]
    @ObservedObject var motion: ShelfMotion
    let openID: String?
    let playingURI: String?
    let namespace: Namespace.ID
    let reduceMotion: Bool
    let open: (CrateItem) -> Void

    var body: some View {
        GeometryReader { geo in
            // A first layout pass can be zero-sized; never divide by it.
            // Wide and short (a phone on its side): as tall as the shelf allows.
            let sideways = geo.size.width > geo.size.height * 1.2
            let size = max(1, sideways
                ? min(geo.size.height * 0.80, geo.size.width * 0.40, 560)
                : min(geo.size.height * 0.62, geo.size.width * 0.62, 520))
            let position = motion.position.isFinite ? motion.position : 0
            // Past the neighbours, albums sit 0.2 sleeves apart; build only as
            // many as reach the screen edge (they fade out by 6.5 anyway).
            let reach = min(6, max(0, ((geo.size.width / 2 - size * 0.62) / (size * 0.2)).safeInt) + 2)
            let low = max(0, position.rounded(.down).safeInt - reach)
            let high = min(items.count - 1, position.rounded(.up).safeInt + reach)
            ZStack {
                if low <= high {
                    ForEach(low...high, id: \.self) { index in
                        let item = items[index]
                        let offset = CGFloat(index) - position
                        ShelfCover(item: item, size: size, playing: item.uri != nil && item.uri == playingURI)
                            .matchedGeometryEffect(id: item.id, in: namespace, isSource: openID != item.id)
                            .opacity(openID == item.id ? 0 : 1)
                            .modifier(ShelfPlacement(offset: offset, size: size, flat: reduceMotion))
                            .zIndex(-Double(abs(offset)))
                            .onTapGesture {
                                if abs(offset) < 0.5 { open(item) } else { motion.go(to: index) }
                            }
                            .accessibilityHidden(abs(offset) >= 0.5)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in motion.dragChanged(byAlbums: value.translation.width / max(1, size * 1.1)) }
                    .onEnded { _ in motion.dragEnded() }
            )
            .sensoryFeedback(.selection, trigger: position.safeInt)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(currentLabel)
            .accessibilityAdjustableAction { direction in
                let index = position.safeInt + (direction == .increment ? 1 : -1)
                motion.go(to: min(max(0, index), items.count - 1))
            }
        }
    }

    private var currentLabel: String {
        let index = min(items.count - 1, max(0, motion.position.safeInt))
        guard items.indices.contains(index) else { return "Shelf" }
        return "\(items[index].title) by \(items[index].artist), \(index + 1) of \(items.count)"
    }
}

/// Where an album stands on the shelf: facing you in front, turned on edge
/// and stacked toward the sides, like browsing a record store bin.
struct ShelfPlacement: ViewModifier {
    let offset: CGFloat
    let size: CGFloat
    let flat: Bool

    func body(content: Content) -> some View {
        let clamped = min(max(offset, -1), 1)
        let side = abs(offset) <= 1 ? offset * size * 0.62 : (offset > 0 ? 1 : -1) * (size * 0.62 + (abs(offset) - 1) * size * 0.2)
        let scale = 1 - 0.14 * min(abs(offset), 1)
        let fade = max(0, min(1, 6.5 - abs(offset)))
        if flat {
            // Reduce Motion: no 3D turn, just a calm row.
            content
                .scaleEffect(scale)
                .offset(x: offset * size * 0.8)
                .opacity(fade)
        } else {
            content
                .rotation3DEffect(.degrees(-clamped * 64), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .scaleEffect(scale)
                .offset(x: side)
                .opacity(fade)
        }
    }
}

/// A sleeve on the shelf, with a soft reflection on the shelf's gloss.
struct ShelfCover: View {
    let item: CrateItem
    let size: CGFloat
    let playing: Bool

    var body: some View {
        let bleed = size * 0.1 // room for the shadow inside the flattened layer
        VStack(spacing: 3) {
            sleeve
                .shadow(color: .black.opacity(0.45), radius: size * 0.04, y: size * 0.025)
            sleeve
                .scaleEffect(x: 1, y: -1)
                .frame(height: size * 0.32, alignment: .bottom)
                .clipped()
                .mask(LinearGradient(colors: [.black.opacity(0.28), .clear], startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(width: size, height: size * 1.32 + 3, alignment: .top)
        // Drawn once into a single layer: the shelf then only moves, turns and
        // fades that layer, instead of re-blurring the shadow and re-masking
        // the reflection of every album on every frame.
        .padding(bleed)
        .drawingGroup()
        .padding(-bleed)
        .overlay(alignment: .top) {
            // Kept outside the flattened layer: it animates and uses a material.
            if playing {
                Image(systemName: "waveform")
                    .symbolEffect(.variableColor.iterative)
                    .font(.system(size: max(14, size * 0.05), weight: .bold))
                    .padding(size * 0.03)
                    .background(.ultraThinMaterial, in: Circle())
                    .padding(size * 0.03)
                    .frame(width: size, height: size, alignment: .bottomTrailing)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(item.title) by \(item.artist)")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the album")
        .offset(y: size * 0.16)
    }

    private var sleeve: some View {
        CoverImage(cover: item.cover)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.012, style: .continuous))
            .overlay(
                // Light catching the top edge of the card.
                RoundedRectangle(cornerRadius: size * 0.012, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
            )
    }
}

/// The room behind the shelf takes the colours of the album in front.
struct Backdrop: View {
    let item: CrateItem?

    var body: some View {
        // The cover is an overlay on a plain black base: a scaled-to-fill image
        // sizes its parent to its own pixels, which made the whole crate (and
        // the album sheet) wider than the screen.
        Color.black
            .overlay {
                if let item {
                    CoverImage(cover: item.cover)
                        .scaledToFill()
                        .blur(radius: 80, opaque: true)
                        .saturation(1.3)
                        .opacity(0.75)
                        .id(item.id)
                        .transition(.opacity)
                }
            }
            .overlay {
                LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
            }
            .clipped()
            .animation(.easeInOut(duration: 0.5), value: item?.id)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

// MARK: - Album detail

/// The album opened out of the shelf: cover, details and its songs.
/// Tap a song to play from there. Drag the cover down (or tap outside) to
/// put it back; it returns to its place on the shelf.
struct AlbumDetailView: View {
    @EnvironmentObject private var nowPlaying: NowPlayingService
    let item: CrateItem
    let namespace: Namespace.ID
    let close: () -> Void
    /// Playback started; the crate can step aside.
    let played: () -> Void

    @State private var detail: AlbumDetail?
    @State private var loadError: String?
    @State private var drag: CGFloat = 0
    @State private var starting: String?

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 640
            // A phone on its side is only ~390 pt tall: a tighter card.
            let short = geo.size.height < 500
            let cardPad: CGFloat = short ? 14 : (wide ? 34 : 18)
            let cardMaxHeight: CGFloat = short ? geo.size.height - 20 : (wide ? min(geo.size.height - 40, 760) : geo.size.height * 0.86)
            let coverSize = short
                ? max(110, min(cardMaxHeight - cardPad * 2 - 108, geo.size.width * 0.3))
                : (wide ? min(geo.size.height * 0.62, geo.size.width * 0.36) : min(geo.size.width * 0.5, 210))
            ZStack {
                // Dim to focus; tapping the dimmed area puts the album back.
                Color.black.opacity(0.5 * Double(1 - min(1, drag / 400)))
                    .ignoresSafeArea()
                    .onTapGesture(perform: close)

                Group {
                    if wide {
                        HStack(alignment: .top, spacing: short ? 22 : 36) {
                            header(coverSize: coverSize, compact: short)
                                .frame(width: coverSize)
                            // The close button sits at the top right: start below it.
                            songs.padding(.top, short ? 34 : 40)
                        }
                    } else {
                        VStack(spacing: 18) {
                            header(coverSize: coverSize, compact: false)
                            songs
                        }
                    }
                }
                .padding(cardPad)
                .frame(maxWidth: wide ? 1000 : min(geo.size.width - 32, 420),
                       maxHeight: cardMaxHeight)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .frame(width: 34, height: 34)
                            .background(.thinMaterial, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .padding(14)
                    .accessibilityLabel("Close")
                }
                .padding(short ? 10 : (wide ? 30 : 16))
                .offset(y: drag)
            }
        }
        .task(id: item.id) { await load() }
    }

    private func header(coverSize: CGFloat, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 14) {
            CoverImage(cover: item.cover)
                .frame(width: coverSize, height: coverSize)
                .clipShape(RoundedRectangle(cornerRadius: coverSize * 0.012, style: .continuous))
                .matchedGeometryEffect(id: item.id, in: namespace)
                .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
                .gesture(dismissDrag)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(detail?.title ?? item.title)
                    .font((compact ? Font.title3 : Font.title).weight(.bold))
                    .tracking(-0.4)
                    .lineLimit(compact ? 1 : 2)
                Text(detail?.artist ?? item.artist)
                    .font(compact ? .subheadline : .title3)
                    .foregroundStyle(.secondary)
                    .lineLimit(compact ? 1 : 2)
                if let summary, !compact {
                    Text(summary)
                        .font(.footnote)
                        .foregroundStyle(.tertiary)
                        .padding(.top, 2)
                }
            }
            Button {
                play(from: nil)
            } label: {
                Label(starting == "" ? "Starting…" : (compact ? "Play" : "Play Album"), systemImage: "play.fill")
                    .font(compact ? .subheadline.weight(.semibold) : .headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(compact ? .regular : .large)
            .tint(.white)
            .foregroundStyle(.black)
            .disabled(item.uri == nil || starting != nil)
        }
    }

    @ViewBuilder
    private var songs: some View {
        if let detail {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    let multiDisc = Set(detail.tracks.map(\.disc)).count > 1
                    ForEach(Array(detail.tracks.enumerated()), id: \.element.id) { index, track in
                        if multiDisc && (index == 0 || detail.tracks[index - 1].disc != track.disc) {
                            Text("Disc \(track.disc)")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.top, index == 0 ? 0 : 14)
                                .padding(.bottom, 4)
                                .padding(.horizontal, 12)
                        }
                        Button { play(from: track.id) } label: {
                            TrackRow(track: track,
                                     current: nowPlaying.now.track?.id == track.id,
                                     playing: nowPlaying.now.state == .playing,
                                     starting: starting == track.id)
                        }
                        .buttonStyle(RowPressStyle())
                        .disabled(starting != nil)
                    }
                }
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
        } else if let loadError {
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle").font(.title2).foregroundStyle(.secondary)
                Text(loadError).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Try Again") { Task { await load() } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var summary: String? {
        guard let detail else { return nil }
        let minutes = Int(detail.tracks.reduce(0) { $0 + $1.duration } / 60)
        let songs = "\(detail.tracks.count) song\(detail.tracks.count == 1 ? "" : "s")"
        return [detail.year, songs, "\(minutes) min"].compactMap { $0 }.joined(separator: " · ")
    }

    /// Follows the finger down 1:1 (resisting upward); decides on release
    /// from where the gesture was heading, not just where it stopped.
    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                let y = value.translation.height
                drag = y >= 0 ? y : -(-y * 0.55 * 60 / (60 + 0.55 * -y))
            }
            .onEnded { value in
                if value.predictedEndTranslation.height > 220 {
                    close()
                } else {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { drag = 0 }
                }
            }
    }

    private func load() async {
        loadError = nil
        guard let uri = item.uri else {
            loadError = "Play this album once more and Vinyl will be able to list its songs."
            return
        }
        do {
            detail = try await nowPlaying.albumDetail(uri: uri)
            if detail == nil { loadError = "This album isn't in your Apple Music library any more." }
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func play(from trackID: String?) {
        guard let uri = item.uri, starting == nil else { return }
        starting = trackID ?? ""
        Task {
            let ok = await nowPlaying.playAlbum(uri: uri, startingAt: trackID)
            starting = nil
            if ok { played() }
        }
    }
}

struct TrackRow: View {
    let track: AlbumTrack
    let current: Bool
    let playing: Bool
    let starting: Bool

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                if starting {
                    ProgressView().controlSize(.small)
                } else if current {
                    Image(systemName: "waveform")
                        .symbolEffect(.variableColor.iterative, isActive: playing)
                        .foregroundStyle(.primary)
                } else {
                    Text("\(track.number)")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(track.title)
                    .fontWeight(current ? .semibold : .regular)
                    .lineLimit(1)
                if let artist = track.artist {
                    Text(artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            Text(Scrubber.format(track.duration))
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Plays the album from this song")
    }
}

/// Highlights on touch-down, not on release.
struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.white.opacity(configuration.isPressed ? 0.14 : 0))
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Covers

/// Loads covers once and keeps them in memory while you browse: from the
/// artwork cache on disk, or from Spotify.
@MainActor
final class CoverCache {
    static let shared = CoverCache()
    private let cache = NSCache<NSURL, UIImage>()

    init() {
        cache.countLimit = 200
        mediaCache.countLimit = 200
    }

    private let mediaCache = NSCache<NSString, UIImage>()

    func cached(_ url: URL) -> UIImage? { cache.object(forKey: url as NSURL) }
    func cached(key: String) -> UIImage? { mediaCache.object(forKey: key as NSString) }

    /// Cover of a song in the Music library, decoded off the main thread.
    func load(_ item: MPMediaItem, key: String) async -> UIImage? {
        if let hit = cached(key: key) { return hit }
        let artwork = item.artwork
        let image: UIImage? = await Task.detached(priority: .userInitiated) {
            artwork?.image(at: CGSize(width: 600, height: 600))
        }.value
        if let image { mediaCache.setObject(image, forKey: key as NSString) }
        return image
    }

    func load(_ url: URL) async -> UIImage? {
        if let hit = cached(url) { return hit }
        let image: UIImage? = await Task.detached(priority: .userInitiated) {
            let data: Data?
            if url.isFileURL {
                data = try? Data(contentsOf: url)
            } else {
                data = try? await URLSession.shared.data(from: url).0
            }
            return data.flatMap { UIImage(data: $0)?.preparingThumbnail(of: CGSize(width: 600, height: 600)) }
        }.value
        if let image { cache.setObject(image, forKey: url as NSURL) }
        return image
    }
}

struct CoverImage: View {
    let cover: CrateItem.Cover
    @State private var image: UIImage?

    private var url: URL? {
        switch cover {
        case .file(let url): return url
        case .remote(let url): return url
        case .media: return nil
        }
    }

    private var mediaKey: String? {
        if case .media(let item) = cover {
            return "m\(item.albumPersistentID)-\(item.persistentID)"
        }
        return nil
    }

    var body: some View {
        ZStack {
            if let image = image ?? url.flatMap({ CoverCache.shared.cached($0) }) ?? mediaKey.flatMap({ CoverCache.shared.cached(key: $0) }) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Color(white: 0.16)
                    Image(systemName: "record.circle")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task(id: url?.absoluteString ?? mediaKey) {
            if case .media(let item) = cover, let mediaKey {
                image = await CoverCache.shared.load(item, key: mediaKey)
            } else if let url {
                image = await CoverCache.shared.load(url)
            }
        }
    }
}

struct EmptyShelf<Actions: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder var actions: () -> Actions

    init(symbol: String, title: String, message: String, @ViewBuilder actions: @escaping () -> Actions) {
        self.symbol = symbol
        self.title = title
        self.message = message
        self.actions = actions
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            actions()
                .padding(.top, 6)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EmptyShelf where Actions == EmptyView {
    init(symbol: String, title: String, message: String) {
        self.init(symbol: symbol, title: title, message: message) { EmptyView() }
    }
}

// MARK: - Spotify library

/// Saved albums, fetched a page at a time and kept for the session.
@MainActor
final class SpotifyLibrary: ObservableObject {
    static let shared = SpotifyLibrary()

    @Published private(set) var albums: [SpotifyAlbum] = []
    @Published private(set) var total: Int?
    @Published private(set) var isLoading = false
    @Published var error: String?

    private var nextOffset = 0
    private let pageSize = 50

    var hasMore: Bool { total.map { nextOffset < $0 } ?? true }

    func reset() {
        albums = []
        total = nil
        nextOffset = 0
        error = nil
    }

    func loadMore() async {
        guard !isLoading, hasMore else { return }
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            let page = try await SpotifyAPI.shared.savedAlbums(offset: nextOffset, limit: pageSize)
            let known = Set(albums.map(\.id))
            albums += page.albums.filter { !known.contains($0.id) }
            total = page.total
            nextOffset += pageSize
        } catch SpotifyAPIError.forbidden(let message) where message.localizedCaseInsensitiveContains("scope") {
            // The login predates library access.
            error = "Spotify didn't allow Vinyl to read your library. Reconnect Spotify in Settings and try again."
        } catch {
            self.error = error.localizedDescription
        }
    }
}


/// Toolbar glyphs: iOS 26 draws its own Liquid Glass behind toolbar buttons;
/// older systems get a frosted capsule.
struct GlassFallback: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else {
            content
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: Capsule())
        }
    }
}

/// The search field sits at the bottom on iPhone, which doesn't fit in landscape:
/// there it goes on top.
struct CrateSearch: ViewModifier {
    @Binding var text: String
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @ViewBuilder
    func body(content: Content) -> some View {
        if verticalSizeClass == .compact {
            content   // landscape: a floating field, opened from the toolbar
        } else {
            content.searchable(text: $text, prompt: "Albums or artists")
        }
    }
}

extension Double {
    /// Rounded to the nearest whole number; 0 for NaN or infinity (which would
    /// otherwise trap in `Int(_:)`).
    var safeInt: Int {
        guard isFinite, abs(self) < 1_000_000 else { return 0 }
        return Int(rounded())
    }
}

extension CGFloat {
    /// Same as `Double.safeInt`: 0 for NaN or infinity instead of trapping.
    var safeInt: Int { Double(self).safeInt }
}

extension View {
    /// Liquid Glass on iOS 26 (when built with the iOS 26 SDK), a frosted
    /// material before that.
    @ViewBuilder
    func liquidGlass<S: Shape>(in shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
        #else
        self.background(.ultraThinMaterial, in: shape)
        #endif
    }
}
