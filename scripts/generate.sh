#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if ! command -v xcodegen >/dev/null 2>&1; then
    echo "XcodeGen is missing: brew install xcodegen" >&2
    exit 1
fi
printf 'MARKETING_VERSION = %s\n' "$(cat version.txt)" > Config/Version.xcconfig
xcodegen generate
