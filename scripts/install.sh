#!/bin/bash
# Installs or updates Stagehand without Homebrew:
#
#   curl -fsSL https://raw.githubusercontent.com/SamVitalii/stagehand/main/scripts/install.sh | bash
#
# Downloads the latest release into /Applications (or ~/Applications when /Applications isn't writable).
# Run it again to update. Settings and the song library are not touched.
#
# Environment:
#   STAGEHAND_DIR       install folder (default: /Applications)
#   STAGEHAND_VERSION   a release such as 0.1.0 (default: the latest)
set -euo pipefail

REPO="SamVitalii/stagehand"
APP="Stagehand.app"

if [ -n "${STAGEHAND_VERSION:-}" ]; then
  VERSION="${STAGEHAND_VERSION#v}"
else
  VERSION="$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" \
    | sed -n 's/.*"tag_name": *"v\{0,1\}\([^"]*\)".*/\1/p' | head -n 1)"
  [ -n "$VERSION" ] || { echo "Couldn't find the latest Stagehand release." >&2; exit 1; }
fi

DIR="${STAGEHAND_DIR:-/Applications}"
if [ -z "${STAGEHAND_DIR:-}" ] && [ ! -w "$DIR" ]; then
  DIR="$HOME/Applications"
fi
mkdir -p "$DIR"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading Stagehand $VERSION..."
curl -fL --progress-bar -o "$TMP/Stagehand.zip" \
  "https://github.com/$REPO/releases/download/v$VERSION/Stagehand-$VERSION.zip"
ditto -x -k "$TMP/Stagehand.zip" "$TMP/unpacked"
[ -d "$TMP/unpacked/$APP" ] || { echo "The download doesn't contain $APP." >&2; exit 1; }

if pgrep -xq Stagehand; then
  echo "Quitting Stagehand..."
  osascript -e 'quit app "Stagehand"' >/dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -xq Stagehand || break; sleep 0.5; done
fi

rm -rf "${DIR:?}/$APP"
ditto "$TMP/unpacked/$APP" "$DIR/$APP"
# The app isn't notarized; without this, macOS would refuse to open it.
xattr -dr com.apple.quarantine "$DIR/$APP" 2>/dev/null || true

echo "Installed Stagehand $VERSION in $DIR."
