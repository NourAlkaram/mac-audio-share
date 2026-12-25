#!/bin/bash
# Launches the built app and checks the audio it streams. For throwaway CI machines only:
# it edits the macOS privacy database to allow audio capture, because nobody is there to click.
set -uo pipefail
[[ "${CI:-}" == true ]] || { echo "Only run this in CI."; exit 1; }
cd "$(dirname "$0")/../.."
app="$PWD/build/Mac Audio Share.app"
id=io.github.saharshv.mac-audio-share

launch() {
  open -n "$app" --stdout "$1.log" --stderr "$1.log" --args -code TEST22 -startSharing YES -testClicks YES
  sleep 5
}
report() {
  echo "--- app log ($1)"; cat "$1.log"
  sample MacAudioShare 1 -file sample.txt >/dev/null 2>&1; grep -A25 -E 'main-thread|audioshare.capture' sample.txt | head -70
  screencapture -x "$1.png" && sips -s format jpeg -s formatOptions 40 -Z 1000 "$1.png" --out "$1.jpg" >/dev/null
  echo "--- screenshot ($1), base64 JPEG"; base64 -i "$1.jpg"; echo "--- end"
}

echo "=== permission not granted"
launch prompt
report prompt
killall MacAudioShare; sleep 1

echo "=== permission granted"
for db in "$HOME/Library/Application Support/com.apple.TCC/TCC.db" "/Library/Application Support/com.apple.TCC/TCC.db"; do
  sudo sqlite3 "$db" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier, flags) VALUES ('kTCCServiceAudioCapture', '$id', 0, 2, 3, 1, 'UNUSED', 0);"
done
killall tccd; sudo killall tccd; sleep 1
launch granted
node Tests/e2e/app-smoke.js TEST22; result=$?
report granted
killall MacAudioShare
exit $result
