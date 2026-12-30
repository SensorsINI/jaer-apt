#!/usr/bin/env bash
# Exercise the exact publisher scripts against fake GitHub and HTTPS services.
set -euo pipefail
cd "$(dirname "$0")"
export fixture
fixture=$(mktemp -d)
export GNUPGHOME=$fixture/keys
trap 'gpgconf --kill all || true; rm -rf "$fixture"' EXIT
mkdir -m700 "$GNUPGHOME"
mkdir "$fixture/public" "$fixture/bin"
cp *.sh *.jq feed.html jaer.sources "$fixture/"
cd "$fixture"
gpg --batch --passphrase '' --quick-gen-key 'Feed test <test@example.invalid>' rsa4096 cert 60d
primary=$(gpg --with-colons --list-keys | awk -F: '$1=="fpr"{print $10}')
gpg --batch --passphrase '' --quick-add-key "$primary" rsa3072 sign 60d
export SIGNER
SIGNER=$(gpg --with-colons --list-keys | awk -F: '$1=="fpr"{s=$10} END{print s}')
key=public/jaer-archive-keyring.gpg
gpg --export "$primary" > "$key"
gpg --armor --export "$primary" > public/jaer.asc
printf 'Primary %s\nSigning %s\n' "$primary" "$SIGNER" > public/fingerprints.txt
cat > bin/gh <<'MOCK'
#!/usr/bin/env bash
set -eu
case "$1" in
  api) echo '{"head_branch":"main","head_repository":{"full_name":"SensorsINI/jaer-apt"},"path":".github/workflows/signing.yml","event":"workflow_dispatch"}';;
  run) cp -r "$fixture/run$3/site" "${!#}";;
  *) exit 1;;
esac
MOCK
cat > bin/curl <<'MOCK'
#!/usr/bin/env bash
set -eu
out=
for arg; do
    case "$arg" in
        https://apt.jaerproject.org/*) source="$fixture/live/${arg#https://apt.jaerproject.org/}";;
        */actions/runs/42) echo '{"id":42,"event":"push","head_branch":"1.0.0","path":".github/workflows/release.yml","head_repository":{"full_name":"SensorsINI/jaer"},"head_sha":"abc"}'; exit;;
        */actions/runs/42/jobs*) cat "$fixture/jobs"; exit;;
        */actions/runs/42/approvals) echo '[{"state":"approved","environments":[{"name":"publish-release"}]}]'; exit;;
        */releases/latest) cat "$fixture/latest"; exit;;
        */releases/download/*) source="$fixture/pkg.deb";;
    esac
    if [[ ${prev:-} == -o ]]; then out=$arg; fi
    prev=$arg
done
if [[ $out == /dev/null ]]; then
    if [[ -e $source ]]; then echo 200; else echo 404; fi
elif [[ -n $out ]]; then cp "$source" "$out"
else cat "$source"; fi
MOCK
chmod +x bin/*
export PATH="$fixture/bin:$PATH" GITHUB_STEP_SUMMARY=$fixture/summary ALLOW_BOOTSTRAP=true
suite=dists/stable
reject() {
    if "$@" > failed.log 2>&1; then echo "Unexpected success: $*" >&2; exit 1; fi
}
prepare() {
    mkdir "run$1"
    export GITHUB_OUTPUT=$fixture/run$1/output GITHUB_RUN_ID=$1
    bash feed.sh prepare "$fixture/run$1" "$2" "${3-}"
}
publish() {
    local site=run$1/site
    sed -n 's/^metadata=//p' "run$1/output" | base64 -d | cmp - "$site/$suite/Release"
    bash sign.sh "$key" "$site/$suite"
    bash feed.sh verify "$site"
    bash feed.sh guard "$(sed -n 's/^parent=//p' "run$1/output")" "run$1/before"
    cp -r "$site" "published$1"
    ln -sfn "published$1" live
    bash feed.sh smoke "$site" "run$1/after"
}
prepare 1 bootstrap
publish 1
reject bash feed.sh guard empty unused
prepare 2 schedule
[[ ! -d run2/site ]]
mkdir -p pkg/DEBIAN
printf 'Package: jaer\nVersion: 1.0.0\nArchitecture: amd64\nMaintainer: Test <test@example.invalid>\nDescription: test\n' > pkg/DEBIAN/control
install -Dm644 "$key" "pkg/usr/share/keyrings/jaer-archive-keyring.gpg"
install -Dm644 jaer.sources pkg/usr/share/jaer-apt/jaer.sources
dpkg-deb --root-owner-group --build pkg pkg.deb
sha=$(sha256sum pkg.deb | cut -d' ' -f1)
jq -n --arg sha "$sha" '{tag_name:"1.0.0",draft:false,prerelease:false,assets:[{name:"jAER_linux-amd64_1_0_0.deb",id:1,digest:("sha256:"+$sha)}]}' > latest
jq -n --arg sha "$sha" '{jobs:[{name:"publish-release",run_id:42,head_sha:"abc",status:"completed",conclusion:"success",steps:[{name:("APT amd64 SHA256 "+$sha),conclusion:"success"}]}]}' > jobs
prepare 3 release 42
publish 3
reject bash feed.sh guard "$(sed -n 's/^parent=//p' run3/output)" stale
mv run3/site run3/missing
reject prepare 4 renew
mv run3/missing run3/site
echo garbage >> run3/site/manifest.json
reject prepare 5 renew
cp live/manifest.json run3/site/
echo garbage >> run3/site/pool/main/jaer_1.0.0_amd64.deb
reject prepare 6 renew
cp pkg.deb run3/site/pool/main/jaer_1.0.0_amd64.deb
echo invalid > latest
# Simulate the scheduled run one week later without changing the system clock.
cat > bin/date <<'MOCK'
#!/usr/bin/env bash
if [[ $* == '+%s' ]]; then /usr/bin/date -d '+7 days' +%s; else /usr/bin/date "$@"; fi
MOCK
chmod +x bin/date
prepare 7 schedule
cmp run7/site/manifest.json run3/site/manifest.json
cmp run7/site/pool/main/jaer_1.0.0_amd64.deb pkg.deb
publish 7
# Real APT must accept the extra Release fields and download from the renewed feed.
mkdir -p empty lists/partial cache/archives/partial
touch status
sed -e "s|https://apt.jaerproject.org|file:$fixture/live|" -e "s|Signed-By: .*|Signed-By: $fixture/$key|" jaer.sources > test.sources
export APT_CONFIG=$fixture/apt.conf
cat > apt.conf <<CONF
Dir::Etc::parts "$fixture/empty";
Dir::Etc::main "/dev/null";
Dir::Etc::sourcelist "$fixture/test.sources";
Dir::Etc::sourceparts "$fixture/empty";
Dir::State "$fixture";
Dir::State::status "$fixture/status";
Dir::Cache "$fixture/cache";
Dir::Log "$fixture";
Acquire::Languages "none";
CONF
apt-get --error-on=any update
apt-get download jaer
cmp jaer_1.0.0_amd64.deb pkg.deb
echo corrupt >> live/jaer.asc
reject bash feed.sh smoke run7/site check
echo 'Feed lifecycle tests passed'
