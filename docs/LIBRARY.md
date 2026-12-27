# Library, search and playback: how it works and what iOS won't allow

## How music plays
Songs from your Music library (MP3s synced from a Mac, purchases, Apple Music
library items) are read with `MPMediaQuery` and played by
`MPMusicPlayerController.systemMusicPlayer`. That player runs in iOS's own
media process, which is why background audio, Lock Screen controls, headphone
buttons, Bluetooth/CarPlay, interruptions and route changes all work without an
in-app audio session, and why Vinyl never fights the Music app. Vinyl observes
the same player, so the vinyl scene, widgets and Live Activity follow playback
started anywhere (Music app, Siri, headphones).

## Feature matrix
| Area | Status |
|---|---|
| Local library: songs, albums, artists, genres, playlists, recently added | Implemented (`Vinyl/Library`) |
| Search local songs/albums/artists | Implemented (in-memory, debounced) |
| Play, pause, skip, seek, shuffle, repeat | Implemented |
| Play album in order (disc, track) | Implemented |
| Queue: start, Play Next, Add to Queue, jump | Implemented, see limits |
| Recently played | Implemented (existing, persisted) |
| Apple Music catalog search | Implemented via the public iTunes Search API |
| Play Apple Music catalog songs/albums | Implemented by store ID (needs subscription) |
| Add catalog song to library | Implemented (`MPMediaLibrary.addItem`) |
| Vinyl/sleeve scenes, Crate, widgets (all sizes, Lock Screen, StandBy), Live Activity + Dynamic Island, AppIntents | Existing VinyliOS code, now fed by local playback |

## Limits (iOS, not omissions)
- **No MusicKit.** The MusicKit capability and developer token require a paid
  developer account; free sideloading cannot get them. Catalog search uses the
  public iTunes Search API and playback uses store IDs on the system player.
  Browsing Apple Music playlists/artist pages of the *catalog* is therefore not
  available; anything in your own library (including added Apple Music items)
  is browsable.
- **Queue is write-only.** iOS doesn't let apps read the system player's queue.
  The Queue tab lists what was started from Vinyl. Play Next / Add to Queue are
  best effort on the system player.
- **Widgets can't animate continuously** and refresh on WidgetKit's schedule;
  Live Activity progress runs from timestamps, buttons run via AppIntents.
- **Free Apple ID signing expires after 7 days** (re-sign in Sideloadly/AltStore;
  max 3 sideloaded apps, and the widget extension uses an extra App ID).
- Not verified on a device in this repo's authoring environment: see README.
