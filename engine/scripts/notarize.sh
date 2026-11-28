#!/bin/bash
# Signs dist/Hitbox.app with a Developer ID, notarizes it and staples the ticket.
#   DEVELOPER_ID_APPLICATION="Developer ID Application: Name (TEAMID)" NOTARY_PROFILE=hitbox scripts/notarize.sh
# Create the profile once: xcrun notarytool store-credentials hitbox --apple-id … --team-id … --password <app-specific>
set -euo pipefail
cd "$(dirname "$0")/.."
: "${DEVELOPER_ID_APPLICATION:?Set a Developer ID Application identity}"
: "${NOTARY_PROFILE:?Set a notarytool keychain profile}"
case "$DEVELOPER_ID_APPLICATION" in "Developer ID Application:"*) ;; *) echo "Use a Developer ID Application identity."; exit 1 ;; esac
test -d dist/Hitbox.app
codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" dist/Hitbox.app
codesign --verify --deep --strict --verbose=2 dist/Hitbox.app
ditto -c -k --sequesterRsrc --keepParent dist/Hitbox.app dist/Hitbox-notarization.zip
xcrun notarytool submit dist/Hitbox-notarization.zip --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple dist/Hitbox.app
spctl --assess --type execute --verbose=2 dist/Hitbox.app
VERSION="$(plutil -extract CFBundleShortVersionString raw dist/Hitbox.app/Contents/Info.plist)"
ZIP="Hitbox-$VERSION-notarized.zip"
ditto -c -k --sequesterRsrc --keepParent dist/Hitbox.app "dist/$ZIP"
(cd dist && shasum -a 256 "$ZIP" > "$ZIP.sha256")
