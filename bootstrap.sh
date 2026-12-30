#!/usr/bin/env bash
# Only generate the first, empty repository. Never refresh a populated feed this way.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
site=$1
bash "$here/check-public.sh" "$here/public"
mkdir "$site"
mkdir -p "$site/pool/main"
cp "$here/public/jaer.asc" "$here/public/fingerprints.txt" "$site/"
bash "$here/index.sh" "$site"
bin=$site/dists/stable/main/binary-amd64
[[ -f "$bin/Packages" && ! -s "$bin/Packages" ]]
gzip -dc "$bin/Packages.gz" | cmp - "$bin/Packages"
grep -q '^Acquire-By-Hash: yes$' "$site/dists/stable/Release"
