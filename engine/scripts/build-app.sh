#!/bin/bash
# Builds dist/Hitbox.app (universal) with its models, signs it, and zips it.
set -euo pipefail
cd "$(dirname "$0")/.."
for f in words.bin chars.bin presets.json config.json; do
  [ -f "Models/$f" ] || { echo "Missing Models/$f. Run scripts/models.sh first."; exit 1; }
done
swift build -c release --arch arm64 --arch x86_64 --product Hitbox
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
rm -rf dist/Hitbox.app
mkdir -p dist/Hitbox.app/Contents/MacOS dist/Hitbox.app/Contents/Resources
install -m 755 "$BIN_DIR/Hitbox" dist/Hitbox.app/Contents/MacOS/Hitbox
cp Info.plist dist/Hitbox.app/Contents/Info.plist
plutil -lint dist/Hitbox.app/Contents/Info.plist
cp Models/words.bin Models/chars.bin Models/presets.json Models/config.json dist/Hitbox.app/Contents/Resources/
cp ../NOTICE dist/Hitbox.app/Contents/Resources/NOTICE
ICONSET="$(mktemp -d)/AppIcon.iconset"
swift scripts/icon.swift "$ICONSET"
iconutil -c icns "$ICONSET" -o dist/Hitbox.app/Contents/Resources/AppIcon.icns
# A stable identity (an Apple Development or Developer ID certificate) keeps macOS's Accessibility
# grant across rebuilds. Without one the build is ad-hoc signed and must be re-allowed each time.
IDENTITY="${HITBOX_SIGN_IDENTITY:--}"
codesign --force --options runtime --sign "$IDENTITY" dist/Hitbox.app
codesign --verify --deep --strict dist/Hitbox.app
lipo -info dist/Hitbox.app/Contents/MacOS/Hitbox
VERSION="$(plutil -extract CFBundleShortVersionString raw dist/Hitbox.app/Contents/Info.plist)"
ZIP="Hitbox-$VERSION-universal.zip"
rm -f "dist/$ZIP"
ditto -c -k --sequesterRsrc --keepParent dist/Hitbox.app "dist/$ZIP"
(cd dist && shasum -a 256 "$ZIP" > "$ZIP.sha256")
printf 'Built dist/%s (%s)\n' "$ZIP" "$([ "$IDENTITY" = - ] && echo ad-hoc signed || echo "signed: $IDENTITY")"
