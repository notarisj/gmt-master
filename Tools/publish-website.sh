#!/bin/zsh
# Puts Website/ on GitHub Pages, as the only commit of the gh-pages branch. Needs the 3D model, which goes there encrypted
# and is in no other branch. With a folder, only puts the finished site there:
#   Tools/publish-website.sh [folder]
set -euo pipefail
ROOT="${0:A:h:h}"
if [[ $# -gt 0 ]]; then
  WORK="${1:A}"
  mkdir -p "$WORK"
else
  WORK=$(mktemp -d)
  trap 'rm -rf "$WORK"' EXIT
fi

swift "$ROOT/Tools/pack-web-model.swift"
cp -R "$ROOT/Website/." "$WORK"
cp "$ROOT/LICENSE" "$WORK"
find "$WORK" -name .DS_Store -delete
# Served as it is, without GitHub's site generator.
touch "$WORK/.nojekyll"

cd "$WORK"
# The service worker keeps these, under a name that changes whenever one of them does.
FILES=(index.html download.html style.css manifest.webmanifest watch.bin watch-key.js js/*.js fonts/* sounds/* images/icon*.png images/download-*.jpg)
# It keeps the finer model only for those who choose it.
VERSION=$(cat $FILES watch-detail.bin service-worker.js | shasum -a 256 | cut -c1-12)
sed -i '' -e "s/VERSION/$VERSION/" -e "s|FILES|\"${(j:", ":)FILES}\"|" service-worker.js
[[ $# -gt 0 ]] && exit

git init -q -b gh-pages
git config user.name "$(git -C "$ROOT" config user.name)"
git config user.email "$(git -C "$ROOT" config user.email)"
git add -A
git -c commit.gpgsign=false commit -q -m "Website"
git push -q --force "$(git -C "$ROOT" remote get-url origin)" gh-pages
echo "Published. It takes GitHub a minute or two to show it."
