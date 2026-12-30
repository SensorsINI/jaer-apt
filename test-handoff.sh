#!/usr/bin/env bash
# Offline fixture for the application-to-publisher handoff. No GitHub or signing access.
set -euo pipefail
cd "$(dirname "$0")"
export fixture
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture/pkg/DEBIAN"
printf 'Package: jaer\nVersion: 1.0.0\nArchitecture: amd64\nMaintainer: Pilot <pilot@example.invalid>\nDescription: handoff test\n' > "$fixture/pkg/DEBIAN/control"
install -Dm644 public/jaer-archive-keyring.gpg "$fixture/pkg/usr/share/keyrings/jaer-archive-keyring.gpg"
install -Dm644 jaer.sources "$fixture/pkg/usr/share/jaer-apt/jaer.sources"
dpkg-deb --root-owner-group --build "$fixture/pkg" "$fixture/pkg.deb"
digest=$(sha256sum "$fixture/pkg.deb" | cut -d' ' -f1)
jq -n --arg sha "$digest" '{tag_name:"1.0.0",draft:false,prerelease:false,assets:[{name:"jAER_linux-amd64_1_0_0.deb",id:1,digest:("sha256:"+$sha)}]}' > "$fixture/latest"
jq -n --arg sha "$digest" '{jobs:[{name:"publish-release",run_id:123,head_sha:"abc",status:"completed",conclusion:"success",steps:[{name:("APT amd64 SHA256 "+$sha),conclusion:"success"}]}]}' > "$fixture/jobs"
cat > "$fixture/curl" <<'MOCK'
#!/usr/bin/env bash
set -eu
case "$*" in
    */releases/latest) cat "$fixture/latest";;
    */actions/runs/123) echo '{"id":123,"event":"push","head_branch":"1.0.0","head_sha":"abc","path":".github/workflows/release.yml","head_repository":{"full_name":"SensorsINI/jaer"}}';;
    */actions/runs/123/approvals) echo '[{"state":"approved","environments":[{"name":"publish-release"}]}]';;
    */actions/runs/123/jobs?per_page=100) cat "$fixture/jobs";;
    */releases/download/1.0.0/jAER_linux-amd64_1_0_0.deb*) cp "$fixture/pkg.deb" "${!#}";;
    *) exit 1;;
esac
MOCK
chmod +x "$fixture/curl"
export PATH="$fixture:$PATH"
bash approved-release.sh 123 "$fixture/site"
cmp "$fixture/pkg.deb" "$fixture/site/pool/main/jaer_1.0.0_amd64.deb"
test -s "$fixture/site/dists/stable/Release"
echo changed >> "$fixture/pkg.deb"
if bash approved-release.sh 123 "$fixture/bad"; then exit 1; fi
test ! -e "$fixture/bad"
echo 'Handoff passed and modified asset rejected'
