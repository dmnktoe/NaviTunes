# Changelog

## [1.0.2](https://github.com/dmnktoe/yl33ly-music-player/compare/v1.0.1...v1.0.2) (2026-12-17)


### Fixes

* **mac:** keep the Now Playing label on its bar while the artwork folds ([#74](https://github.com/dmnktoe/yl33ly-music-player/issues/74)) ([2dd5270](https://github.com/dmnktoe/yl33ly-music-player/commit/2dd5270432b48a9e261f517ba549f6a60814331a))

## [1.0.1](https://github.com/dmnktoe/yl33ly-music-player/compare/v1.0.0...v1.0.1) (2026-12-17)

NaviTunes is now yl33ly Music: a new name and icon, a steadier Mac window, and a reworked iPhone app.

### What’s New

* **Mac:** artist pages open with a photo and biography, and each server can have a display name
* **iPhone and iPad:** a library home in the style of Music with a summary of the library under the title, genres to browse in Search, and a More tab with the settings and the equalizer
* **iPhone and iPad:** a full-screen player that blends into its artwork, with a volume slider, scrolling titles, a link to the artist, a progress bar without a knob, and the system's zoom gesture to drag it back down
* The welcome screen shows the app icon and sets the app name on its own line

### Fixes

* **Mac:** the toolbar, the sidebar and the Now Playing artwork stay put while the sidebar opens and closes, and the artwork fits a narrow sidebar
* **Mac:** the sidebar uses the system selection, and its add buttons stay visible and clear of the scroller
* **Mac:** the view switcher stays in the toolbar outside the song list and no longer redraws the whole window
* **iPhone and iPad:** radio starts without stalling the interface, the radio list no longer shows a now-playing banner, and an artist without a biography leaves no gap under the name

## 1.0.0 (2026-12-17)

The first release of yl33ly Music (then still called NaviTunes), a native Navidrome client for the Mac.

### Features

* **Library:** a local mirror of the server with background sync, search that ignores case and accents, ratings, favourites, playlists, smart playlists with rules, several servers, offline downloads and undo
* **Playback:** gapless playback, crossfade, ReplayGain, a ten-band equalizer, a queue shared with the server, lyrics, internet radio, similar-song mixes and scrobbling to Navidrome
* **Mac:** track table, column browser, album grid, Cover Flow, mini player, menu bar player, Get Info, duplicate and gap checks, a keyboard shortcut for everything, and updates through Sparkle
* English, with a German translation
