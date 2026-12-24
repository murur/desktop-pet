#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -O -module-cache-path build/module-cache Sources/PetArt.swift Tools/ExportCodex.swift -o build/ExportCodex
build/ExportCodex desktop-pet-original.png build/codex-atlas.png
