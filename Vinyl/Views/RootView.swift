import SwiftUI
import UIKit

/// Full screen, always on: the scene, plus controls that appear on tap.
struct RootView: View {
    @EnvironmentObject private var prefs: Preferences
    @EnvironmentObject private var nowPlaying: NowPlayingService
    @EnvironmentObject private var spotify: SpotifyAuth
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Sheet: String, Identifiable {
        case settings, crate, library
        var id: String { rawValue }
    }

    @State private var showControls = false
    @State private var sheet: Sheet?
    @State private var hideTask: Task<Void, Never>?
    @State private var shift = CGSize.zero
    @State private var swipeOffset: CGFloat = 0
    @State private var swiping = false
    @State private var armUp = false
    @State private var stageWidth: CGFloat = 400
    @State private var isLandscape = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            stage
                .environment(\.sceneSwipe, SceneSwipe(offset: swipeOffset, width: stageWidth, armUp: armUp))
                // The web-rendered scenes draw their own background, so they move whole.
                .modifier(WholeStageSwipe(active: prefs.scene.usesRenderer,
                                          swipe: SceneSwipe(offset: swipeOffset, width: stageWidth, armUp: armUp)))
                .offset(prefs.pixelShift ? shift : .zero)
                .ignoresSafeArea()

            if prefs.showClock {
                ClockView()
                    .offset(prefs.pixelShift ? shift : .zero)
                    .allowsHitTesting(false)
            }

            // Dimming veil for night-time / bedside use.
            Color.black
                .opacity(prefs.dimming)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            if !nowPlaying.hasAnySource {
                OnboardingCard(openSettings: { sheet = .settings })
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            }

            // Only while shown: hidden, it still ticked its progress bar (and the
            // blur behind it) twice a second.
            // Portrait: the keys stay on screen. Landscape: just the record and
            // sleeve, driven by swipes.
            if !isLandscape {
                ControlsOverlay(visible: true,
                                skip: { commitSwipe($0) },
                                interacted: scheduleHide)
                .transition(.opacity)
            }

            if let notice = nowPlaying.notice {
                NoticeBanner(text: notice)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: notice) {
                        try? await Task.sleep(nanoseconds: 4_500_000_000)
                        withAnimation { nowPlaying.notice = nil }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: isLandscape)
        .animation(.easeInOut(duration: 0.3), value: nowPlaying.notice)
        .animation(.easeInOut(duration: 0.3), value: nowPlaying.hasAnySource)
        .contentShape(Rectangle())
        .onTapGesture { toggleControls() }
        // Swipe left for the next song, right for the previous one. The record
        // follows your finger; let go past the threshold and it slides away.
        .gesture(
            DragGesture(minimumDistance: 16)
                .onChanged { value in
                    guard !swiping else { return }
                    let dx = value.translation.width, dy = value.translation.height
                    guard abs(dx) > abs(dy) * 1.2 else { return }
                    swipeOffset = dx * 0.85
                }
                .onEnded { value in
                    guard !swiping else { return }
                    let dx = value.translation.width, dy = value.translation.height
                    let flung = abs(value.predictedEndTranslation.width) > 240
                    if abs(dx) > abs(dy) * 1.5, abs(dx) > 90 || (abs(dx) > 40 && flung) {
                        commitSwipe(dx < 0 ? .next : .previous)
                    } else if abs(dy) > abs(dx) * 1.5, dy < -90 || value.predictedEndTranslation.height < -260 {
                        // Swipe up: the crate comes up from below.
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { swipeOffset = 0 }
                        sheet = .crate
                    } else {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { swipeOffset = 0 }
                    }
                }
        )
        .onReceive(NotificationCenter.default.publisher(for: .vinylOpenCrate)) { _ in sheet = .crate }
        .onReceive(NotificationCenter.default.publisher(for: .vinylSwipe)) { note in
            let forward = (note.userInfo?["forward"] as? Bool) ?? true // swiped left
            commitSwipe(forward ? .next : .previous)
        }
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        stageWidth = geo.size.width
                        isLandscape = geo.size.width > geo.size.height
                    }
                    .onChange(of: geo.size) { _, size in
                        stageWidth = size.width
                        isLandscape = size.width > size.height
                    }
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .sheet(item: presented(.settings)) { _ in
            SettingsView()
                .environmentObject(prefs)
                .environmentObject(nowPlaying)
                .environmentObject(spotify)
        }
        .fullScreenCover(item: presented(.library)) { _ in
            LibraryView()
                .environmentObject(prefs)
                .environmentObject(nowPlaying)
        }
        // The shelf gets the whole screen.
        .fullScreenCover(item: presented(.crate)) { _ in
            CrateView()
                .environmentObject(prefs)
                .environmentObject(nowPlaying)
                .environmentObject(spotify)
        }
        .onAppear {
            applyPhase(scenePhase)
            prefs.hasLaunchedBefore = true
        }
        .onChange(of: scenePhase) { _, phase in applyPhase(phase) }
        .onChange(of: prefs.liveActivity) { _, _ in LiveActivityController.shared.scheduleSync() }
        .onChange(of: prefs.musicLiveActivity) { _, _ in LiveActivityController.shared.scheduleSync() }
        .onChange(of: prefs.keepAwake) { _, _ in applyPhase(scenePhase) }
        .task { await runPixelShift() }
    }

    @ViewBuilder
    private var stage: some View {
        if prefs.scene.usesRenderer {
            RendererView(
                payload: RendererPayload.make(scene: prefs.scene, prefs: prefs, nowPlaying: nowPlaying, reduceMotion: reduceMotion),
                paused: scenePhase != .active
            )
        } else {
            SleeveSceneView()
        }
    }

    /// The needle lifts to its rest, the record and sleeve slide out, the next
    /// ones slide in from the other side, and the needle comes back down.
    /// (Swiped left or pressed next: the old pair leaves to the left.)
    private func commitSwipe(_ direction: SwipeDirection) {
        guard !swiping, nowPlaying.now.track != nil else {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { swipeOffset = 0 }
            return
        }
        swiping = true
        let exit: CGFloat = direction == .next ? -1 : 1
        let wasPlaying = nowPlaying.now.state == .playing
        Task { @MainActor in
            defer { swiping = false }
            let far = max(stageWidth, 300) * 1.15

            if reduceMotion {
                _ = await nowPlaying.skip(direction)
                swipeOffset = 0
                return
            }

            // 1. Needle up and away, record slowing, pair sliding off.
            Haptics.lift()
            armUp = true
            if wasPlaying { Task { await nowPlaying.perform(.pause) } }
            withAnimation(.easeIn(duration: 0.3).delay(0.12)) { swipeOffset = exit * far }
            try? await Task.sleep(nanoseconds: 520_000_000)

            // 2. Next song, while the deck is empty (its text fades in place).
            let changed = await nowPlaying.skip(direction)

            // 3. The next pair comes in from the other side and settles.
            if changed {
                var jump = Transaction()
                jump.disablesAnimations = true
                withTransaction(jump) { swipeOffset = -exit * far }
                try? await Task.sleep(nanoseconds: 40_000_000)
            }
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) { swipeOffset = 0 }
            try? await Task.sleep(nanoseconds: 560_000_000)

            // 4. Needle down on the record; it starts to turn and play.
            armUp = false
            Haptics.drop(intensity: 0.8)
            if wasPlaying { await nowPlaying.perform(.play) }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    private func presented(_ kind: Sheet) -> Binding<Sheet?> {
        Binding(get: { sheet == kind ? kind : nil }, set: { sheet = $0 })
    }

    private func applyPhase(_ phase: ScenePhase) {
        let active = phase == .active
        UIApplication.shared.isIdleTimerDisabled = active && prefs.keepAwake
        nowPlaying.setActive(phase != .background)
        if active {
            nowPlaying.pollSpotifySoon()
            LiveActivityController.shared.scheduleSync()
        }
    }

    private func toggleControls() {
        showControls.toggle()
        if showControls { scheduleHide() }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            showControls = false
        }
    }

    /// Moves everything a few points every few minutes so static parts
    /// (sleeve edges, clock) don't burn into OLED screens.
    private func runPixelShift() async {
        let offsets: [CGSize] = [.zero, CGSize(width: 4, height: -3), CGSize(width: -3, height: 4),
                                 CGSize(width: 5, height: 3), CGSize(width: -4, height: -4), CGSize(width: 2, height: 5)]
        var index = 0
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 180_000_000_000)
            index = (index + 1) % offsets.count
            withAnimation(.easeInOut(duration: 2)) { shift = offsets[index] }
        }
    }
}

