#!/bin/zsh
# Puts Website/ on GitHub Pages, as the only commit of the gh-pages branch. The 3D models go there encrypted;
# the bought one is in no other branch. With a folder, only puts the finished site there:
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
FIRST=$(print -l watch.bin(N) sample.bin(N) | head -1)
FILES=(index.html download.html style.css manifest.webmanifest $FIRST watch-key.js js/*.js fonts/* sounds/click-*.wav images/icon*.png images/download-*.jpg)
sed -i '' "s|href=\"watch.bin\"|href=\"$FIRST\"|" index.html
# It keeps the other models and the sounds of the movement only for those who choose them.
VERSION=$(cat $FILES *.bin(N) sounds/* service-worker.js | shasum -a 256 | cut -c1-12)
sed -i '' -e "s/VERSION/$VERSION/" -e "s|FILES|\"${(j:", ":)FILES}\"|" service-worker.js
[[ $# -gt 0 ]] && exit

git init -q -b gh-pages
git config user.name "$(git -C "$ROOT" config user.name)"
git config user.email "$(git -C "$ROOT" config user.email)"
git add -A
git -c commit.gpgsign=false commit -q -m "Website"
git push -q --force "$(git -C "$ROOT" remote get-url origin)" gh-pages
echo "Published. It takes GitHub a minute or two to show it."
