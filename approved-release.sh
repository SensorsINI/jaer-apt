#!/usr/bin/env bash
# Resolve approval from the public application repository, never from dispatch inputs alone.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
run=$1
[[ $run =~ ^[1-9][0-9]{0,18}$ ]]
api=https://api.github.com/repos/SensorsINI/jaer
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
get() {
    curl --proto '=https' -fsS --retry 3 --max-time 30 "$api/$1"
}
get releases/latest | jq -e -f "$here/candidate.jq" > "$tmp/candidate"
get "actions/runs/$run" > "$tmp/run"
get "actions/runs/$run/approvals" > "$tmp/reviews"
# Dispatch is the last step in the approved job. Wait for GitHub to finish it.
for attempt in {1..12}; do
    get "actions/runs/$run/jobs?per_page=100" > "$tmp/jobs"
    digest=$(jq -er --slurpfile candidate "$tmp/candidate" --slurpfile jobs "$tmp/jobs" \
        --slurpfile reviews "$tmp/reviews" --arg run_id "$run" -f "$here/approved.jq" "$tmp/run")
    if [[ $digest == waiting ]]; then sleep 10; continue; fi
    [[ $digest =~ ^[a-f0-9]{64}$ ]]
    bash "$here/fetch.sh" "$here/public/jaer-archive-keyring.gpg" "$2" "${@:3}"
    # Fail if Latest changed during download, including a replacement asset ID.
    jq -e --slurpfile expected "$tmp/candidate" 'del(.previous) == $expected[0]' "$2/manifest.json" >/dev/null
    exit 0
done
echo 'Timed out waiting for publish-release' >&2
exit 1
