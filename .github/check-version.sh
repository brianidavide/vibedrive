#!/usr/bin/env bash
# check-version.sh [BASE]
#   no argument: checks the staged changes (used by .githooks/pre-commit)
#   BASE:        checks BASE..HEAD (used by the release workflow)
# The launcher only updates the disk when VERSION goes up, so every change to the files it copies must bump it,
# and every version needs its own CHANGELOG.md section.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" || exit 1
LAUNCHER_FILES=("▶ vibedrive" setup-host.sh prepare-disk.sh vibedrive/lib vibedrive/host vibedrive/container)

if [[ $# -eq 0 ]]; then
  launcher_changed() { ! git diff --cached --quiet -- "${LAUNCHER_FILES[@]}"; }
  old_v=$(git show HEAD:VERSION 2>/dev/null | tr -d '[:space:]')
  new_v=$(git show :VERSION 2>/dev/null | tr -d '[:space:]')
  changelog=$(git show :CHANGELOG.md 2>/dev/null)
else
  base=$1
  launcher_changed() { ! git diff --quiet "$base" HEAD -- "${LAUNCHER_FILES[@]}"; }
  old_v=$(git show "$base:VERSION" 2>/dev/null | tr -d '[:space:]')
  new_v=$(git show HEAD:VERSION 2>/dev/null | tr -d '[:space:]')
  changelog=$(git show HEAD:CHANGELOG.md 2>/dev/null)
fi

err=0
if launcher_changed && [[ $new_v == "$old_v" ]]; then
  echo "✖ Launcher/scripts changed but VERSION is still $old_v: bump it (YYYY.MM.DD.N) and add a '## <version>' section to CHANGELOG.md." >&2
  err=1
fi
if [[ $new_v != "$old_v" ]]; then
  [[ $new_v =~ ^[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[0-9]+$ ]] || { echo "✖ VERSION '$new_v' is not YYYY.MM.DD.N" >&2; err=1; }
  if [[ -n $old_v && $(printf '%s\n%s\n' "$old_v" "$new_v" | sort -V | tail -1) != "$new_v" ]]; then
    echo "✖ VERSION $new_v is lower than $old_v" >&2; err=1
  fi
  grep -qxF "## $new_v" <<<"$changelog" || { echo "✖ CHANGELOG.md has no '## $new_v' section" >&2; err=1; }
fi
exit $err
