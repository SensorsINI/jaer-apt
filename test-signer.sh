#!/usr/bin/env bash
# Exercise the real job boundary using only a disposable password-protected subkey.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
export GNUPGHOME=$work/home
trap 'gpgconf --kill all || true; rm -rf "$work"' EXIT
cd "$work"
mkdir -m700 home
reject() {
    if "$@" > "$work/negative.log" 2>&1; then
        echo "Unexpected success: $1" >&2
        exit 1
    fi
}
bash "$here/bootstrap.sh" site
reject bash "$here/bootstrap.sh" site
suite=site/dists/stable
pass=$(head -c 24 /dev/urandom | base64)
fixture() {
    gpg --batch --pinentry-mode loopback --passphrase-fd 3 "$@" 3<<< "$pass"
}
fixture --quick-gen-key 'Disposable CI <test@example.invalid>' rsa2048 cert 1d
primary=$(gpg --with-colons --list-keys | awk -F: '$1=="fpr"{print $10}')
fixture --quick-add-key "$primary" rsa2048 sign 1d
SIGNER=$(gpg --with-colons --list-keys | awk -F: '$1=="fpr"{s=$10} END{print s}')
export SIGNER
gpg --export "$primary" > archive.gpg
printf 'Primary %s\nSigning %s\n' "$primary" "$SIGNER" > pins
invoke=(bash "$here/isolated-sign.sh" archive.gpg pins "$suite")
export APT_SIGNING_PASSPHRASE="$pass"
export APT_SIGNING_SUBKEY
APT_SIGNING_SUBKEY=$(fixture --armor --export-secret-keys "$primary")
reject "${invoke[@]}"
APT_SIGNING_SUBKEY=$(fixture --armor --export-secret-subkeys "$SIGNER!")
reject bash "$here/isolated-sign.sh" archive.gpg "$here/public/fingerprints.txt" "$suite"
reject env APT_SIGNING_PASSPHRASE=incorrect "${invoke[@]}"
[[ ! -e $suite/InRelease && ! -e $suite/Release.gpg ]]
"${invoke[@]}"
unset APT_SIGNING_SUBKEY APT_SIGNING_PASSPHRASE
verify=(bash "$here/verify.sh" archive.gpg "$suite")
reject env SIGNER="$primary" "${verify[@]}"
cp "$suite/Release" pristine
echo altered >> "$suite/Release"
reject "${verify[@]}"
cp pristine "$suite/Release"
truncate -s 0 "$suite/Release.gpg"
reject "${verify[@]}"
echo 'Isolated signing tests passed'
