#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode=${1:-release}
[[ "$mode" = debug || "$mode" = release ]] || exit 1
if [[ ! -x .local/infer || ! -f .local/Luma.gguf || Scripts/infer.cpp -nt .local/infer || Scripts/model.sh -nt .local/infer ]]; then
    Scripts/model.sh
fi
scratch=.build
app="${LUMA_OUTPUT:-Luma.app}/Contents"
if [[ "$mode" = debug ]]; then
    scratch=.build/dev
    app=.local/Luma.app/Contents
fi
swift build --scratch-path "$scratch" -c "$mode"
bin="$scratch/$mode/Luma"
mkdir -p "$app"/{MacOS,Resources,Helpers} .local/Luma.iconset
cp Assets/Info.plist "$app/"
if [[ "$mode" = debug ]]; then
    plutil -replace CFBundleIdentifier -string studio.luma.personal-assistant.debug "$app/Info.plist"
fi
cp "$bin" "$app/MacOS/"
if [[ "$mode" = release ]]; then strip -S -x "$app/MacOS/Luma"; fi
cp Assets/{Lake.png,Apache-2.0.txt,ThirdParty.txt} .local/llama-license.txt "$app/Resources/"
cp .local/infer "$app/Helpers/"
cp -c .local/Luma.gguf "$app/Resources/Luma.gguf" || cp .local/Luma.gguf "$app/Resources/Luma.gguf"
"$bin" --icon
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" .local/icon.png --out ".local/Luma.iconset/icon_${size}x${size}.png" >/dev/null
    sips -z "$((size*2))" "$((size*2))" .local/icon.png --out ".local/Luma.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns .local/Luma.iconset -o "$app/Resources/Luma.icns"
codesign --force --sign - "$app/Helpers/infer"
codesign --force --sign - "${app%/Contents}"
codesign --verify --deep --strict "${app%/Contents}"
