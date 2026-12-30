#!/usr/bin/env bash
# Verify both signatures and require the same cleartext and exact signing subkey.
set -euo pipefail
keyring=$(realpath "$1")
cd "$2"
[[ $SIGNER =~ ^[A-F0-9]{40}$ ]]
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
verify() {
    gpgv --status-fd 1 --keyring "$keyring" "$@" |
        awk '$2=="VALIDSIG" {print $3}' | cmp - <(printf '%s\n' "$SIGNER")
}
verify --output "$tmp/plain" InRelease
cmp "$tmp/plain" Release
verify Release.gpg Release
