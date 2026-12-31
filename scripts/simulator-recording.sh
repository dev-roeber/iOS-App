#!/bin/bash
# Records a simulated drive, ends the app, opens it again and checks that the same recording continues.
set -euo pipefail
app="$1"; id=de.roeber.LH2GPXWrapper
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=[x["udid"] for v in json.load(sys.stdin)["devices"].values() for x in v if x["name"].startswith("iPhone")]
print(d[-1])')
trap 'xcrun simctl shutdown "$device" || true' EXIT
xcrun simctl boot "$device"; xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl install "$device" "$app"
xcrun simctl privacy "$device" grant location-always "$id"
xcrun simctl location "$device" start --speed=20 --interval=1 53.14,8.21 53.24,8.21 53.34,8.21
data="$(xcrun simctl get_app_container "$device" "$id" data)/Library/Application Support"
points() { grep -c recordedAt "$data/RecordingV1.ndjson" 2>/dev/null || true; }
session() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["id"])' "$data/RecordingSession.json"; }
grows() { # waits until more than $1 points are stored
    for _ in $(seq 25); do n=$(points); if [ "${n:-0}" -gt "$1" ]; then return 0; fi; sleep 3; done
    echo "Only $(points) points, expected more than $1"; ls -la "$data"
    xcrun simctl spawn "$device" log show --last 5m --style compact --predicate 'eventMessage BEGINSWITH "LH2GPX "' | tail -30
    xcrun simctl io "$device" screenshot simulator.png; return 1
}
xcrun simctl launch "$device" "$id" -startRecording -noQuestions
grows 2
first=$(session); before=$(points)
# Another app in front: recording has to go on in the background.
xcrun simctl launch "$device" com.apple.Preferences
grows $((before + 3))
before=$(points)
xcrun simctl terminate "$device" "$id"
sleep 5
[ "$(points)" -ge "$before" ]
before=$(points)
xcrun simctl launch "$device" "$id"
grows $((before + 2))
[ "$(session)" = "$first" ]
# The log has to name the end of the app.
log="$data/RecordingLogs/$(echo "$first" | tr A-Z a-z).json"
grep -q '"resumed"' "$log"; grep -q '"started"' "$log"
echo "OK: recording $first continued, $(points) points"
