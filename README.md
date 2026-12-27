# Vinyl for iPad and iPhone

Vinyl turns your iPhone or iPad into a record player for your Music library
and Spotify. Browse album covers, drop the needle to seek, or leave the
record spinning on a stand while you listen.

![The Sleeve scene on iPad](docs/ipad-landscape.png)

This is an iOS port of [Vinyl for macOS](https://github.com/CycloneDraco/Vinyl)
(MIT). The 3D scenes run the same three.js renderer as the Mac app.

## Play your music

1. Choose **Use my Music library** and allow access. Songs synced from a Mac
   work without a Spotify login or an Apple Music subscription.
2. Swipe up to open the **Crate**, then tap **Library**. Browse songs, albums,
   artists, genres, playlists and recent additions.
3. Search your library or switch to the Apple Music catalog. Catalog playback
   requires an Apple Music subscription. You can also add songs to your library.
4. Start an album in track order, shuffle, repeat, or use **Play Next** and
   **Add to Queue**. The queue shows selections made in Vinyl. Changes made
   in Music may not appear here.

Swipe left for the next track or right for the previous one. The needle lifts
as the sleeve slides away and drops onto the next record. Swipe down to close
the Crate. See [Library and playback](docs/LIBRARY.md) for implementation details.

## Features

- **Sleeve scene**, drawn natively and made for an always-on display: the cover
  with the record overlapping it, in a room tinted with the album's colours.
  Each album gets its own translucent pressing (clear colour, splatter or
  starburst, picked from the cover), or choose one, or classic black.
- **Hands-on**: touch the record and it stops under your finger; turn it to
  move through the song (one turn = 15 seconds), fling it and it carries on
  before the motor takes back over. Pick up the tonearm and drop it on a
  groove to play from there, or park it on its rest to pause.
- **3D scenes from the Mac app**: Turntable (top-down), Listening Room and
  After Hours, with the recently played albums stacked beside the deck.
- **Spotify on any device.** It shows what's playing on your phone, Mac,
  speaker or TV, so the iPad can be a display for music playing elsewhere.
- **Apple Music** playing in the Music app on the same device.
- **Controls**: tap the screen to show them, tap the record to play or pause,
  swipe sideways to skip, and drag the progress bar to seek.
- **Crate** collects your Music albums, playback history and saved Spotify
  albums. Sort by History, Last Added or A to Z. Tap the front cover to see
  tracks. Starting Spotify albums requires Premium.

- **Always-on display**: keeps the screen awake, dims for night-time, shows an
  optional clock, and nudges the image every few minutes to protect OLED
  screens from burn-in.
- **Widgets**: small to extra large on the Home Screen (with play, pause and
  skip), plus Lock Screen and StandBy. They show the cover and its record in
  the album's colours, check Spotify themselves while Vinyl is closed, and can
  keep the record spinning (Settings → Widgets).
- **Lock Screen and Dynamic Island** use iOS Now Playing for Music by default.
  [Vinyl’s Live Activity](#lock-screen-and-dynamic-island) adds a miniature record
  and playback controls.

## Install

You need a free Apple ID, a Mac or PC with [Sideloadly](https://sideloadly.io)
(or AltStore), and a cable.

1. Download `Vinyl.ipa` from **Releases** if available, or follow the
   [local build instructions](#building).

2. Connect the iPad or iPhone, open Sideloadly, drop in `Vinyl.ipa`, enter
   your Apple ID and click **Start**.
3. On the device, go to **Settings → General → VPN & Device Management**,
   tap your Apple ID and choose **Trust**.
4. If iOS asks, turn on **Settings → Privacy & Security → Developer Mode** and
   restart.

Apps signed with a free Apple ID stop opening after 7 days. Run Sideloadly
again to re-sign; your settings are kept. A paid developer account extends
this to a year.

## Spotify setup

The app uses the Client ID set in `Vinyl/NowPlaying/SpotifyAuth.swift`. In the
[Spotify developer dashboard](https://developer.spotify.com/dashboard), under
the app's settings:

- **Redirect URI** must include `vinyl-ios://spotify-login-callback`.
- Under **APIs used**, tick **Web API** as well as iOS.
- In development mode, only accounts listed under **User Management** can log
  in (plus your own).

Showing what's playing works on any Spotify account. Spotify only lets other
apps play, pause and skip for **Premium** accounts.

Vinyl asks Spotify for playback state about every 5 seconds while it's open,
and right when a song should end. That's well within Spotify's rate limits for
a single user. It stops asking when Vinyl isn't on screen.

## Lock Screen and Dynamic Island

Vinyl plays synced tracks and Apple Music through the system Music player.
iOS manages Now Playing on the Lock Screen and on supported iPhones with
Dynamic Island. The system player continues to work when Vinyl is suspended.

In **Settings → Lock Screen & Dynamic Island** inside Vinyl:

- **Vinyl Live Activity** enables the ActivityKit display for Spotify, including
  playback on another device. Open Vinyl while a song plays to start it.
- **Also Show for Music** adds Vinyl’s own display for Music playback, with
  shuffle and repeat. Leave this off to avoid duplicate controls.

On a supported iPhone, touch and hold the Dynamic Island to expand the controls.
iOS decides which activities appear. If Vinyl’s display is unavailable, check
that Live Activities are allowed for Vinyl in iOS Settings.

Vinyl updates its activity while open and when you tap an activity button.
While suspended, the timer can reach the end of the track without receiving
the next song. Reopen Vinyl to refresh it.

## Keeping it on screen

- Leave **Keep Screen On** enabled in Vinyl's settings and keep the device
  plugged in.
- To lock the device to Vinyl so it can't be swiped away, use **Guided
  Access**: Settings → Accessibility → Guided Access. Then triple-click the
  side (or top) button while Vinyl is open.

## Building

GitHub Actions builds the unsigned `.ipa`
([`.github/workflows/build-ipa.yml`](.github/workflows/build-ipa.yml)) and
attaches it to a release. To build locally you need Xcode 16 or later:

```bash
brew install xcodegen
xcodegen generate
open Vinyl.xcodeproj
```

Choose the Vinyl scheme and use **Product → Test** to run the library tests.
To create an unsigned IPA, run `./scripts/build-ipa.sh` from the repository
root. It recreates the build and distribution folders and writes
`dist/Vinyl.ipa`. Edit `project.yml` for project changes. XcodeGen recreates
the Xcode project and Info plists.

| Path | What |
| --- | --- |
| `Vinyl/App` | App entry point |
| `Vinyl/NowPlaying` | Spotify (PKCE login + Web API), Apple Music, artwork, the combined now-playing state |
| `Vinyl/Library` | Library browsing, catalog search and queue |
| `Vinyl/Views` | Sleeve scene, controls, settings, onboarding |
| `Vinyl/Rendering` | Web view host for the three.js scenes |
| `Vinyl/LiveActivity` | Starts, updates and ends the Live Activity |
| `VinylWidgets` | Home Screen, Lock Screen and StandBy widgets, Live Activity and Dynamic Island |
| `Shared` | Live Activity data and the play/pause/skip intents, used by both targets |
| `Renderer` | three.js scenes from Vinyl for macOS, unchanged |

## Licence

MIT, as the original. See [`LICENSE`](LICENSE) and
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) for three.js, the CC0
textures and the public-domain wall art.
