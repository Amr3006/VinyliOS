import MediaPlayer
import SwiftUI

struct QueueView: View {
    @EnvironmentObject private var nowPlaying: NowPlayingService

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        Button { nowPlaying.toggleShuffle() } label: {
                            Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(nowPlaying.shuffleOn ? .accentColor : .secondary)
                        Button { nowPlaying.cycleRepeat() } label: {
                            Label(repeatTitle, systemImage: nowPlaying.repeatMode == .one ? "repeat.1" : "repeat")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(nowPlaying.repeatMode == .none ? .secondary : .accentColor)
                    }
                    .controlSize(.large)
                    .listRowBackground(Color.clear)
                    .sensoryFeedback(.selection, trigger: nowPlaying.shuffleOn)
                    .sensoryFeedback(.selection, trigger: nowPlaying.repeatMode)
                }
                if nowPlaying.queue.isEmpty {
                    Section {
                        ContentUnavailableView(
                            "Nothing queued from Vinyl",
                            systemImage: "list.bullet",
                            description: Text("Start a song, album or playlist from Library. iOS doesn't let apps read a queue made in the Music app, so only what you start here is listed.")
                        )
                    }
                } else {
                    Section("Up Next") {
                        ForEach(Array(nowPlaying.queue.enumerated()), id: \.offset) { _, item in
                            SongRow(item: item) { nowPlaying.jump(to: item) }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Queue")
        }
        .miniPlayer()
    }

    private var repeatTitle: String {
        switch nowPlaying.repeatMode {
        case .all: return "Repeat All"
        case .one: return "Repeat One"
        default: return "Repeat"
        }
    }
}
