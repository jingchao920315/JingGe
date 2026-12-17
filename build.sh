#!/bin/bash
set -eu
cd "$(dirname "$0")"
bundle="dist/净格.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" .build/AppIcon.iconset
swiftc Sources/JingGe/{Design,Raster}.swift Resources/Icon.swift -o .build/make-icon
.build/make-icon
iconutil -c icns .build/AppIcon.iconset -o "$bundle/Contents/Resources/AppIcon.icns"
./mp3-tools.sh
ditto .build/MP3 "$bundle/Contents/Resources/MP3"
cp Sources/JingGe/Assets/Croc.png "$bundle/Contents/Resources/Croc.png"
cp Resources/Info.plist "$bundle/Contents/Info.plist"
swiftc -O -target "$(uname -m)-apple-macos14.0" Sources/JingGe/*.swift -o "$bundle/Contents/MacOS/JingGe"
./sign.sh "$bundle"
echo "已构建 $bundle"
