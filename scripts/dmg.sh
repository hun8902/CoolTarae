#!/bin/bash
# Run ./build.sh first. Only the signed bundle and Applications link enter the image.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/CoolTarae.app"
version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
image="CoolTarae-$version-arm64.dmg"
codesign --verify --strict --deep "$app"
stage="$(mktemp -d "$PWD/dist/.stage.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
ditto --norsrc --noextattr --noacl "$app" "$stage/CoolTarae.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "CoolTarae" -fs HFS+ -format UDZO -imagekey zlib-level=9 \
  -srcfolder "$stage" "$PWD/dist/$image"
cd dist
hdiutil verify "$image"
shasum -a 256 "$image" > "$image.sha256"
