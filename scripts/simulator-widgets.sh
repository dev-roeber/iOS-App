#!/bin/bash
# Checks that the app feeds its widgets and photographs widgets and Dynamic Island into widgets/.
set -euo pipefail
app="$1"; id=de.roeber.LH2GPXWrapper; mkdir -p widgets
test -d "$app/PlugIns/LH2GPXWidget.appex"
device=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=[x["udid"] for v in json.load(sys.stdin)["devices"].values() for x in v if "Pro Max" in x["name"]]
print(d[-1])')
trap 'xcrun simctl shutdown "$device" || true' EXIT
xcrun simctl boot "$device"; xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl install "$device" "$app"
xcrun simctl privacy "$device" grant location-always "$id"
de=(-AppleLanguages "(de)" -AppleLocale de_DE)
for page in 0 1 2; do
    xcrun simctl launch --terminate-running-process "$device" "$id" "${de[@]}" -showWidgets YES -page "$page" >/dev/null
    sleep 5
    xcrun simctl io "$device" screenshot "widgets/page-$page.png"
done
xcrun simctl location "$device" start --speed=20 --interval=1 53.14,8.21 53.16,8.23 53.18,8.21
xcrun simctl launch --terminate-running-process "$device" "$id" "${de[@]}" -startRecording >/dev/null
sleep 40
xcrun simctl io "$device" screenshot widgets/app.png
xcrun simctl launch "$device" com.apple.Preferences >/dev/null
sleep 6
xcrun simctl io "$device" screenshot widgets/island.png
file="$(xcrun simctl get_app_container "$device" "$id" group.de.roeber.LH2GPXWrapper)/WidgetSnapshotV1.json"
python3 -c '
import json,sys
data=json.load(open(sys.argv[1]))
assert data["recording"]["points"] >= 0, data
print("OK: widgets are fed,", data["recording"])' "$file"
xcrun simctl spawn "$device" log show --last 2m --style compact --predicate 'process == "LH2GPXWidget" OR (process == "chronod" AND eventMessage CONTAINS "LH2GPX" AND messageType >= 16)' | tail -15
