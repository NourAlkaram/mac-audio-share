#!/bin/bash
# Builds "build/Mac Audio Share.app". Pass --universal for Apple silicon + Intel.
# Optional environment: VERSION (such as 1.2.0), SIGN_IDENTITY (a signing certificate).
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
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/MacAudioShare"
cp Support/Info.plist "$app/Contents/"
if [[ -n "${VERSION:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $VERSION" "$app/Contents/Info.plist"
fi

iconset="$(mktemp -d)/AppIcon.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
  sips -z $size $size Support/icon.png --out "$iconset/icon_${size}x$size.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) Support/icon.png --out "$iconset/icon_${size}x$size@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/AppIcon.icns"

codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app ($(lipo -archs "$app/Contents/MacOS/MacAudioShare"))"
