#!/bin/bash
# Starts a local Navidrome test server (reachable on 127.0.0.1 only).
# On the first start, test music and credentials (DevServer/dev.env) are generated.
set -euo pipefail

cd "$(dirname "$0")"

if ! command -v navidrome >/dev/null; then
  echo "Navidrome is missing: brew install navidrome" >&2
  exit 1
fi

./make-test-library.sh

if [ ! -f dev.env ]; then
  password=$(LC_ALL=C tr -dc 'a-zA-Z0-9' </dev/urandom | head -c 20 || true)
  cat > dev.env <<EOF
NAVIDROME_TEST_URL=http://127.0.0.1:45330
NAVIDROME_TEST_USER=admin
NAVIDROME_TEST_PASSWORD=$password
EOF
  chmod 600 dev.env
  echo "Created credentials for the test server in DevServer/dev.env."
fi

set -a
# shellcheck disable=SC1091
source dev.env
set +a

mkdir -p data

export ND_MUSICFOLDER="$PWD/music"
export ND_DATAFOLDER="$PWD/data"
export ND_ADDRESS="127.0.0.1"
export ND_PORT="45330"
export ND_LOGLEVEL="info"
# Creates the user "admin" on the first start.
export ND_DEVAUTOCREATEADMINPASSWORD="$NAVIDROME_TEST_PASSWORD"
# The test server must not send anything to the outside.
export ND_ENABLEINSIGHTSCOLLECTOR="false"
export ND_ENABLEEXTERNALSERVICES="false"
export ND_SCANNER_SCANONSTARTUP="true"

exec navidrome
