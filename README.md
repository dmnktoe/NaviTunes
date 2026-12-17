<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/icon-dark.png">
  <img src="docs/icon.png" width="144" alt="yl33ly Music icon">
</picture>

# ⇝yl33ly Music

**swiftui · swiftdata · avaudioengine · xcodegen**

Native [Navidrome](https://www.navidrome.org) client for Mac, iPhone and iPad.<br>
Your own library on the device: instant, offline, gapless.

[![CI](https://img.shields.io/github/actions/workflow/status/dmnktoe/yl33ly-music-player/ci.yml?branch=main&logo=github&logoColor=fff&label=ci&labelColor=000&style=plastic)](https://github.com/dmnktoe/yl33ly-music-player/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/dmnktoe/yl33ly-music-player?logo=semanticrelease&logoColor=fff&label=release&labelColor=000&color=05858f&style=plastic)](https://github.com/dmnktoe/yl33ly-music-player/releases/latest)
[![Swift](https://img.shields.io/badge/swift-6.2-f05138?logo=swift&logoColor=fff&labelColor=000&style=plastic)](yl33lyMusic-kit/Package.swift)
[![Xcode](https://img.shields.io/badge/xcode-27-05858f?logo=xcode&logoColor=fff&labelColor=000&style=plastic)](#building)
[![macOS](https://img.shields.io/badge/macos-27-000?logo=apple&logoColor=fff&labelColor=000&style=plastic)](#building)
[![iOS](https://img.shields.io/badge/ios-27-000?logo=apple&logoColor=fff&labelColor=000&style=plastic)](#building)
[![Navidrome](https://img.shields.io/badge/navidrome-opensubsonic-05858f?labelColor=000&style=plastic)](https://www.navidrome.org)

[Screenshots](#screenshots) · [Features](#features) · [Building](#building) · [Code](#code)

</div>

A Navidrome client in the spirit of iTunes. The library's metadata is mirrored on the device, so browsing, sorting and searching stay instant and keep working when the server is out of reach; audio streams from the server through an engine of its own, gapless and crossfaded. On the Mac a full library manager: track table, column browser, album grid, Cover Flow, mini player and a menu bar player. On iPhone and iPad a player in the style of Music, with the artwork behind everything and the queue shared with the Mac.

## Screenshots

<table>
  <tr>
    <th colspan="2">Mac</th>
  </tr>
  <tr>
    <td align="center" width="50%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/mac-grid-dark.png"><img src="docs/mac-grid-light.png" alt="The album grid on the Mac"></picture></td>
    <td align="center" width="50%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/mac-songs-dark.png"><img src="docs/mac-songs-light.png" alt="The song list on the Mac"></picture></td>
  </tr>
  <tr>
    <td align="center">Album grid</td>
    <td align="center">Songs</td>
  </tr>
</table>

<table>
  <tr>
    <th colspan="4">iPhone</th>
  </tr>
  <tr>
    <td align="center" width="25%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/ios-library-dark.png"><img src="docs/ios-library-light.png" alt="The library home on the iPhone"></picture></td>
    <td align="center" width="25%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/ios-artist-dark.png"><img src="docs/ios-artist-light.png" alt="An artist on the iPhone"></picture></td>
    <td align="center" width="25%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/ios-album-dark.png"><img src="docs/ios-album-light.png" alt="An album on the iPhone"></picture></td>
    <td align="center" width="25%"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/ios-player-dark.png"><img src="docs/ios-player-light.png" alt="The full player on the iPhone"></picture></td>
  </tr>
  <tr>
    <td align="center">Library</td>
    <td align="center">Artist</td>
    <td align="center">Album</td>
    <td align="center">Now Playing</td>
  </tr>
</table>

## Features

| | |
|---|---|
| **Library** | Local mirror with background sync, search that ignores case and accents, ratings, favourites, playlists, smart playlists with rules, several servers, offline downloads, undo |
| **Playback** | Gapless, crossfade, ReplayGain, ten-band equalizer, queue shared with the server, lyrics, internet radio, similar-song mixes, scrobbling to Navidrome |
| **Mac** | Track table, column browser, album grid, Cover Flow, mini player, menu bar player, Get Info, duplicate and gap checks, a shortcut for everything, updates through [Sparkle](https://sparkle-project.org) |
| **iPhone and iPad** | Library, search, playlists, full player, background audio, AirPlay, Now Playing and Most Played widgets. Not part of a release yet |

English, with a German translation.

## Building

You need Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The Xcode project is generated from `project.yml` and not checked in.

```bash
brew install xcodegen
scripts/generate.sh
open yl33lyMusic.xcodeproj
```

The schemes are `yl33lyMusic-mac` (macOS) and `yl33lyMusic` (iPhone and iPad). The tests need no network:

```bash
scripts/test.sh
```

## Code

The app folders hold an entry point and resources. All real code lives in the local Swift package `yl33lyMusic-kit`, in modules that depend on each other in one direction:

| Module | Contents |
|---|---|
| `MacFeature`, `MobileFeature`, `WidgetFeature` | The Mac app, the iOS app and the widgets |
| `yl33lyMusicCore` | App state both apps share: session, library in memory, playback, playlists |
| `DesignSystem`, `Tokens` | Shared views and their spacing, sizes and timings |
| `LibraryStore` | The SwiftData mirror, sync, cover cache, sorting and filtering, edits, downloads |
| `AudioEngine` | Progressive download, decoding, gapless mixdown, crossfade, the player on `AVAudioEngine` |
| `NavidromeKit` | The Subsonic and OpenSubsonic client |

Conventions are in [CLAUDE.md](CLAUDE.md).

## License

[MIT](LICENSE)

*ੈ✩‧₊˚༺☆༻*ੈ✩‧₊˚

**Domenik Töfflinger** · [@dmnktoe](https://github.com/dmnktoe)<br/>
**Instagram** · [@icon.icon.iconn](https://instagram.com/icon.icon.iconn)
