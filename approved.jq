# The server-side publish-release job is the receipt. Neither the caller nor
# Latest can supply the authorized digest by itself.
($candidate | first) as $asset
| select(any($reviews[0][]; .state == "approved" and any(.environments[]; .name == "publish-release")))
| . as $run
| select((.id|tostring) == $run_id and .event == "push"
    and .head_repository.full_name == "SensorsINI/jaer"
    and .path == ".github/workflows/release.yml"
    and .head_branch == $asset.version)
| [$jobs[0].jobs[] | select(.name == "publish-release"
    and .run_id == $run.id and .head_sha == $run.head_sha)] as $publish
| select(($publish|length) == 1)
| $publish[0]
| if .status != "completed" then "waiting"
  else select(.conclusion == "success")
    | select(any(.steps[]; .name == ("APT amd64 SHA256 " + $asset.sha256)
        and .conclusion == "success"))
    | $asset.sha256
  end
