#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="build/피카츄 데스크톱 펫.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -O -module-cache-path build/module-cache Sources/DesktopPet.swift Sources/PetArt.swift -o "$app/Contents/MacOS/DesktopPet"
cp Sources/Info.plist "$app/Contents/Info.plist"
cp desktop-pet-original.png "$app/Contents/Resources/character.png"
codesign --force --sign - "$app"
printf 'Built: %s\n' "$app"
