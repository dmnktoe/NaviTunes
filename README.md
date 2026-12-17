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

[Screenshots](#screenshots) · [Features](#features) · [Building](#building) · [Code](#code) · [Releases](#releases) · [Known limits](#known-limits)

</div>

![The Mac app showing Cover Flow above the tracks of the album in the centre](docs/mac-coverflow.png)

A Navidrome client in the spirit of iTunes. The library's metadata is mirrored on the device, so browsing, sorting and searching stay instant and keep working when the server is out of reach; audio streams from the server through an engine of its own, gapless and crossfaded. On the Mac a full library manager: track table, column browser, album grid, Cover Flow, mini player and a menu bar player. On iPhone and iPad a player in the style of Music, with the artwork behind everything and the queue shared with the Mac.

## Screenshots

<table>
  <tr>
    <th>Mac</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/mac.png" alt="The album grid and the song list on the Mac"></td>
  </tr>
  <tr>
    <td align="center">Album grid · Songs</td>
  </tr>
  <tr>
    <th>iPhone</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/ios.png" alt="The library home, an artist, an album and the full player on the iPhone"></td>
  </tr>
  <tr>
    <td align="center">Library · Artist · Album · Now Playing</td>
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
open yl33lyMusic.xcodeproj
```

The schemes are `yl33lyMusic-mac` (macOS) and `yl33lyMusic` (iPhone and iPad). The tests need no network:

```bash
scripts/test.sh
```

CarPlay and the widget's shared data need entitlements that only a build signed with a development team gets; unsigned builds leave them out. Plain `http://` is allowed on the local network only.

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

The app icon is an Icon Composer document (`yl33lyMusic/AppIcon.icon`); `docs/icon.png` is a flat preview. Conventions are in [CLAUDE.md](CLAUDE.md).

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

*ੈ✩‧₊˚༺☆༻*ੈ✩‧₊˚

**Domenik Töfflinger** · [@dmnktoe](https://github.com/dmnktoe)<br/>
**Instagram** · [@icon.icon.iconn](https://instagram.com/icon.icon.iconn)
