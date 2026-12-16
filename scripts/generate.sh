#!/bin/sh
# Generates NaviTunes.xcodeproj from project.yml. The project is not checked in.
set -eu
cd "$(dirname "$0")/.."
if ! command -v xcodegen >/dev/null 2>&1; then
    echo "XcodeGen is missing: brew install xcodegen" >&2
    exit 1
fi
xcodegen generate
