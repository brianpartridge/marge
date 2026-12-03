#!/bin/sh
# Downloads the Octicons that Marge uses from primer/octicons at a pinned release.
# Octicons are MIT licensed; the license is saved next to the icons.
set -eu
cd "$(dirname "$0")/.."
tag="jekyll-octicons@19.38.0"
base="https://raw.githubusercontent.com/primer/octicons/$tag"
dest="Sources/Marge/Octicons"
icons="git-merge-queue-16 git-merge-16 git-pull-request-draft-16 git-pull-request-16
copilot-16 copilot-warning-16 copilot-error-16
check-circle-fill-16 x-circle-fill-16 dot-fill-16 clock-16 circle-16 check-circle-24
git-branch-16 comment-16 eye-16 alert-fill-16 people-16 tools-16 arrow-up-right-16 sync-16 server-16
copy-16 check-16 issue-opened-16 sparkle-fill-16"
rm -rf "$dest"
mkdir -p "$dest"
for name in $icons; do
  curl -fsSL "$base/icons/$name.svg" -o "$dest/$name.svg"
done
curl -fsSL "$base/LICENSE" -o "$dest/LICENSE"
echo "Fetched $(ls "$dest"/*.svg | wc -l | tr -d ' ') icons from primer/octicons $tag"
