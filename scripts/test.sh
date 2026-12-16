#!/bin/sh
# Builds every target of NaviTunes-kit and runs its tests on the Mac. Extra arguments go to
# `swift test`, e.g. `scripts/test.sh --filter LibraryStoreTests`.
#
# The player tests need an audio output and are off by default:
#   NAVITUNES_AUDIO_DEVICE_TESTS=1 scripts/test.sh --filter AudioEngineTests
set -eu
cd "$(dirname "$0")/.."
swift test --package-path NaviTunes-kit "$@"
