#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
digest=$(printf 'a%.0s' {1..64})
jq -n --arg sha "$digest" '{version:"3.10.1",sha256:$sha,asset_id:42}' > "$tmp/asset"
echo '{"id":123,"event":"push","path":".github/workflows/release.yml","head_repository":{"full_name":"SensorsINI/jaer"},"head_branch":"3.10.1","head_sha":"abc"}' > "$tmp/run"
jq -n --arg sha "$digest" '{jobs:[{name:"publish-release",status:"completed",conclusion:"success",run_id:123,head_sha:"abc",steps:[{name:("APT amd64 SHA256 "+$sha),conclusion:"success"}]}]}' > "$tmp/jobs"
echo '[{"state":"approved","environments":[{"name":"publish-release"}]}]' > "$tmp/reviews"
check() {
    jq -er --slurpfile reviews "$tmp/reviews" --arg run_id 123 --slurpfile candidate "$tmp/asset" --slurpfile jobs "$2" -f approved.jq "$1"
}
[[ $(check "$tmp/run" "$tmp/jobs") == "$digest" ]]
jq '.jobs[0].status="in_progress"' "$tmp/jobs" > "$tmp/wait"
[[ $(check "$tmp/run" "$tmp/wait") == waiting ]]
for change in '.id=1' '.event="pull_request"' '.head_branch="3.10.1-rc.1"' '.head_branch="3.10.0"' '.path="other.yml"' '.head_repository.full_name="fork/jaer"'; do
    jq "$change" "$tmp/run" > "$tmp/bad"
    if check "$tmp/bad" "$tmp/jobs"; then exit 1; fi
done
for change in '.jobs=[]' '.jobs+=.jobs' '.jobs[0].conclusion="failure"' '.jobs[0].steps[0].conclusion="skipped"' '.jobs[0].steps[0].name="APT amd64 SHA256 wrong"' '.jobs[0].head_sha="different"'; do
    jq "$change" "$tmp/jobs" > "$tmp/bad"
    if check "$tmp/run" "$tmp/bad"; then exit 1; fi
done
for review in '[]' '[{"state":"rejected","environments":[{"name":"publish-release"}]}]' '[{"state":"approved","environments":[{"name":"other"}]}]'; do
    echo "$review" > "$tmp/reviews"
    if check "$tmp/run" "$tmp/jobs"; then exit 1; fi
done
echo 'Release approval tests passed'
