#!/bin/bash
# Builds "build/Mac Audio Share.app". Pass --universal for Apple silicon + Intel.
set -euo pipefail
cd "$(dirname "$0")/.."
archs=("$(uname -m)")
[[ "${1:-}" == "--universal" ]] && archs=(arm64 x86_64)
# One build per architecture: SwiftPM's own multi-architecture mode can't embed resources in code.
binaries=()
for arch in "${archs[@]}"; do
  flags=(-c release --product MacAudioShare --triple "$arch-apple-macosx")
  swift build "${flags[@]}"
  binaries+=("$(swift build "${flags[@]}" --show-bin-path)/MacAudioShare")
done
app="build/Mac Audio Share.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/MacAudioShare"
cp Support/Info.plist "$app/Contents/"
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app ($(lipo -archs "$app/Contents/MacOS/MacAudioShare"))"
