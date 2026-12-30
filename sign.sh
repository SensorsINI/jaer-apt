#!/usr/bin/env bash
# Sign an already generated Release file in an isolated GnuPG home.
set -euo pipefail
set +x
export -n APT_SIGNING_PASSPHRASE
: "${GNUPGHOME:?}" "${SIGNER:?full subkey fingerprint required}"
[[ $SIGNER =~ ^[A-F0-9]{40}$ ]]
here=$(cd "$(dirname "$0")" && pwd)
keyring=$(realpath "$1")
cd "$2"
sign() {
    gpg --batch --yes --pinentry-mode loopback --passphrase-fd 0 \
        --local-user "$SIGNER!" --digest-algo SHA256 "$@" <<< "${APT_SIGNING_PASSPHRASE-}"
}
sign --output InRelease --clearsign Release
sign --armor --output Release.gpg --detach-sign Release
bash "$here/verify.sh" "$keyring" "$PWD"
