<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/icon-dark.png">
  <img src="docs/icon.png" width="144" alt="NaviTunes icon">
</picture>

# NaviTunes

**A native Navidrome client for Mac, iPhone and iPad.**<br>
Your own music library: fast, offline and gapless.

[![CI](https://img.shields.io/github/actions/workflow/status/dmnktoe/NaviTunes/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/dmnktoe/NaviTunes/actions/workflows/ci.yml)
[![Platforms](https://img.shields.io/badge/macOS%2027%20%C2%B7%20iOS%2027-05858F?style=flat-square&logo=apple&logoColor=white)](#building)
[![Swift](https://img.shields.io/badge/Swift-6.2-05858F?style=flat-square&logo=swift&logoColor=white)](NaviTunes-kit/Package.swift)
[![Navidrome](https://img.shields.io/badge/Navidrome-OpenSubsonic-05858F?style=flat-square)](https://www.navidrome.org)
[![License](https://img.shields.io/badge/License-MIT-05858F?style=flat-square)](LICENSE)

[Screenshots](#screenshots) · [Features](#features) · [Building](#building) · [Code](#code) · [Releases](#releases) · [Known limits](#known-limits)

</div>

![The Mac app showing Cover Flow above the tracks of the album in the centre](docs/mac-coverflow.png)

NaviTunes mirrors the metadata of your [Navidrome](https://www.navidrome.org) library on the device, so browsing, sorting and searching stay fast and keep working when the server is out of reach. Audio is streamed from the server and played through its own engine.

## Screenshots

<table>
  <tr>
    <th colspan="4">Mac</th>
  </tr>
  <tr>
    <td colspan="2" align="center" width="50%"><img src="docs/mac-grid.png" alt="The album grid with the current album in the sidebar"></td>
    <td colspan="2" align="center" width="50%"><img src="docs/mac-songs.png" alt="The song list with ratings and play counts"></td>
  </tr>
  <tr>
    <td colspan="2" align="center">Album grid</td>
    <td colspan="2" align="center">Songs</td>
  </tr>
  <tr>
    <th colspan="4">iPhone</th>
  </tr>
  <tr>
    <td align="center" width="25%"><img src="docs/ios-home.jpg" width="200" alt="The library home with recently played and recently added albums"></td>
    <td align="center" width="25%"><img src="docs/ios-artist.jpg" width="200" alt="An artist page with a full-width image and biography"></td>
    <td align="center" width="25%"><img src="docs/ios-album.jpg" width="200" alt="An album with its tracks"></td>
    <td align="center" width="25%"><img src="docs/ios-player.jpg" width="200" alt="The full player"></td>
  </tr>
  <tr>
    <td align="center">Library</td>
    <td align="center">Artist</td>
    <td align="center">Album</td>
    <td align="center">Now Playing</td>
  </tr>
</table>

The screenshots show a demo library with made-up artists and generated artwork.

## Features

| | |
|---|---|
| **Library** | Local mirror with background sync, search that ignores case and accents, ratings, favourites, playlists, smart playlists with rules, several servers, offline downloads, undo |
| **Playback** | Gapless, crossfade, ReplayGain, ten-band equalizer, queue shared with the server, lyrics, internet radio, similar-song mixes, scrobbling to Navidrome |
| **Mac** | Track table, column browser, album grid, Cover Flow, mini player, menu bar player, Get Info, duplicate and gap checks, a shortcut for everything, updates through [Sparkle](https://sparkle-project.org) |
| **iPhone and iPad** | Library, search, playlists, full player, background audio, AirPlay, CarPlay, Now Playing and Most Played widgets. Not part of a release yet |

English, with a German translation.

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
| `MacFeature`, `MobileFeature`, `WidgetFeature` | The Mac app, the iOS app and the widgets |
| `NaviTunesCore` | App state both apps share: session, library in memory, playback, playlists |
| `DesignSystem`, `Tokens` | Shared views and their spacing, sizes and timings |
| `LibraryStore` | The SwiftData mirror, sync, cover cache, sorting and filtering, edits, downloads |
| `AudioEngine` | Progressive download, decoding, gapless mixdown, crossfade, the player on `AVAudioEngine` |
| `NavidromeKit` | The Subsonic and OpenSubsonic client |

The app icon is an Icon Composer document (`NaviTunes/AppIcon.icon`); `docs/icon.png` is a flat preview. Conventions are in [CLAUDE.md](CLAUDE.md).

## Releases

Commits follow [Conventional Commits](https://www.conventionalcommits.org). [release-please](https://github.com/googleapis/release-please) keeps a release pull request up to date; merging it tags the release, and the Mac app is built and attached to it as a DMG, a Sparkle ZIP and `appcast.xml`, so installed copies update through Sparkle. Releases are ad-hoc signed and not notarised for now, so macOS asks you to allow the app on first launch. There is no release pipeline for the iOS app yet.

## Known limits

- Tags can't be edited: the Subsonic API has no way to write them.
- Ogg files and tracks transcoded by the server start only once they are fully downloaded.
- Crossfade applies at the natural end of a track, not when you skip by hand.
- Internet radio plays only stations with an `https://` address.
- Offline downloads run while the app is open; there is no background transfer yet.

## License

[MIT](LICENSE)
