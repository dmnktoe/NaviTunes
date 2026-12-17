<p align="center">
  <img src="docs/icon.png" width="128" alt="NaviTunes icon">
</p>

# NaviTunes

A native music player and library manager for your own [Navidrome](https://www.navidrome.org) server, on the Mac, iPhone and iPad. It mirrors the library's metadata on the device, so browsing, sorting and searching stay fast and keep working offline, and plays through its own audio engine.

![The Mac app showing Cover Flow above the tracks of the album in the centre](docs/cover-flow.jpg)

## Features

- **Library**: local mirror with background sync, search that ignores case and accents, ratings, favourites, playlists, smart playlists with rules, several servers, offline downloads, undo.
- **Playback**: gapless, crossfade, ReplayGain, ten-band equalizer, queue shared with the server, lyrics, internet radio, similar-song mixes, scrobbling to Navidrome.
- **Mac**: track table, column browser, album grid, Cover Flow, mini player, menu bar player, Get Info, duplicate and gap checks, a shortcut for everything, updates through [Sparkle](https://sparkle-project.org).
- **iPhone and iPad**: library, search, playlists, full player, background audio, AirPlay, CarPlay and a Now Playing widget. Not part of a release yet.

Needs macOS 27 or iOS 27. English, with a German translation.

## Building

You need Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The Xcode project is generated from `project.yml` and not checked in.

```bash
brew install xcodegen
scripts/generate.sh
open NaviTunes.xcodeproj
```

The schemes are `NaviTunes-mac` (macOS) and `NaviTunes` (iPhone and iPad). The tests need no network:

```bash
scripts/test.sh
```

CarPlay and the widget's shared data need entitlements that only a build signed with a development team gets; unsigned builds leave them out. Plain `http://` is allowed on the local network only.

## Code

The app folders hold an entry point and resources. All real code lives in the local Swift package `NaviTunes-kit`, in modules that depend on each other in one direction:

| Module | Contents |
|---|---|
| `MacFeature`, `MobileFeature`, `WidgetFeature` | The Mac app, the iOS app and the widget |
| `NaviTunesCore` | App state both apps share: session, library in memory, playback, playlists |
| `DesignSystem`, `Tokens` | Shared views and their spacing, sizes and timings |
| `LibraryStore` | The SwiftData mirror, sync, cover cache, sorting and filtering, edits, downloads |
| `AudioEngine` | Progressive download, decoding, gapless mixdown, crossfade, the player on `AVAudioEngine` |
| `NavidromeKit` | The Subsonic and OpenSubsonic client |

The app icon is an Icon Composer document (`NaviTunes/AppIcon.icon`); `docs/icon.png` is a flat preview. Conventions are in [CLAUDE.md](CLAUDE.md).

## Releases

Pushing a tag like `v1.2.0` builds the Mac app and attaches a DMG, a Sparkle ZIP and `appcast.xml` to a GitHub release. Releases are ad-hoc signed and not notarised for now, so macOS asks you to allow the app on first launch. There is no release pipeline for the iOS app yet.

## Known limits

- Tags can't be edited: the Subsonic API has no way to write them.
- Ogg files and tracks transcoded by the server start only once they are fully downloaded.
- Crossfade applies at the natural end of a track, not when you skip by hand.
- Internet radio plays only stations with an `https://` address.
- Offline downloads run while the app is open; there is no background transfer yet.
- The widget shows what is playing but has no controls.

## License

[MIT](LICENSE)