// MARK: - Clock

struct ClockView: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 2) {
                Text(context.date, format: .dateTime.hour().minute())
                    .font(.system(size: 54, weight: .thin, design: .rounded))
                    .monospacedDigit()
                Text(context.date, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.system(size: 16, weight: .medium))
                    .opacity(0.7)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.4), radius: 6)
            .padding(.leading, 32)
            .padding(.top, 26)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Notice

struct NoticeBanner: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.top, 18)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
    }
}

// MARK: - First run

struct OnboardingCard: View {
    @EnvironmentObject private var prefs: Preferences
    @EnvironmentObject private var spotify: SpotifyAuth
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "record.circle")
                .font(.system(size: 40, weight: .light))
            Text("Put a record on")
                .font(.system(.title2, design: .serif).weight(.semibold))
            Text("Vinyl plays the music on this iPhone (including songs synced from your Mac), Apple Music, and shows Spotify from any device.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 340)
            VStack(spacing: 10) {
                Button {
                    Task { await spotify.connect() }
                } label: {
                    Label("Connect Spotify", systemImage: "dot.radiowaves.left.and.right")
                        .frame(maxWidth: 260)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.12, green: 0.73, blue: 0.33))

                Button {
                    Task {
                        if await AppleMusicSource.requestAccess() {
                            prefs.appleMusicEnabled = true
                        } else {
                            openSettings()
                        }
                    }
                } label: {
                    Label("Use my Music library", systemImage: "music.note")
                        .frame(maxWidth: 260)
                }
                .buttonStyle(.bordered)

                Button("More settings", action: openSettings)
                    .font(.footnote)
                    .padding(.top, 2)
            }
            .controlSize(.large)
            if let error = spotify.lastError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
        }
        .padding(28)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .padding(24)
    }
}

/// Moves the whole stage with a swipe (used only for the web-rendered scenes).
private struct WholeStageSwipe: ViewModifier {
    let active: Bool
    let swipe: SceneSwipe

    @ViewBuilder
    func body(content: Content) -> some View {
        if active { content.swipeEffect(swipe) } else { content }
    }
}
