#!/usr/bin/env bash
# All paths are supplied by the workflow. No private keys in these jobs.
set -euo pipefail
export LC_ALL=C
here=$(cd "$(dirname "$0")" && pwd)
base=https://apt.jaerproject.org
suite=dists/stable
public=$here/public
export SIGNER
SIGNER=$(awk '/^Signing /{print $2}' "$public/fingerprints.txt")

# Bind every served file (including the manifest and retained packages) to Release.
inventory() (
    cd "$1"
    [[ -z $(find . ! -type f ! -type d -print -quit) ]]
    find . -type f ! -path "./$suite/Release" ! -path "./$suite/InRelease" \
        ! -path "./$suite/Release.gpg" -print0 |
        sort -z | xargs -0 -r sha256sum -z | sha256sum | cut -d' ' -f1
)

field() {
    awk -v key="$2:" '$1==key {sub(/^[^:]+: /,""); print; n++} END{if(n!=1)exit 1}' "$1/Release"
}

verify_site() {
    local site=$1 expected
    bash "$here/verify.sh" "$public/jaer-archive-keyring.gpg" "$site/$suite"
    expected=$(field "$site/$suite" X-Jaer-Site-SHA256)
    [[ $expected =~ ^[a-f0-9]{64}$ ]]
    inventory "$site" | cmp - <(echo "$expected")
    cmp "$site/jaer.asc" "$public/jaer.asc"
    cmp "$site/fingerprints.txt" "$public/fingerprints.txt"
}

read_live() {
    local dir=$1
    mkdir -p "$dir"
    for f in Release InRelease Release.gpg; do
        curl --proto '=https' -fsS --retry 3 --max-time 45 --max-filesize 1048576 \
            "$base/$suite/$f" -o "$dir/$f"
    done
    bash "$here/verify.sh" "$public/jaer-archive-keyring.gpg" "$dir"
}

first_only() {
    local status
    for path in "$suite/InRelease" "$suite/Release" manifest.json; do
        status=$(curl --proto '=https' -sS --max-time 30 -o /dev/null -w '%{http_code}' "$base/$path")
        [[ $status == 404 ]] || { echo "Bootstrap refused: $path returned $status" >&2; exit 1; }
    done
}

# Restore only the immutable artifact whose signed metadata is currently live.
restore() {
    local dir=$1 id
    id=$(field "$dir/live" X-Jaer-Run)
    [[ $id =~ ^[1-9][0-9]{0,18}$ ]]
    gh api "repos/SensorsINI/jaer-apt/actions/runs/$id" |
        jq -e '.head_branch=="main" and .head_repository.full_name=="SensorsINI/jaer-apt"
          and .path==".github/workflows/signing.yml" and (.event=="workflow_dispatch" or .event=="schedule")' >/dev/null
    gh run download "$id" -R SensorsINI/jaer-apt -n verified-apt-site -D "$dir/previous"
    cmp "$dir/live/InRelease" "$dir/previous/$suite/InRelease"
    verify_site "$dir/previous"
}

stamp() {
    local site=$1 id=$2 hash
    [[ $id =~ ^[1-9][0-9]{0,18}$ ]]
    hash=$(inventory "$site")
    printf 'X-Jaer-Run: %s\nX-Jaer-Site-SHA256: %s\n' "$id" "$hash" >> "$site/$suite/Release"
}

renew() {
    local old=$1 new=$2
    verify_site "$old"
    [[ ! -e $new ]]
    cp -r "$old" "$new"
    # Keep all package and index bytes unchanged. Only metadata dates and signatures change.
    rm "$new/$suite/InRelease" "$new/$suite/Release.gpg"
    sed -i -e '/^X-Jaer-/d' -e "s/^Date:.*/Date: $(date -u -R)/" \
        -e "s/^Valid-Until:.*/Valid-Until: $(date -u -Rd '+30 days')/" "$new/$suite/Release"
}

prepare() {
    local dir=$1 mode=$2 run=${3-} site=$1/site expiry remaining
    [[ ! -e $site ]]
    if [[ $mode == bootstrap ]]; then
        [[ -z $run && ${ALLOW_BOOTSTRAP:-} == true ]]
        first_only
        bash "$here/bootstrap.sh" "$site"
        echo '{}' > "$site/manifest.json"
        echo 'parent=empty' >> "$GITHUB_OUTPUT"
    else
        read_live "$dir/live"
        expiry=$(field "$dir/live" Valid-Until)
        remaining=$(( $(date -ud "$expiry" +%s) - $(date +%s) ))
        if (( remaining < 14*86400 )); then echo "::warning::APT expires $expiry"; fi
        if [[ $mode == schedule ]] && (( remaining > 24*86400 )); then
            echo "No renewal due. Valid until $expiry"
            return
        fi
        restore "$dir"
        echo "parent=$(sha256sum "$dir/live/InRelease" | cut -d' ' -f1)" >> "$GITHUB_OUTPUT"
        if [[ $mode == release && -n $run ]]; then
            bash "$here/approved-release.sh" "$run" "$site" "$dir/previous"
        elif [[ $mode == schedule || $mode == renew ]] && [[ -z $run ]]; then
            renew "$dir/previous" "$site"
        else
            echo 'Specify a release run, or choose renew or bootstrap.' >&2
            exit 1
        fi
    fi
    cp "$public/jaer.asc" "$public/fingerprints.txt" "$site/"
    cp "$here/feed.html" "$site/index.html"
    [[ $(du -sb "$site" | cut -f1) -lt 950000000 ]]
    stamp "$site" "$GITHUB_RUN_ID"
    cat "$site/manifest.json" >> "$GITHUB_STEP_SUMMARY"
    echo "metadata=$(base64 -w0 "$site/$suite/Release")" >> "$GITHUB_OUTPUT"
}

# Check immutable package contents as well as the signed indexes after deployment.
smoke() {
    local site=$1 tmp=$2
    verify_site "$site"
    read_live "$tmp"
    for f in InRelease Release Release.gpg; do cmp "$site/$suite/$f" "$tmp/$f"; done
    (
        cd "$site"
        shopt -s nullglob
        for f in index.html jaer.asc manifest.json fingerprints.txt "$suite"/main/binary-amd64/Packages{,.gz} pool/main/*.deb; do
            curl --proto '=https' -fsS --max-time 180 "$base/$f" | cmp - "$f"
        done
    )
}

case "$1" in
    prepare) prepare "$2" "$3" "${4-}" ;;
    verify) verify_site "$2" ;;
    guard)
        if [[ $2 == empty ]]; then first_only
        else
            read_live "$3"
            echo "$2  $3/InRelease" | sha256sum -c -
        fi ;;
    smoke) smoke "$2" "$3" ;;
    *) exit 2 ;;
esac
