#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
DEST="${1:-$PWD/dist}"
CACHE="${TARAE_CACHE:-$PWD/.build}"
APP="$DEST/CoolTarae.app"
mkdir -p "$APP/Contents/"{Resources,MacOS} "$CACHE"
cp Info.plist "$APP/Contents/"
clang -O3 -target arm64-apple-macosx26.0 -c Sources/Optics.c -o "$CACHE/Optics.o"
swiftc -O -import-objc-header Sources/Optics.h "$CACHE/Optics.o" ${EXTRA:-} -swift-version 5 -target arm64-apple-macosx26.0 -module-cache-path "$CACHE" -parse-as-library -j 6 Sources/*.swift -lsqlite3 -o "$APP/Contents/MacOS/CoolTarae"
cp Resources/{CoolTarae.icns,MenuMark.png} "$APP/Contents/Resources/"
HELPER="$APP/Contents/Helpers/CoolTaraeMenu.app"
mkdir -p "$HELPER/Contents/"{Resources,MacOS}
cp Menu/Info.plist "$HELPER/Contents/"
cp Resources/MenuMark.png "$HELPER/Contents/Resources/"
swiftc -Osize -whole-module-optimization -swift-version 5 -target arm64-apple-macosx26.0 -module-cache-path "$CACHE" -parse-as-library Sources/{Activity,Library,MenuBar}.swift Menu/Agent.swift -lsqlite3 -o "$HELPER/Contents/MacOS/CoolTaraeMenu"
codesign --force -s - --identifier io.github.hun8902.CoolTarae.Menu "$HELPER"
codesign --force -s - --identifier dev.younghun.Tarae "$APP"
codesign --verify --deep --strict "$APP"
