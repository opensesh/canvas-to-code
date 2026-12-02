#!/usr/bin/env bash
# Tag and publish a GitHub Release for each plugin version on main.
#
# Default: release the current version in .claude-plugin/plugin.json, tagged at
# the commit that last changed it, if tag v<version> does not exist yet.
# BACKFILL=true: walk every commit on main that changed the version field and
# release each version that has no tag yet, at the commit that introduced it.
# DRY_RUN=true: print what would happen; create nothing.
#
# Release notes come from the matching "## [<version>]" section of CHANGELOG.md
# at HEAD. Needs GH_TOKEN with contents: write.
set -euo pipefail

BACKFILL="${BACKFILL:-false}"
DRY_RUN="${DRY_RUN:-false}"
MANIFEST=.claude-plugin/plugin.json

version_at() { git show "$1:$MANIFEST" | jq -r '.version'; }

notes_for() {
  awk -v v="$1" '
    $0 ~ "^## \\[" v "\\]" { on = 1; next }
    on && /^## \[/ { exit }
    on { print }
  ' CHANGELOG.md
}

git fetch --tags --quiet origin

if [ "$BACKFILL" = "true" ]; then
  commits=$(git log --reverse --format=%H -G'"version"' HEAD -- "$MANIFEST")
else
  commits=$(git log -1 --format=%H -G'"version"' HEAD -- "$MANIFEST")
fi

latest=$(version_at HEAD)
seen=" "
for sha in $commits; do
  version=$(version_at "$sha")
  tag="v$version"
  case "$seen" in *" $tag "*) continue ;; esac
  seen="$seen$tag "
  if git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
    echo "skip $tag: tag exists"
    continue
  fi
  # In backfill mode a version can be bumped again later; tag the first commit
  # that carries it.
  notes=$(notes_for "$version")
  [ -n "$notes" ] || notes="See CHANGELOG.md."
  is_latest=false
  [ "$version" = "$latest" ] && is_latest=true
  echo "release $tag at ${sha:0:7} (latest=$is_latest)"
  if [ "$DRY_RUN" != "true" ]; then
    printf '%s\n' "$notes" > /tmp/notes.md
    gh release create "$tag" --target "$sha" --title "$tag" \
      --notes-file /tmp/notes.md --latest="$is_latest"
  fi
done
