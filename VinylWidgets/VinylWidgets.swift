import ActivityKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit

@main
struct VinylWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NowPlayingLiveActivity()
        NowPlayingWidget()
    }
}

// The Live Activity follows Apple Music's own: cover, title and artist, a thick
// progress bar with elapsed and remaining time, and a row of big transport
// keys. Where Apple has favourite and AirPlay (which an app can't offer here),
// Vinyl has shuffle and repeat.

struct NowPlayingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: VinylActivityAttributes.self) { context in
            MusicStyleView(state: context.state, isStale: context.isStale)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .activityBackgroundTint(Color.black.opacity(0.32))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    CoverArt(data: state.artwork, size: 46, corner: 10)
                        .padding(.leading, 2)
                }
                DynamicIslandExpandedRegion(.center) {
                    TitleLines(state: state)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    MiniDisc(state: state, size: 30)
                        .padding(.trailing, 2)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 4) {
                        TimeBar(state: state, isStale: context.isStale)
                        TransportKeys(state: state, scale: 0.72)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                CoverArt(data: state.artwork, size: 24, corner: 6)
            } compactTrailing: {
                MiniDisc(state: state, size: 22)
            } minimal: {
                CoverArt(data: state.artwork, size: 24, corner: 6)
            }
            .keylineTint(.white)
        }
    }
}

struct MusicStyleView: View {
    let state: VinylActivityAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                CoverArt(data: state.artwork, size: 58, corner: 12)
                TitleLines(state: state)
                    .frame(maxWidth: .infinity, alignment: .leading)
                MiniDisc(state: state, size: 32)
            }
            TimeBar(state: state, isStale: isStale)
            TransportKeys(state: state, scale: 0.9)
        }
        .foregroundStyle(.white)
    }
}

struct TitleLines: View {
    let state: VinylActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.title)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)
            Text(state.artist)
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
    }
}

struct CoverArt: View {
    let data: Data?
    let size: CGFloat
    let corner: CGFloat

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Color(white: 0.2)
                    Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundStyle(.white.opacity(0.5))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

/// Where Apple Music shows its level meter: a small record. (A Live Activity
/// can't hear the music or animate on its own, so the meter itself isn't
/// possible.)
struct MiniDisc: View {
    let state: VinylActivityAttributes.ContentState
    let size: CGFloat

    var body: some View {
        RecordBadge(artwork: state.artwork, size: size)
            // One turn (2 s, linear) every time the app sends an update: play,
            // pause, skip. Between updates a Live Activity can't animate.
            .rotationEffect(.degrees(Double(state.spin) * 360))
            .animation(state.isPlaying ? .linear(duration: 2) : nil, value: state.spin)
            .opacity(state.isPlaying ? 1 : 0.55)
    }
}

/// Thick bar with elapsed on the left and remaining on the right. While
/// playing it runs from the start time, so it moves without app updates.
struct TimeBar: View {
    let state: VinylActivityAttributes.ContentState
    let isStale: Bool

    private var running: Bool { state.isPlaying && state.duration > 0 && !isStale }

    var body: some View {
        HStack(spacing: 10) {
            elapsed
                .frame(width: 44, alignment: .leading)
            bar
                .frame(height: 10)
            remaining
                .frame(width: 50, alignment: .trailing)
        }
        .font(.system(size: 13, weight: .medium).monospacedDigit())
        .foregroundStyle(.white.opacity(0.55))
    }

    @ViewBuilder
    private var elapsed: some View {
        if running {
            Text(timerInterval: state.startedAt...state.endsAt, pauseTime: nil, countsDown: false, showsHours: false)
        } else {
            Text(Self.format(state.pausedPosition))
        }
    }

    @ViewBuilder
    private var remaining: some View {
        if running {
            Text("\u{2212}") + Text(timerInterval: state.startedAt...state.endsAt, pauseTime: nil, countsDown: true, showsHours: false)
        } else if state.duration > 0 {
            Text("\u{2212}" + Self.format(max(0, state.duration - state.pausedPosition)))
        } else {
            Text("")
        }
    }

    @ViewBuilder
    private var bar: some View {
        ZStack {
            Capsule().fill(.white.opacity(0.16))
            if state.duration > 0 {
                if running {
                    ProgressView(timerInterval: state.startedAt...state.endsAt, countsDown: false) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .progressViewStyle(.linear)
                    .tint(.white.opacity(0.62))
                    .scaleEffect(x: 1, y: 3.2)
                    .clipShape(Capsule())
                } else {
                    GeometryReader { geo in
                        Capsule()
                            .fill(.white.opacity(0.62))
                            .frame(width: geo.size.width * min(1, max(0, state.pausedPosition / state.duration)))
                    }
                }
            }
        }
    }

    static func format(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Shuffle, back, play/pause, forward, repeat.
struct TransportKeys: View {
    let state: VinylActivityAttributes.ContentState
    var scale: CGFloat = 1

    private var appleMusic: Bool { state.source == "Apple Music" }

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if appleMusic {
                    Button(intent: ToggleShuffleIntent()) {
                        Image(systemName: "shuffle")
                            .font(.system(size: 21 * scale, weight: .semibold))
                            .foregroundStyle(.white.opacity(state.shuffleOn ? 1 : 0.45))
                    }
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity)

            Button(intent: PreviousTrackIntent()) {
                Image(systemName: "backward.fill").font(.system(size: 30 * scale))
            }
            .frame(maxWidth: .infinity)

            Button(intent: TogglePlaybackIntent()) {
                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 42 * scale))
            }
            .frame(maxWidth: .infinity)

            Button(intent: NextTrackIntent()) {
                Image(systemName: "forward.fill").font(.system(size: 30 * scale))
            }
            .frame(maxWidth: .infinity)

            Group {
                if appleMusic {
                    Button(intent: CycleRepeatIntent()) {
                        Image(systemName: state.repeatMode == 2 ? "repeat.1" : "repeat")
                            .font(.system(size: 21 * scale, weight: .semibold))
                            .foregroundStyle(.white.opacity(state.repeatMode == 0 ? 0.45 : 1))
                    }
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(height: 46 * scale)
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}

/// A small record with the cover as its label.
struct RecordBadge: View {
    let artwork: Data?
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Color(white: 0.06))
            ForEach(0..<4) { i in
                Circle()
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.6)
                    .padding(size * (0.06 + CGFloat(i) * 0.06))
            }
            Group {
                if let artwork, let image = UIImage(data: artwork) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Color(red: 0.84, green: 0.49, blue: 0.21)
                }
            }
            .frame(width: size * 0.46, height: size * 0.46)
            .clipShape(Circle())
            Circle()
                .fill(Color.black)
                .frame(width: max(2, size * 0.05), height: max(2, size * 0.05))
        }
        .frame(width: size, height: size)
    }
}
