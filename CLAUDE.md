# Coding Agent Guidelines

> Guide for AI coding agents working in `yl33ly-music-player`. Mirror existing conventions; don't invent new patterns without a strong reason.

## What this is

A native client for [Navidrome](https://www.navidrome.org) (Subsonic / OpenSubsonic) on the Mac, iPhone and iPad. The Mac app is the full library manager; the iOS app shares account, library mirror and playback with it.

## Stack

- **Xcode 27**, Swift tools 6.2, Swift 6 language mode with complete concurrency checking, macOS 27 / iOS 27 deployment
- **SwiftPM local package** `yl33lyMusic-kit`: every line of real code
- **XcodeGen**: `project.yml` is the source of truth for targets; the `.xcodeproj` is generated (`scripts/generate.sh`) and not checked in
- **xcconfig** build settings in `Config/` (`Shared`, `Mac`, `iOS`)
- SwiftUI everywhere, AppKit where SwiftUI falls short on the Mac (the track table is an `NSTableView`), SwiftData for the library mirror, `AVAudioEngine` for playback
- Few dependencies, at most ten: Sparkle (Mac updates), MarqueeLabel (scrolling titles on iOS) and LNPopupUI (the iOS popup player bar)

## Layering

| Target | Contents |
| --- | --- |
| `Tokens` | spacing, radii, cover sizes, elevation, palette, strokes, motion; values only |
| `NavidromeKit` | the Subsonic client: requests, models, errors, keychain |
| `LibraryStore` | the SwiftData mirror, sync, cover cache, value rows (`TrackRow`, `AlbumRow`), sorting and filtering, edits, scrobble backlog |
| `AudioEngine` | download, decoding, gapless mixdown, crossfade, `AudioPlayer`, `PlayQueue` |
| `DesignSystem` | views both apps share: cover, album tile, track label, play/shuffle buttons, formats |
| `yl33lyMusicCore` | app state both apps share: `AppModel`, `LibraryContent`, `Playback`, `PlaylistsModel`, smart lists, navigation values, Now Playing |
| `MacFeature` | the Mac app's windows, menus, views, app delegate, Sparkle |
| `MobileFeature` | the iPhone and iPad screens and audio-session handling |

Dependency direction is one-way: `Tokens` and `NavidromeKit` are leaves; `LibraryStore` sits on `NavidromeKit`; `DesignSystem` on `Tokens` and `LibraryStore`; `yl33lyMusicCore` on `Tokens`, `NavidromeKit`, `LibraryStore` and `AudioEngine`; the two features on everything below them. Nothing below the feature layer knows about either app. `yl33lyMusicCore` never imports AppKit-only or UIKit-only feature code; a hook only one platform needs goes into that platform's feature (for example `HitchMonitor` and `SpaceKeyGuard` start in `AppDelegate`).

No umbrella re-exports: a file imports the modules it names. Reading the import block tells you which layers it touches.

The app folders (`yl33lyMusic/`, `yl33lyMusic-mac/`) hold an `@main` struct, `Info.plist` and resources, nothing else. `yl33lyMusic/` also holds what both apps share: `Assets.xcassets` and the String Catalogs. Each app folder has its own `AppIcon.icon`: pink on iPhone and iPad, white on the Mac, both with a dark variant.

**Platforms.** `MacFeature` files sit inside `#if os(macOS)`, `MobileFeature` files inside `#if os(iOS)`, so `swift test --package-path yl33lyMusic-kit` builds the whole package on a Mac. Everything below the features compiles for both.

**Isolation.** `yl33lyMusicCore` and the features default to the main actor (`.defaultIsolation(MainActor.self)` in `Package.swift`, the same as the app targets in `Config/Shared.xcconfig`). Work that must leave the main actor is `@concurrent nonisolated` and takes and returns `Sendable` values. The lower modules use plain Swift 6 isolation; `AudioPlayer` and `ScrobbleBacklog` are actors.

**Public API.** Anything a higher layer uses is `public`, including the initializers of structs that a higher layer constructs (memberwise initializers are internal).

## Conventions

- English everywhere: code, logs, tests, docs and the interface. German is a translation.
- Interface text in the app layers is `String(localized:)` or a SwiftUI string literal; both look in the app bundle, so new strings go into `yl33lyMusic/Localizable.xcstrings` with their German translation. Modules that ship their own catalog (`NavidromeKit`, `AudioEngine`, `DesignSystem`) use `String(localized:bundle: .module)`. Stored keys and identifiers are never translated.
- Swift API Design Guidelines; `lowerCamelCase` static members.
- Use tokens (`Spacing`, `Radius`, `CoverMetric`, `Elevation`, `Palette`, `Emphasis`, `Stroke`, `Motion`) instead of raw numbers in views, unless the value is genuinely one-off.
- Log with `Logger(subsystem: AppProfile.bundleID, category: …)`. Titles, names, paths and server addresses are never logged `.public`.
- No comments in code, configuration or scripts; names carry the meaning. `// MARK:` only to divide long files.

## Testing

Tests live in `yl33lyMusic-kit/Tests/`, one target per module that has them, and use Swift Testing. Run `scripts/test.sh` (extra arguments go to `swift test`).

- `NavidromeKitTests` decode recorded Navidrome responses (`Fixtures/`). Keep the fixture data as recorded.
- `LibraryStoreTests` run sync, edits and playlists against `FakeNavidrome`, an in-process server.
- `AudioEngineTests` check `Mixdown` sample by sample without a device. The player tests need an audio output and run only with `YL33LY_MUSIC_AUDIO_DEVICE_TESTS=1`; CI runs them in a job that never blocks.
- `PerformanceTests` run only with `YL33LY_MUSIC_PERF=1`.

CI builds both apps (`-scheme yl33lyMusic-mac`, `-scheme yl33lyMusic`) after `xcodegen generate`, and runs the kit tests.

## When in doubt

1. Open a neighbouring file in the same target and copy its shape.
2. Prefer fewer abstractions; three similar lines beat a half-baked helper.
3. Keep changes scoped: don't refactor and add features in one commit.
4. Read the code before reporting something as broken; some of what looks missing is a deliberate omission.
