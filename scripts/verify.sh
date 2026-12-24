#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -O -module-cache-path build/module-cache Sources/PetArt.swift Tools/Verify.swift -o build/Verify
build/Verify desktop-pet-original.png build/contact.png
