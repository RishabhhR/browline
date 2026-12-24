#!/bin/bash
# Makes dist/NotchDeck-<version>.dmg for other people to download.
# Unlike build.sh it never signs with a personal certificate: those carry the owner's name, email or phone number.
set -euo pipefail
cd "$(dirname "$0")/.."

SIGN_IDENTITY=- STRIP=1 ./scripts/build.sh
app=dist/NotchDeck.app
version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$app/Contents/Info.plist")

if codesign -dvv "$app" 2>&1 | grep -q '^Authority='; then echo "Refusing to package: signed with a certificate" >&2; exit 1; fi
if grep -rqaF "$HOME" "$app"; then echo "Refusing to package: contains paths from this Mac" >&2; exit 1; fi

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mv "$app" "$stage/"
ln -s /Applications "$stage/Applications"
dmg="dist/NotchDeck-$version.dmg"
rm -f "$dmg"
hdiutil create -quiet -volname NotchDeck -srcfolder "$stage" -format UDZO "$dmg"
shasum -a 256 "$dmg"
