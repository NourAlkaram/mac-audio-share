#!/bin/bash
# Builds "build/Mac Audio Share.app". Pass --universal for Apple silicon + Intel (needs Xcode).
set -euo pipefail
cd "$(dirname "$0")/.."
flags=(-c release --product MacAudioShare)
[[ "${1:-}" == "--universal" ]] && flags+=(--arch arm64 --arch x86_64)
swift build "${flags[@]}"
bin="$(swift build "${flags[@]}" --show-bin-path)"
app="build/Mac Audio Share.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin/MacAudioShare" "$app/Contents/MacOS/"
cp Support/Info.plist "$app/Contents/"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app"
