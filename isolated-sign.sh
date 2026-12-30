#!/usr/bin/env bash
# Import exactly one secret signing subkey into a fresh, short-lived keyring.
set -euo pipefail
set +x
umask 077
: "${APT_SIGNING_SUBKEY:?}" "${APT_SIGNING_PASSPHRASE:?}"
export -n APT_SIGNING_SUBKEY APT_SIGNING_PASSPHRASE
here=$(cd "$(dirname "$0")" && pwd)
keyring=$1 fingerprints=$2 suite=$3
primary=$(awk '$1=="Primary" {print $2}' "$fingerprints")
SIGNER=$(awk '$1=="Signing" {print $2}' "$fingerprints")
[[ $primary =~ ^[A-F0-9]{40}$ && $SIGNER =~ ^[A-F0-9]{40}$ && $primary != "$SIGNER" ]]
export SIGNER GNUPGHOME
GNUPGHOME=$(mktemp -d)
trap 'gpgconf --kill all || true; rm -rf "$GNUPGHOME"' EXIT
printf '%s\n' "$APT_SIGNING_SUBKEY" | gpg --batch --quiet --import
unset APT_SIGNING_SUBKEY
# GnuPG field 15: # is a missing primary, + is a locally available secret.
gpg --batch --with-colons --with-subkey-fingerprint --list-secret-keys |
awk -F: '$1=="sec" || $1=="ssb" {kind=$1; avail=$15; usage=$12}
         $1=="fpr" {print kind,avail,$10,(usage~/s/?"sign":"other")}' |
cmp - <(printf 'sec # %s other\nssb + %s sign\n' "$primary" "$SIGNER")
gpg --batch --with-colons --with-subkey-fingerprint --show-keys "$keyring" |
awk -F: '$1=="fpr" {print $10}' | cmp - <(printf '%s\n' "$primary" "$SIGNER")
APT_SIGNING_PASSPHRASE="$APT_SIGNING_PASSPHRASE" bash "$here/sign.sh" "$keyring" "$suite"
