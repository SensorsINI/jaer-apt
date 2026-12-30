#!/usr/bin/env bash
# Offline publisher test. No GitHub credentials, uploads or persistent keys.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
export GNUPGHOME=$work/keys
trap 'gpgconf --kill all || true; rm -rf "$work"' EXIT
cd "$work"
mkdir -m700 keys
gpg --batch --passphrase '' --quick-gen-key 'Pilot <pilot@example.invalid>' rsa2048 cert 1d
primary=$(gpg --with-colons --list-keys | awk -F: '$1=="fpr"{print $10}')
gpg --batch --passphrase '' --quick-add-key "$primary" rsa2048 sign 1d
SIGNER=$(gpg --with-colons --list-keys | awk -F: '$1=="fpr"{s=$10} END{print s}')
export SIGNER
gpg --export "$primary" > archive.gpg
mkdir -p pkg/DEBIAN
install -Dm644 archive.gpg pkg/usr/share/keyrings/jaer-archive-keyring.gpg
install -Dm644 "$here/jaer.sources" pkg/usr/share/jaer-apt/jaer.sources
prev=()
for i in 1 2 3; do
    printf 'Package: jaer\nVersion: 1.0.%d\nArchitecture: amd64\nMaintainer: Pilot <pilot@example.invalid>\nDescription: disposable pilot\n' "$i" > pkg/DEBIAN/control
    dpkg-deb --root-owner-group --build pkg "$i.deb"
    jq -n --arg i "$i" --arg sha "$(sha256sum "$i.deb" | cut -d' ' -f1)" \
        '{draft:false,prerelease:false,tag_name:("1.0."+$i),assets:[{id:($i|tonumber),name:("jAER_linux-amd64_1_0_"+$i+".deb"),digest:("sha256:"+$sha)}]}' > "$i.json"
    bash "$here/stage.sh" "$i.json" "$i.deb" archive.gpg "site$i" "${prev[@]}"
    bash "$here/sign.sh" archive.gpg "site$i/dists/stable"
    prev=("site$i")
done
[[ $(grep -c '^Package: jaer$' site3/dists/stable/main/binary-amd64/Packages) == 2 ]]
bash "$here/stage.sh" 3.json 3.deb archive.gpg renewed site3
cmp renewed/manifest.json site3/manifest.json
mkdir -p empty lists/partial cache/archives/partial
touch status
sed -e "s|https://apt.jaerproject.org|file:$work/site3|" -e "s|Signed-By: .*|Signed-By: $work/archive.gpg|" "$here/jaer.sources" > test.sources
export APT_CONFIG=$work/apt.conf
cat > apt.conf <<EOF
Dir::Etc::parts "$work/empty";
Dir::Etc::main "/dev/null";
Dir::Etc::sourcelist "$work/test.sources";
Dir::Etc::sourceparts "$work/empty";
Dir::State "$work";
Dir::State::status "$work/status";
Dir::Cache "$work/cache";
Dir::Log "$work";
Acquire::Languages "none";
EOF
# First installation must be safe against a signed empty repository too.
mkdir -p initial/pool/main
bash "$here/index.sh" initial
bash "$here/sign.sh" archive.gpg initial/dists/stable
sed -i 's|/site3$|/initial|' test.sources
grep -q '/initial$' test.sources
apt-get --error-on=any update
[[ -z $(apt-cache showpkg jaer) ]]
sed -i 's|/initial$|/site3|' test.sources
apt-get --error-on=any update
apt-get download jaer
cmp jaer_1.0.3_amd64.deb 3.deb
reject() {
    if bash "$here/stage.sh" "$@"; then echo 'Unexpected acceptance' >&2; exit 1; fi
}
reject 2.json 2.deb archive.gpg downgrade site3
reject 3.json 2.deb archive.gpg mismatch
jq '.prerelease=true' 3.json > rc.json
reject rc.json 3.deb archive.gpg rc
jq '.assets[0].id=99' 3.json > changed.json
reject changed.json 3.deb archive.gpg changed site3
jq '.draft=true' 3.json > draft.json
reject draft.json 3.deb archive.gpg draft
jq '.assets += .assets' 3.json > duplicate.json
reject duplicate.json 3.deb archive.gpg duplicate
jq '.tag_name="01.0.3" | .assets[0].name="jAER_linux-amd64_01_0_3.deb"' 3.json > invalid.json
if jq -e -f "$here/candidate.jq" invalid.json; then exit 1; fi
echo 'Publisher pilot passed'
