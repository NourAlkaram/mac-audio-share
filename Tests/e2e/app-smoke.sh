#!/bin/bash
# Launches the built app and checks the audio it streams. For throwaway CI machines only:
# it edits the macOS privacy database to allow audio capture, because nobody is there to click.
set -uo pipefail
[[ "${CI:-}" == true ]] || { echo "Only run this in CI."; exit 1; }
cd "$(dirname "$0")/../.."
app="$PWD/build/Mac Audio Share.app"
id=io.github.saharshv.mac-audio-share

for db in "$HOME/Library/Application Support/com.apple.TCC/TCC.db" "/Library/Application Support/com.apple.TCC/TCC.db"; do
  sudo sqlite3 "$db" "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier, flags) VALUES ('kTCCServiceAudioCapture', '$id', 0, 2, 3, 1, 'UNUSED', 0);"
done
killall tccd; sudo killall tccd; sleep 1

open -n "$app" --stdout app.log --stderr app.log --args -code TEST22 -startSharing YES -testClicks YES
sleep 6
if ! grep -q Capturing app.log; then
  echo "Still waiting for permission; clicking Allow"
  osascript -e 'tell application "System Events" to tell (first process whose name is "UserNotificationCenter") to click button "Allow" of window 1' &
  clicker=$!
  sleep 8
  kill $clicker 2>/dev/null
fi

node Tests/e2e/app-smoke.js TEST22 clicks; result=$?
# Then real system audio, played by another process.
killall MacAudioShare; sleep 1
open -n "$app" --stdout app2.log --stderr app2.log --args -code TEST22 -startSharing YES
sleep 5
node Tests/e2e/app-smoke.js TEST22 tone || result=1
cat app2.log >> app.log
echo "--- app log"; cat app.log
if [[ $result != 0 ]]; then
  sample MacAudioShare 1 -file sample.txt >/dev/null 2>&1; grep -A25 'audioshare.capture' sample.txt | head -40
fi
screencapture -x screen.png && sips -s format jpeg -s formatOptions 40 -Z 1000 screen.png --out screen.jpg >/dev/null
echo "--- screenshot, base64 JPEG"; base64 -i screen.jpg; echo "--- end"
killall MacAudioShare
exit $result
