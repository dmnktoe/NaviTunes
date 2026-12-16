<p align="center">
  <img src="docs/icon.png" width="128" alt="NaviTunes icon">
</p>

# NaviTunes

NaviTunes is a music player and library manager for people who run their own [Navidrome](https://www.navidrome.org) server. It keeps a local copy of your library's metadata, so browsing, sorting and searching tens of thousands of tracks happens on your device and keeps working when the server is unreachable. Audio is streamed from the server and played through its own engine with gapless transitions, crossfade, ReplayGain and a ten-band equalizer.

There are two apps in this repository, built from the same model, sync and audio code:

- **NaviTunes for Mac** is the full library manager: a dense, sortable track table, column browser, album grid, Cover Flow, playlists, a mini player and complete keyboard control.
- **NaviTunes for iPhone and iPad** is a player for the same library: browse, search, queue and manage playlists, keep music on the device for offline listening, with background audio, AirPlay, CarPlay and a Home Screen widget. It is new and has not been part of a release yet.

Both need macOS 27 or iOS 27 and a Navidrome server (any server that speaks the Subsonic API with the OpenSubsonic extensions should work, but only Navidrome is tested). The interface is in English, with a German translation that follows the system language.

![The Mac app showing Cover Flow above the tracks of the album in the centre](docs/cover-flow.jpg)

## What it does

### Library

- **Local mirror.** After the first sync the app reads only from its own database. Later syncs reload the library only if the server has scanned since the last time; playlists and favourites are checked every time.
- **Album covers ahead of time.** After each sync the covers of all albums are downloaded in grid size, so the album grid and Cover Flow are complete at once and offline. It stops at the cache limit, and on iPhone and iPad it runs by itself only on Wi-Fi. You can turn it off in Settings.
- **Four ways to look at your music on the Mac**: track list, album list with covers, album grid and Cover Flow, each with a column browser (genre, artist, album) on top if you want one.
- **Sorting that keeps albums together.** The column you click decides the order; ties stay in album and track order. Reversing the direction reverses only that column, so an album still plays front to back.
- **Search across title, artist, album, album artist and genre.** It ignores case and accents, and every word has to match.
- **Ratings and favourites** are written to the server first and shown immediately. If the server refuses, the old value comes back with a note.
- **Smart lists**: Favourites, Recently Added, Recently Played, the 25 Most Played, and Top Rated (four stars and up).
- **Smart playlists of your own**, defined by rules on title, artist, album, genre, year, rating, play count, favourite, date added, last played, length, bit rate and format; match all rules or any, with an optional limit. They are evaluated on the device and stay up to date with the library.
- **Playlists**: create, rename, delete, reorder, add by drag and drop or from the menu. Server-side smart playlists and other users' playlists show up read-only. Playlists can be exported as M3U8 and imported from M3U or M3U8: each entry is matched to a track the library already has.
- **Artist and album pages**: an artist's own albums, then the compilations and other artists' albums they appear on; an album by disc, with the album artist's other albums.
- **Library checks** on the Mac: likely duplicates (same title and artist, nearly the same length, best copy first) and gaps (missing track numbers on an album, tracks without genre, year or cover).
- **Get Info** (⌘I) for one or several tracks, with shared values and totals. Ratings and favourites can be changed there; the tags themselves can't, because the Subsonic API has no way to write them.
- **Undo** for ratings, favourites and playlist edits, from the Edit menu or with ⌘Z.
- **Several servers.** Add as many Navidrome accounts as you like and switch between them; each has its own mirror, cover cache and downloads.
- **Offline downloads.** Keep tracks, albums or playlists on the device as the original files. They play without a connection; on iPhone and iPad the library home has a list of what is downloaded.
- **Display options** on the Mac (⌘J): row height, text size, stripes, separators, visible columns, cover size.

### Playback

- **Starts before the download finishes.** A track is fetched from the front into a temporary file; seeking past the loaded part starts a ranged request from there.
- **Gapless.** Two tracks in the same format continue in one stream, through sample-rate conversion as well, so a live album split into files plays as the unsplit recording.
- **Crossfade** of 1 to 12 seconds with an equal-power curve. Consecutive tracks of one album are never crossfaded.
- **Volume levelling** from ReplayGain tags, per track or per album, never beyond the stored peak.
- **Equalizer** with ten bands, preamp and 22 presets, followed by a peak limiter, so a strong boost doesn't clip.
- **Queue** with Play Next, Add to Queue, shuffle and repeat (all or one). It is kept across launches, and saved to the server, so another client can continue where you stopped.
- **Play Similar Songs** starts a mix from a track: from the server if it has an agent such as Last.fm, otherwise from the library (same genre, around the same year).
- **Lyrics**, synced line by line where the server has timed lyrics.
- **Internet radio** with the stations configured on the server.
- **Streaming quality**: a bit-rate limit for streamed tracks (original, 320, 256, 192 or 128 kbit/s). Downloaded tracks always play from their file.
- **Survives a shaky network.** A download that breaks off resumes where it stopped, with ranged requests where the server supports them, and retries a few times before giving up. Playback pauses to rebuffer instead of ending the track.
- **Formats**: everything Core Audio decodes (MP3, AAC, ALAC, FLAC, WAV, AIFF, Ogg Opus and Vorbis among them). For anything else the app asks the server for a 320 kbit/s MP3.
- **Reports to Navidrome**: "now playing" when a track starts, "played" at half the track or four minutes, whichever comes first. Plays that can't be reported are kept and sent later with their original time.
- **System integration**: media keys, Control Centre, lock screen and headphone buttons.

### On the Mac

- Mini player as a separate window that can float above everything else (⇧⌘M switches between the windows).
- A player in the menu bar with the current track, controls, volume and what comes next (can be turned off in Settings).
- Lyrics in a window of their own that follows the song.
- Tracks can be dragged from the table onto playlists in the sidebar.
- The app keeps playing with the main window closed; the Dock menu has the transport controls.
- A menu command and a shortcut for everything: Space plays and pauses, Return plays the selection, ⌘→ and ⌘← skip, ⌥⌘→ and ⌥⌘← seek ten seconds, ⌘↑ and ⌘↓ change the volume, ⌘L reveals the current track, ⌘F searches, ⌘B toggles the column browser, ⌥⌘E opens the equalizer.
- Updates through [Sparkle](https://sparkle-project.org) in release builds.

<img src="docs/mini-player.jpg" width="381" alt="The mini player">

### On iPhone and iPad

- Four tabs: Library, Playlists, Settings and Search. The current track sits above the tab bar and expands into the full player.
- Library home with the most recently added albums, then albums, artists, tracks and genres, and the smart lists.
- Search over the local mirror for artists, albums and tracks, which also works offline.
- Full player with scrubber, shuffle and repeat, favourite, rating, output picker (AirPlay, Bluetooth) and the queue.
- Playlists can be created, renamed, deleted, reordered and trimmed; smart playlists can be defined with rules.
- On the iPad a sidebar takes the place of the tab bar.
- CarPlay: playlists, recently added albums and smart lists, played with one tap.
- A Now Playing widget for the Home Screen, in two sizes.
- The mirror is refreshed in the background now and then, so it is current when you open the app.
- Music continues in the background and on the lock screen. It pauses for calls and when headphones are unplugged, and resumes after an interruption if the system says so.
- Crossfade, volume levelling, equalizer presets, cache size and sync are in Settings.

Not on iOS yet: the editable equalizer bands, and library checks (duplicates and gaps).

## Building

You need Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The Xcode project is generated from `project.yml` and not checked in.

```bash
brew install xcodegen
scripts/generate.sh
open NaviTunes.xcodeproj
```

The project has two schemes: `NaviTunes-mac` (macOS) and `NaviTunes` (iPhone and iPad). From the command line:

```bash
xcodebuild -project NaviTunes.xcodeproj -scheme NaviTunes-mac -configuration Debug \
  -derivedDataPath build -destination 'platform=macOS' build

xcodebuild -project NaviTunes.xcodeproj -scheme NaviTunes -configuration Debug \
  -derivedDataPath build -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

To run on a real iPhone, pick your development team for the `NaviTunes` target in Xcode. The bundle identifier is `dev.yl33ly.NaviTunes` (`Config/Shared.xcconfig`), the widget's `dev.yl33ly.NaviTunes.Widgets` and the App Group `group.dev.yl33ly.NaviTunes`.

CarPlay and the App Group shared with the widget need entitlements that only a signed build with a development team gets. Builds without signing (CI, simulator) leave them out; CarPlay and the widget's data then aren't available. Once your profile has both, add to `project.yml`:

```yaml
# target NaviTunes, settings → base
CODE_SIGN_ENTITLEMENTS: NaviTunes/NaviTunes.entitlements
# target NaviTunesWidgets, settings → base
CODE_SIGN_ENTITLEMENTS: NaviTunes-widgets/NaviTunesWidgets.entitlements
```

Plain `http://` is allowed for addresses on the local network only. A server on the internet needs HTTPS.

## How the code is organised

The app folders are thin: each holds an entry point and its `Info.plist`. Every line of real code lives in one local Swift package, `NaviTunes-kit`, split into modules that depend on each other in one direction only.

```mermaid
graph TD
  MacApp["NaviTunes-mac/"] --> MacFeature
  iOSApp["NaviTunes/"] --> MobileFeature
  MacFeature --> Core[NaviTunesCore]
  MobileFeature --> Core
  MacFeature --> DesignSystem
  MobileFeature --> DesignSystem
  MobileFeature --> NowPlayingShare
  WidgetsApp["NaviTunes-widgets/"] --> WidgetFeature
  WidgetFeature --> NowPlayingShare
  WidgetFeature --> Tokens
  Core --> LibraryStore
  Core --> AudioEngine
  DesignSystem --> Tokens
  DesignSystem --> LibraryStore
  LibraryStore --> NavidromeKit
```

| Path | Contents |
|---|---|
| `NaviTunes/` | The iPhone and iPad app's entry point, plus what both apps share: the app icon, colours and the String Catalogs |
| `NaviTunes/AppIcon.icon` | The app icon as an Icon Composer document: four Liquid Glass layers (tonearm, label, record, platter) on a blue gradient. `docs/icon.png` is a flat preview; the system renders the real icon from the layers |
| `NaviTunes-mac/` | The Mac app's entry point: it owns the model and installs the app delegate |
| `NaviTunes-widgets/` | The widget extension's entry point |
| `NaviTunes-kit/Sources/MacFeature` | The Mac app: windows, sidebar, toolbar, track table (`NSTableView`), column browser, album grid, Cover Flow, artist and album pages, mini player, menu bar player, equalizer, lyrics, Get Info, duplicates and gaps, menus, settings, Dock menu, Sparkle |
| `NaviTunes-kit/Sources/MobileFeature` | The iOS app: tabs and iPad sidebar, library screens, search, playlists, player, queue, lyrics, downloads, settings, CarPlay, background refresh, audio-session interruptions |
| `NaviTunes-kit/Sources/NaviTunesCore` | What both apps run on: accounts and session (`AppModel`), the library in memory (`LibraryContent`), playback and queue (`Playback`), playlists, smart lists and smart playlists, downloads, lyrics, radio, similar-song mixes, undo, Now Playing info |
| `NaviTunes-kit/Sources/NowPlayingShare` | What the app leaves in the App Group for the widget |
| `NaviTunes-kit/Sources/WidgetFeature` | The Now Playing widget |
| `NaviTunes-kit/Sources/NavidromeKit` | Subsonic and OpenSubsonic client: authentication, endpoints, models, errors, password storage in the keychain |
| `NaviTunes-kit/Sources/LibraryStore` | The local mirror in SwiftData, sync, cover cache, plain value rows for the views with sorting, search and filtering, ratings, favourites, playlist edits, smart-playlist rules, M3U, duplicates and gaps, downloaded files, the saved queue, scrobbles kept while offline |
| `NaviTunes-kit/Sources/AudioEngine` | Progressive download with resume, decoding through Core Audio, a mixer for gapless and crossfade, the player on `AVAudioEngine` with equalizer, limiter and levelling, the play queue |
| `NaviTunes-kit/Sources/Tokens` | Spacing, corner radii, cover sizes, shadows and animation timings used by both apps |
| `NaviTunes-kit/Sources/DesignSystem` | Views shared by both apps: cover image, album tile, track row, play and shuffle buttons, number and time formats |
| `Config/` | Build settings as xcconfig files: shared, Mac, iOS, widgets |
| `scripts/` | `generate.sh` (Xcode project) and `test.sh` (kit tests) |

`MacFeature` is wrapped in `#if os(macOS)`, `MobileFeature` and `WidgetFeature` in `#if os(iOS)`, so the whole package builds and tests on a Mac with `swift test`.

### The library mirror

The mirror lives in `Application Support/NaviTunes/Libraries/<server and user>/v<schema>/`, covers in `Caches/NaviTunes/<server and user>/Covers/`. It is a cache: when the schema version changes or the file is damaged, it is thrown away and loaded again. Nothing is deleted locally until a sync has loaded everything.

The views never touch SwiftData objects. After opening and after every sync that changed something, the whole library is read once in the background into plain values (`TrackRow`, `AlbumRow`). Sorting, searching and filtering run on those values in memory, off the main thread.

The Mac's track list is an `NSTableView` inside a SwiftUI wrapper. SwiftUI's `Table` blocked the interface for 0.5 to 2.4 seconds when sorting or searching 50,000 rows.

Measured with 50,000 tracks and 5,000 albums (debug build, no network, Apple silicon Mac):

| Operation | Time |
|---|---|
| First sync | 17 s |
| Sync when the server has not scanned | 0.07 s |
| Sync after a scan without changes | 8 s |
| Read all tracks from the mirror into rows | 1.1 s |
| Re-sort (in the background) | 0.03 to 0.26 s |
| Search with two words | 0.07 to 0.12 s |
| Selection in the column browser | 0.01 to 0.03 s |

These numbers are from the Mac. The iOS app uses the same code but has not been measured with a library of that size.

### The audio pipeline

`ProgressiveDownload` → `AudioDecoder` → `Deck` → `Mixdown` → `AudioPlayer`.

- Each loaded track gets a **deck**: its download, its decoder and a thread that decodes up to 15 seconds ahead. That is how the end of a track is known before it is heard.
- **`Mixdown`** turns the current and the announced next track into one continuous stream at the output device's sample rate. It is pure computation without an audio device, so the tests check it sample by sample.
- **`AudioPlayer`** is an actor around one `AVAudioEngine`: player node → `AVAudioUnitEQ` → peak limiter → volume. A feeder thread keeps about 1.5 seconds queued at the node. When the output device changes, playback is set up again at the same position with the new sample rate.
- **`Playback`** (in `NaviTunesCore`) owns the queue and the state the interface shows. Thirty seconds before a track ends it tells the player what comes next, and keeps that up to date when the queue, shuffle, repeat or settings change.

## Development

```bash
brew install xcodegen
scripts/generate.sh
```

Tests need no network: they run against recorded server responses and a simulated server.

```bash
scripts/test.sh
```

The player tests play silently through the real output device and only run on request (about a minute):

```bash
NAVITUNES_AUDIO_DEVICE_TESTS=1 scripts/test.sh --filter PlayerTests
```

Timing with 50,000 generated tracks (about a minute):

```bash
NAVITUNES_PERF=1 scripts/test.sh --filter PerformanceTests
```

To try the Mac app against a test server without touching your own account, give it a profile. A profile has its own settings and keychain entry, and the sign-in fields are filled in:

```bash
open -g -n --env NAVITUNES_PROFILE=dev \
  --env NAVIDROME_TEST_URL=http://127.0.0.1:4533 \
  --env NAVIDROME_TEST_USER=admin \
  --env NAVIDROME_TEST_PASSWORD=… \
  build/Build/Products/Debug/NaviTunes.app
```

More switches for the same call (debug builds only):

| Variable | Effect |
|---|---|
| `NAVITUNES_DEMO_TRACKS=50000` | Shows that many generated tracks instead of the real library, to check the interface with a large one |
| `NAVITUNES_HITCH_LOG=1` | Logs whenever the interface does not respond for 100 ms or longer |
| `NAVITUNES_AUDIO_LOG=1` | Logs state, position, level and download progress once a second, plus every preload, transition and report to the system |
| `NAVITUNES_ASSUME_PLAYABLE=wv` | Tries files with this extension directly, to exercise the fallback to server-side transcoding |

Read the log with `/usr/bin/log show --last 5m --info --predicate 'subsystem == "dev.yl33ly.NaviTunes"'`.

Code and interface strings are in English. Translations live in String Catalogs: `NaviTunes/Localizable.xcstrings` for both apps (including `NaviTunesCore`, `MacFeature` and `MobileFeature`, which look their strings up in the app bundle), `NaviTunes/InfoPlist.xcstrings` for the permission texts, and one `Resources/Localizable.xcstrings` in each kit module that ships its own text (`NavidromeKit`, `AudioEngine`, `DesignSystem`). Add a language there; stored keys and identifiers are never translated.

## Releases and updates

Pushing a tag like `v1.2.0` builds the Mac app, packs it as a DMG (for downloading) and a ZIP (for Sparkle), signs the ZIP with the EdDSA key and attaches both, together with `appcast.xml`, to a GitHub release. The app always reads the feed from the latest release. A local build has no feed address and never looks for updates.

To set this up once:

1. Create a key pair with `generate_keys --account NaviTunes` from the Sparkle package. It stores the private key in the keychain and prints the public one.
2. Under "Secrets and variables → Actions" in the repository, add the secret `SPARKLE_PRIVATE_KEY` (from `generate_keys --account NaviTunes -x file`) and the variable `SPARKLE_PUBLIC_KEY`.

Releases are ad-hoc signed and not notarised for now, so macOS asks you to allow the app under "Privacy & Security" on first launch. Once the secrets `DEVELOPER_ID_P12` (base64), `DEVELOPER_ID_P12_PASSWORD`, `DEVELOPER_ID_NAME`, `NOTARY_APPLE_ID`, `NOTARY_TEAM_ID` and `NOTARY_PASSWORD` (an app-specific password) are set, the same workflow signs and notarises.

There is no release pipeline for the iOS app yet.

## Known limits

- Ogg files and tracks transcoded by the server start only once they are fully downloaded: Core Audio scans Ogg completely on opening, and transcoded streams have no known length.
- MP3 and AAC files join without a gap only if they declare their padding, as LAME and the common AAC encoders do. Transcoded tracks do not.
- Crossfade applies at the natural end of a track, not when you skip by hand.
- Internet radio plays only stations with an `https://` address; App Transport Security blocks plain `http://` streams from the internet.
- Downloads for offline listening run while the app is open; there is no background transfer yet.
- Undoing the deletion of a playlist creates it again with a new ID, so other clients see a new playlist.
- Both apps report themselves to the server under the same client name, so the server's saved queue never tells which device it came from.
- The widget shows what is playing but has no controls.
- On iOS the system can suspend the app while playback is paused. What happens to a half-downloaded track after that has not been tested.
- The Mac app is signed locally. After each new build macOS treats it as a different program and asks again before it reads the password from the keychain.

## Not there yet

Editing tags (the Subsonic API can't write them), background downloads on iOS, controls in the widget, notarised builds, and a release pipeline for the iOS app. CarPlay and the widget's data need the entitlements described under [Building](#building).

## License

[MIT](LICENSE)
