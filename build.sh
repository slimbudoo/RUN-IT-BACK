#!/bin/bash
# Makes "Run It Back.app" for both kinds of Mac and zips it.
set -e; cd "$(dirname "$0")"; rm -rf out; A="out/Run It Back.app/Contents"; mkdir -p "$A/MacOS" "$A/Resources/Art"
for t in arm64 x86_64; do swiftc -O -swift-version 5 -target $t-apple-macos11 -o out/rib-$t Core.swift Deck.swift main.swift; done
lipo -create -output "$A/MacOS/Run It Back" out/rib-arm64 out/rib-x86_64; cp Info.plist "$A/"; cp Art/* "$A/Resources/Art/"
mkdir -p out/icon.iconset; for s in 16 32 128 256 512; do sips -z $s $s icon.png --out out/icon.iconset/icon_${s}x$s.png >/dev/null; sips -z $((s*2)) $((s*2)) icon.png --out out/icon.iconset/icon_${s}x$s@2x.png >/dev/null; done; iconutil -c icns -o "$A/Resources/icon.icns" out/icon.iconset
codesign --force -s - "out/Run It Back.app"; codesign --verify --strict -v "out/Run It Back.app"; cd out; ditto -c -k --keepParent "Run It Back.app" Run.It.Back.Mac.zip; ls -la Run.It.Back.Mac.zip; shasum -a 256 Run.It.Back.Mac.zip
