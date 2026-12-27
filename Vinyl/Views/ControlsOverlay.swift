import SwiftUI

/// Transport keys only: PLAY on the left, previous and next on the right, like
/// a little deck. Appears on tap, hides itself. Previous and next play the
/// record-change animation (the needle lifts, the record and sleeve slide away,
/// the next ones come in and the needle goes back down).
struct ControlsOverlay: View {
    @EnvironmentObject private var nowPlaying: NowPlayingService
    let visible: Bool
    let skip: (SwipeDirection) -> Void
    /// Any touch here keeps the overlay up a little longer.
    let interacted: () -> Void

    var body: some View {
        VStack {
            Spacer()
            HStack(alignment: .top) {
                VStack(spacing: 7) {
                    Button {
                        interacted()
                        Haptics.lift()
                        Task { await nowPlaying.perform(.toggle) }
                    } label: {
                        Image(systemName: playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .frame(width: 66, height: 46)
                    }
                    .buttonStyle(DeckKeyStyle())
                    .accessibilityLabel(playing ? "Pause" : "Play")
                    Text(playing ? "PAUSE" : "PLAY")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.4)
                        .foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                HStack(spacing: 12) {
                    Button {
                        interacted()
                        skip(.previous)
                    } label: {
                        Image(systemName: "backward.end.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 58, height: 46)
                    }
                    .buttonStyle(DeckKeyStyle())
                    .accessibilityLabel("Previous")
                    Button {
                        interacted()
                        skip(.next)
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 58, height: 46)
                    }
                    .buttonStyle(DeckKeyStyle())
                    .accessibilityLabel("Next")
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 30)
            .disabled(nowPlaying.now.track == nil && nowPlaying.activeSource == nil && !nowPlaying.hasAnySource)
        }
        .foregroundStyle(.white)
    }

    private var playing: Bool { nowPlaying.now.state == .playing }
}

/// A dark, slightly raised key that sinks when pressed.
struct DeckKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .foregroundStyle(.white.opacity(pressed ? 0.7 : 0.95))
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(LinearGradient(colors: pressed ? [Color(white: 0.13), Color(white: 0.17)]
                                                         : [Color(white: 0.27), Color(white: 0.15)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(pressed ? 0.05 : 0.2), .black.opacity(0.45)],
                                                         startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.55), radius: pressed ? 1 : 5, y: pressed ? 1 : 3)
            }
            .offset(y: pressed ? 1.5 : 0)
            .animation(.easeOut(duration: 0.1), value: pressed)
    }
}

/// A progress bar you can drag to seek.
struct Scrubber: View {
    @EnvironmentObject private var nowPlaying: NowPlayingService
    let duration: TimeInterval
    let interacted: () -> Void
    @State private var scrubbing: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let position = scrubbing ?? min(duration, nowPlaying.now.position(at: context.date))
            VStack(spacing: 6) {
                GeometryReader { geo in
                    let fraction = duration > 0 ? position / duration : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.22))
                        Capsule().fill(.white).frame(width: max(4, geo.size.width * fraction))
                    }
                    .frame(height: scrubbing == nil ? 5 : 9)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                interacted()
                                scrubbing = min(max(0, value.location.x / geo.size.width), 1) * duration
                            }
                            .onEnded { _ in
                                if let target = scrubbing {
                                    Task {
                                        await nowPlaying.seek(to: target)
                                        scrubbing = nil
                                    }
                                }
                            }
                    )
                }
                .frame(height: 18)
                .animation(.easeOut(duration: 0.15), value: scrubbing == nil)
                HStack {
                    Text(Self.format(position))
                    Spacer()
                    Text("-" + Self.format(max(0, duration - position)))
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Song position")
        .accessibilityValue(Self.format(nowPlaying.now.position()))
    }

    static func format(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
