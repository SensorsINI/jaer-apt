#!/usr/bin/env bash
# Public GitHub API, no write token. Only stable Latest, no shell evaluation of metadata.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsS --retry 3 https://api.github.com/repos/SensorsINI/jaer/releases/latest > "$tmp/latest.json"
tag=$(jq -e -f "$here/candidate.jq" "$tmp/latest.json" | jq -er .version)
[[ $tag =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 --max-filesize 500000000 \
    "https://github.com/SensorsINI/jaer/releases/download/$tag/jAER_linux-amd64_${tag//./_}.deb" -o "$tmp/jaer.deb"
bash "$here/stage.sh" "$tmp/latest.json" "$tmp/jaer.deb" "$@"
