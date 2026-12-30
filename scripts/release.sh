#!/bin/bash
# Makes a release that `brew upgrade` picks up on every Mac with the tap.
#
#   GITHUB_REPO=<user>/stagehand scripts/release.sh 0.2.0
#
# Builds the app with that version, zips it, writes the cask into the tap folder,
# then asks before uploading the release (needs the GitHub CLI: brew install gh)
# and pushing the tap.
#
# Environment:
#   GITHUB_REPO   <user>/stagehand, the app's repository (required)
#   TAP_DIR       local clone of <user>/homebrew-tap (default: ../homebrew-tap)
set -euo pipefail

cd "$(dirname "$0")/.."
VERSION="${1:?Usage: GITHUB_REPO=<user>/stagehand scripts/release.sh <version>, e.g. 0.2.0}"
GITHUB_REPO="${GITHUB_REPO:?Set GITHUB_REPO=<user>/stagehand}"
TAP_DIR="${TAP_DIR:-../homebrew-tap}"
TAG="v$VERSION"
ZIP="build/Stagehand-$VERSION.zip"

if [ -n "$(git status --porcelain)" ]; then
  echo "Commit your changes first: a release is built from what's committed." >&2
  exit 1
fi

VERSION="$VERSION" scripts/make-app.sh
rm -f "$ZIP"
ditto -c -k --keepParent build/Stagehand.app "$ZIP"
SHA256="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"

mkdir -p "$TAP_DIR/Casks"
sed -e "s|@VERSION@|$VERSION|g" -e "s|@SHA256@|$SHA256|g" -e "s|@REPO@|$GITHUB_REPO|g" \
  packaging/stagehand.rb > "$TAP_DIR/Casks/stagehand.rb"

echo
echo "Built $ZIP"
echo "Cask:  $TAP_DIR/Casks/stagehand.rb"
read -r -p "Publish $TAG to github.com/$GITHUB_REPO and push the tap? [y/N] " answer
[ "$answer" = "y" ] || [ "$answer" = "Y" ] || { echo "Not published. Nothing was uploaded."; exit 0; }

git push origin HEAD
gh release create "$TAG" "$ZIP" --repo "$GITHUB_REPO" --target "$(git rev-parse HEAD)" \
  --title "Stagehand $VERSION" --generate-notes
git -C "$TAP_DIR" add Casks/stagehand.rb
git -C "$TAP_DIR" commit -m "stagehand $VERSION"
git -C "$TAP_DIR" push

echo "Released $TAG. Other Macs get it with: brew upgrade"
