#!/usr/bin/env bash
# Validate the release and package without executing any package code.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
json=$1 deb=$2 key=$3 site=$4 previous=${5-}
[[ ! -e "$site" ]]
tag=$(jq -er 'select(.draft == false and .prerelease == false) | .tag_name' "$json")
[[ $tag =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
name="jAER_linux-amd64_${tag//./_}.deb"
asset=$(jq -ce --arg name "$name" '[.assets[] | select(.name==$name)] | select(length==1) | .[0]' "$json")
digest=$(sha256sum "$deb" | cut -d' ' -f1)
jq -e --arg hash "sha256:$digest" '.digest==$hash and (.id|type=="number")' <<< "$asset" >/dev/null
[[ $(dpkg-deb -f "$deb" Package) == jaer ]]
[[ $(dpkg-deb -f "$deb" Version) == "$tag" ]]
[[ $(dpkg-deb -f "$deb" Architecture) == amd64 ]]
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for member in usr/share/keyrings/jaer-archive-keyring.gpg usr/share/jaer-apt/jaer.sources; do
    dpkg-deb --fsys-tarfile "$deb" | tar -xOf - "./$member" > "$tmp/${member##*/}"
done
cmp "$tmp/jaer-archive-keyring.gpg" "$key"
cmp "$tmp/jaer.sources" "$here/jaer.sources"
mkdir -p "$site/pool/main"
jq --arg version "$tag" --arg sha "$digest" '{version:$version,sha256:$sha,asset_id:.id}' <<< "$asset" > "$site/manifest.json"
if [[ -n $previous ]]; then
    old=$(jq -er .version "$previous/manifest.json")
    [[ $old =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
    dpkg --compare-versions "$tag" ge "$old"
    if [[ "$tag" == "$old" ]]; then
        jq 'del(.previous)' "$previous/manifest.json" > "$tmp/current"
        cmp "$site/manifest.json" "$tmp/current"
        jq '.previous // empty' "$previous/manifest.json" > "$tmp/retain"
    else
        jq 'del(.previous)' "$previous/manifest.json" > "$tmp/retain"
    fi
    if [[ -s $tmp/retain ]]; then
        retained=$(jq -er .version "$tmp/retain")
        [[ $retained =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
        dpkg --compare-versions "$tag" gt "$retained"
        prior="jaer_${retained}_amd64.deb"
        [[ $(sha256sum "$previous/pool/main/$prior" | cut -d' ' -f1) == "$(jq -r .sha256 "$tmp/retain")" ]]
        cp "$previous/pool/main/$prior" "$site/pool/main/"
        jq --slurpfile prev "$tmp/retain" '.previous=$prev[0]' "$site/manifest.json" > "$tmp/merged"
        mv "$tmp/merged" "$site/manifest.json"
    fi
fi
cp "$deb" "$site/pool/main/jaer_${tag}_amd64.deb"
bash "$here/index.sh" "$site"
if [[ -n $previous ]]; then
    bin=dists/stable/main/binary-amd64
    for f in "$previous/$bin"/Packages{,.gz}; do
        cp "$f" "$site/$bin/by-hash/SHA256/$(sha256sum "$f" | cut -d' ' -f1)"
        cp "$f" "$site/$bin/by-hash/SHA512/$(sha512sum "$f" | cut -d' ' -f1)"
    done
fi
[[ $(du -sb "$site" | cut -f1) -lt 950000000 ]]
