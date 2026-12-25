#!/bin/bash
# Photographs the running app while emulated devices listen to it. CI only: like
# Tests/e2e/app-smoke.sh, it edits the macOS privacy database to allow audio capture.
set -euo pipefail
[[ "${CI:-}" == true ]] || { echo "Only run this in CI."; exit 1; }
cd "$(dirname "$0")/.."
db="$HOME/Library/Application Support/com.apple.TCC/TCC.db"
sudo sqlite3 "$db" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier, flags) VALUES ('kTCCServiceAudioCapture', 'io.github.saharshv.mac-audio-share', 0, 2, 3, 1, 'UNUSED', 0);"
killall tccd || true
sleep 1
open -n "build/Mac Audio Share.app" --args -code TUNE42 -startSharing YES
sleep 6
# Own output file: Node makes a shared pipe non-blocking, which breaks base64 below.
node scripts/screenshot-listeners.js TUNE42 > listeners.log 2>&1 &
sleep 15
afplay /System/Library/Sounds/Glass.aiff || true
window=$(swift - <<'SWIFT'
import CoreGraphics
let all = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]]
for w in all where w["kCGWindowOwnerName"] as? String == "Mac Audio Share" && w["kCGWindowLayer"] as? Int == 0 {
    print(w["kCGWindowNumber"]!)
    break
}
SWIFT
)
screencapture -x -l "$window" app.png
sips -g pixelWidth -g pixelHeight app.png
echo "--- app.png"; base64 -i app.png | fold -w 120; echo "--- end"
kill %1 || true
killall MacAudioShare
