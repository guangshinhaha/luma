#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist .local
if [[ ! -x .local/pack/bin/dmgbuild ]]; then
    python3 -m venv .local/pack
    .local/pack/bin/python -m pip install 'dmgbuild==1.6.7'
fi
LUMA_OUTPUT=dist/Luma.app Scripts/build.sh
swift Scripts/Installer.swift
.local/pack/bin/dmgbuild -s Scripts/dmg_settings.py "Luma" dist/Luma.dmg
hdiutil verify dist/Luma.dmg
(cd dist && shasum -a 256 Luma.dmg > Luma.dmg.sha256)
