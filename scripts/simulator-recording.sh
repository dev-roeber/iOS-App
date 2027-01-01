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
# A recording that version 1.x left behind.
old=11111111-2222-4333-8444-555555555555
mkdir -p "$data/LocationHistory2GPX/RecordedTracks"
python3 - "$data/LocationHistory2GPX/RecordedTracks/recorded_live_tracks.json" "$old" <<'PY'
import json,sys
points=[{"latitude":53.1+i/1000,"longitude":8.2,"timestamp":f"2026-05-01T10:{i:02d}:00Z","horizontalAccuracyM":8} for i in range(20)]
json.dump({"schemaVersion":1,"tracks":[{"id":sys.argv[2],"startedAt":points[0]["timestamp"],"endedAt":points[-1]["timestamp"],
  "dayKey":"2026-05-01","distanceM":2100,"captureMode":"backgroundAlways","points":points}]},open(sys.argv[1],"w"))
PY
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
python3 - "$data/WebkontoSyncV1/state.json" "$old" <<'PY'
import json,sys
state=json.load(open(sys.argv[1]))
found=[i for i in state["outbox"] if sys.argv[2].lower() in json.dumps(i).lower()]
assert len(found)==1, found  # once, although the app was started twice
print("OK: recording of version 1.x taken over")
PY
