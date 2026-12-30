# Emit a bounded, canonical summary, never raw release text in the job summary.
select(.draft == false and .prerelease == false)
| .tag_name as $tag
| select($tag | test("^(0|[1-9][0-9]*)([.](0|[1-9][0-9]*)){2}\\z"))
| ("jAER_linux-amd64_" + ($tag | gsub("[.]"; "_")) + ".deb") as $name
| [.assets[] | select(.name == $name)]
| select(length == 1) | .[0]
| select(.id | type == "number" and . > 0 and . == floor)
| select(.digest | test("^sha256:[a-f0-9]{64}\\z"))
| {version:$tag, sha256:(.digest | ltrimstr("sha256:")), asset_id:.id}
