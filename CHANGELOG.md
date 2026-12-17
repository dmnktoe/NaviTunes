# Changelog

## [1.2.1](https://github.com/dmnktoe/yl33ly-music-player/compare/v1.2.0...v1.2.1) (2026-12-17)


### Fixes

* **ios:** keep Play and Shuffle close to the artist name when there is no biography ([#96](https://github.com/dmnktoe/yl33ly-music-player/issues/96)) ([9f0304e](https://github.com/dmnktoe/yl33ly-music-player/commit/9f0304eab6417094db5a81dd22717eec480a6dee))
* **ios:** open Now Playing with nothing playing and quiet the volume slider ([ed6c0e7](https://github.com/dmnktoe/yl33ly-music-player/commit/ed6c0e7c9e4f81e2a9ad689408c822b1c2a03e43))
* **ios:** rename a playlist from its own screen and tighten the Playlists summary ([#94](https://github.com/dmnktoe/yl33ly-music-player/issues/94)) ([d0014f7](https://github.com/dmnktoe/yl33ly-music-player/commit/d0014f7e02a7b2896fc4acf86f9c2b2d0219c97d))

## [1.2.0](https://github.com/dmnktoe/yl33ly-music-player/compare/v1.1.0...v1.2.0) (2026-12-17)


### What’s New

* **ios:** add a Favorites tab and move Radio into the library ([#84](https://github.com/dmnktoe/yl33ly-music-player/issues/84)) ([41a160b](https://github.com/dmnktoe/yl33ly-music-player/commit/41a160b70700af1d465336543e988dd552bbeaa4))
* **ios:** add a Top Songs screen for Most Played ([#92](https://github.com/dmnktoe/yl33ly-music-player/issues/92)) ([9cc3b60](https://github.com/dmnktoe/yl33ly-music-player/commit/9cc3b602be6bb0d8f51115ad4553533436116d8c))
* **ios:** give Favorites a full-bleed marquee header ([#91](https://github.com/dmnktoe/yl33ly-music-player/issues/91)) ([c5b2297](https://github.com/dmnktoe/yl33ly-music-player/commit/c5b2297a258d3cdedf8bd32469cdc6707507849e))
* **ios:** lead the library home with a Continue Listening hero ([#90](https://github.com/dmnktoe/yl33ly-music-player/issues/90)) ([e14951c](https://github.com/dmnktoe/yl33ly-music-player/commit/e14951cfef5aea86e61ab99cb7fd274413e8de0f))
* **ios:** open the library home with an artist spotlight carousel ([#89](https://github.com/dmnktoe/yl33ly-music-player/issues/89)) ([8c182c7](https://github.com/dmnktoe/yl33ly-music-player/commit/8c182c7691bb866ec00f4a04f8cebeae24607358))
* **ios:** show fading skeleton rows in the empty Most Played widget ([#87](https://github.com/dmnktoe/yl33ly-music-player/issues/87)) ([908cb83](https://github.com/dmnktoe/yl33ly-music-player/commit/908cb838e10eeed6bf089a495bd0edf22e5a5304))
* **ios:** show playlists as artwork cards with smart playlists below ([#83](https://github.com/dmnktoe/yl33ly-music-player/issues/83)) ([93f9d30](https://github.com/dmnktoe/yl33ly-music-player/commit/93f9d30ee62173d55203f2a04465414e34a5b34e))
* **ios:** show smart playlists as monochrome cards and load playlist covers right away ([#93](https://github.com/dmnktoe/yl33ly-music-player/issues/93)) ([4edb19d](https://github.com/dmnktoe/yl33ly-music-player/commit/4edb19d7290a8c1cd2a8d8ea3204d7b108037672))


### Fixes

* **ios:** remove CarPlay ([#86](https://github.com/dmnktoe/yl33ly-music-player/issues/86)) ([ff44d13](https://github.com/dmnktoe/yl33ly-music-player/commit/ff44d13a913e8822cdc6d2db6cad6685051a027a))
* **ios:** sign the app and its widgets with the shared app group ([#85](https://github.com/dmnktoe/yl33ly-music-player/issues/85)) ([f6de9e1](https://github.com/dmnktoe/yl33ly-music-player/commit/f6de9e104460971c5fc8951748a5215dae3dc80b))

## [1.1.0](https://github.com/dmnktoe/yl33ly-music-player/compare/v1.0.2...v1.1.0) (2026-12-17)

A redesigned server page on the Mac, a name for every server right at sign-in, and a calmer sidebar.

### What’s New

* **Mac:** the server page opens with a header over the covers of your newest albums, the library counts in cards, and sync in one place
* Signing in asks for an optional name for the server, on the Mac, iPhone and iPad

### Fixes

* **Mac:** the Now Playing label moves with its bar when you open the artwork with the mouse
* **Mac:** the sidebar scrollbar stays slim, also while Songs is scrolled out of view
* **Mac:** the section arrows in the sidebar are always visible, and the add buttons line up with the counts

## [1.0.2](https://github.com/dmnktoe/yl33ly-music-player/compare/v1.0.1...v1.0.2) (2026-12-17)

A small update, and the first one to arrive through **Check for Updates…** under the new name.

### Fixes

* **Mac:** the Now Playing label stays on its bar while the artwork in the sidebar folds in and out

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
