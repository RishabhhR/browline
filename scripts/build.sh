#!/bin/bash
# Builds dist/Browline.app. With --install, also puts it in ~/Applications and opens it.
set -euo pipefail
config=${CONFIG:-release} # CONFIG=debug builds much faster
cd "$(dirname "$0")/.."

swift build -c "$config"
app=dist/Browline.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c "$config" --show-bin-path)/Browline" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/nowplaying.js "$app/Contents/Resources/"
if [ ! -f .build/AppIcon.icns ]; then
  swift scripts/icon.swift .build/AppIcon.iconset
  iconutil -c icns .build/AppIcon.iconset -o .build/AppIcon.icns
fi
cp .build/AppIcon.icns "$app/Contents/Resources/"

# A real certificate keeps macOS permissions from resetting on each build. "-" signs for this Mac only.
identity=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/[0-9]+\)/ {print $2; exit}')}
[ -z "${STRIP:-}" ] || strip -S -x "$app/Contents/MacOS/Browline"
codesign --force --sign "${identity:--}" "$app"
echo "Built $app"

if [ "${1:-}" = "--install" ]; then
  pkill -x Browline || true
  while pgrep -x Browline >/dev/null; do sleep 0.2; done
  mkdir -p ~/Applications
  rm -rf ~/Applications/Browline.app
  mv "$app" ~/Applications/
  open ~/Applications/Browline.app
  echo "Installed in ~/Applications"
fi
