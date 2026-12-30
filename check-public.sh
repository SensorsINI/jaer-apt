#!/usr/bin/env bash
# No access to a maintainer's default keyring.
set -euo pipefail
cd "${1:-public}"
export GNUPGHOME
GNUPGHOME=$(mktemp -d)
trap 'gpgconf --kill all; rm -rf "$GNUPGHOME"' EXIT
grep -qx -- '-----BEGIN PGP PUBLIC KEY BLOCK-----' jaer.asc
gpg --batch --dearmor < jaer.asc | cmp - jaer-archive-keyring.gpg
gpg --batch --with-colons --with-subkey-fingerprint --show-keys jaer-archive-keyring.gpg |
awk -F: -v now="$(date +%s)" '
  $1=="sec" || $1=="ssb" {exit 1}
  $1=="pub" || $1=="sub" {
    if ($2 ~ /[erdi]/ || $4!=1 || $7<=now+30*86400) exit 1
    if ($7<=now+180*86400) print "::warning::Review APT key rotation, expiry within 180 days" > "/dev/stderr"
    if ($1=="pub" && ($3!=4096 || $12!~/c/ || $12~/s/)) exit 1
    if ($1=="sub" && ($3!=3072 || $12!~/s/)) exit 1
    type=$1
  }
  $1=="fpr" {print type=="pub"?"Primary":"Signing", $10; count++}
  END {if (count!=2) exit 1}
' | cmp - fingerprints.txt
grep -qxE 'Primary [A-F0-9]{40}' fingerprints.txt
grep -qxE 'Signing [A-F0-9]{40}' fingerprints.txt
