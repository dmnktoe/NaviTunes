# Changelog

## [1.1.0](https://github.com/dmnktoe/NaviTunes/compare/v1.0.0...v1.1.0) (2026-12-17)


### What’s New

* give a server a display name ([#40](https://github.com/dmnktoe/NaviTunes/issues/40)) ([ed312ff](https://github.com/dmnktoe/NaviTunes/commit/ed312ff3418de9490fee4558a9051c9d2ad6948f))
* **ios:** add a volume slider to the player ([#45](https://github.com/dmnktoe/NaviTunes/issues/45)) ([6d0342b](https://github.com/dmnktoe/NaviTunes/commit/6d0342beba482641214232e0428fdf4b31cab76e))
* **ios:** blend the player into its artwork and link the artist ([#49](https://github.com/dmnktoe/NaviTunes/issues/49)) ([ee15e24](https://github.com/dmnktoe/NaviTunes/commit/ee15e2488c9289608852f87fcec691292b4d34af))
* **ios:** move settings into a More tab with an equalizer ([#47](https://github.com/dmnktoe/NaviTunes/issues/47)) ([2e36624](https://github.com/dmnktoe/NaviTunes/commit/2e36624d2e64168bb79dc908be7c4d000977a9ee))
* **ios:** rebuild the library home in the style of Music ([#48](https://github.com/dmnktoe/NaviTunes/issues/48)) ([399c4c4](https://github.com/dmnktoe/NaviTunes/commit/399c4c47e7f9757004804b8c6f001ad419e3a6cc))
* **ios:** scroll long titles in the player with MarqueeLabel ([#46](https://github.com/dmnktoe/NaviTunes/issues/46)) ([6414f75](https://github.com/dmnktoe/NaviTunes/commit/6414f7506ef6cde40ff1a38e46f3b990809b9aef))
* **ios:** show the player full screen with the artwork behind the status bar ([#50](https://github.com/dmnktoe/NaviTunes/issues/50)) ([9fe1b8d](https://github.com/dmnktoe/NaviTunes/commit/9fe1b8dd80e877c16788f37b8f760d211719ca6a))
* **mac:** give the artist page a header with photo and biography ([#54](https://github.com/dmnktoe/NaviTunes/issues/54)) ([90ae9d5](https://github.com/dmnktoe/NaviTunes/commit/90ae9d5994d48ce93788a1b8144b24ec060c4c33))


### Fixes

* **ios:** activate the audio session for radio off the main thread ([1763ad3](https://github.com/dmnktoe/NaviTunes/commit/1763ad3e58eb2d09cdeb3bb46c37a90ff7a5dc84))
* **ios:** activate the audio session for radio off the main thread ([8330125](https://github.com/dmnktoe/NaviTunes/commit/8330125d097573af6ced580631ee950d59b72565))
* **ios:** close the gap under an artist's name without a biography and keep the sort button neutral over the photo ([#43](https://github.com/dmnktoe/NaviTunes/issues/43)) ([b44e904](https://github.com/dmnktoe/NaviTunes/commit/b44e904ead666393303b98fc88c93c37e4fc6b10))
* **ios:** close the player by dragging it down ([#53](https://github.com/dmnktoe/NaviTunes/issues/53)) ([a94a6ef](https://github.com/dmnktoe/NaviTunes/commit/a94a6efe5f89d534b86b51dd6eac79dbb2cff819))
* **ios:** drop the now-playing banner above the radio stations ([#44](https://github.com/dmnktoe/NaviTunes/issues/44)) ([a6c802f](https://github.com/dmnktoe/NaviTunes/commit/a6c802f529b85e273af96009875a9537ae2b61ee))
* **mac:** keep the sidebar's add buttons visible instead of showing them on hover ([#39](https://github.com/dmnktoe/NaviTunes/issues/39)) ([4b8901f](https://github.com/dmnktoe/NaviTunes/commit/4b8901fffca8ad7d9bfa69894815856a49bee53e))
* **mac:** keep the view switcher in the toolbar outside the music view ([#51](https://github.com/dmnktoe/NaviTunes/issues/51)) ([c161c57](https://github.com/dmnktoe/NaviTunes/commit/c161c57e0299b6f2919abb8dbfa3e87ab816ebab))
* **mac:** stop the view switcher from redrawing the main window ([#52](https://github.com/dmnktoe/NaviTunes/issues/52)) ([2e68c06](https://github.com/dmnktoe/NaviTunes/commit/2e68c06e3e4d193bdb530941ef66d8662ed9e79d))

## 1.0.0 (2026-12-17)

The first release of NaviTunes, a native Navidrome client for the Mac.

### Features

* **Library:** a local mirror of the server with background sync, search that ignores case and accents, ratings, favourites, playlists, smart playlists with rules, several servers, offline downloads and undo
* **Playback:** gapless playback, crossfade, ReplayGain, a ten-band equalizer, a queue shared with the server, lyrics, internet radio, similar-song mixes and scrobbling to Navidrome
* **Mac:** track table, column browser, album grid, Cover Flow, mini player, menu bar player, Get Info, duplicate and gap checks, a keyboard shortcut for everything, and updates through Sparkle
* English, with a German translation
