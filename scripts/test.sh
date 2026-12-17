#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
swift test --package-path Yl33lyMusic-kit "$@"
