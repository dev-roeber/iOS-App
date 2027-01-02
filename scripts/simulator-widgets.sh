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
for page in 0 1 2 3; do
    xcrun simctl launch --terminate-running-process "$device" "$id" "${de[@]}" -showWidgets YES -page "$page" >/dev/null
    sleep 5
    xcrun simctl io "$device" screenshot "widgets/page-$page.png"
done
xcrun simctl location "$device" start --speed=20 --interval=1 53.14,8.21 53.16,8.23 53.18,8.21
xcrun simctl launch --terminate-running-process "$device" "$id" "${de[@]}" -startRecording -noQuestions -pause >/dev/null
sleep 24
xcrun simctl io "$device" screenshot widgets/paused.png
sleep 16
xcrun simctl io "$device" screenshot widgets/app.png
xcrun simctl launch "$device" com.apple.Preferences >/dev/null
sleep 6
xcrun simctl io "$device" screenshot widgets/island.png
# simctl does not know the group container of a build that is only signed locally.
file=$(find ~/Library/Developer/CoreSimulator/Devices/"$device"/data/Containers -name WidgetSnapshotV1.json | head -1)
python3 -c '
import json,sys
data=json.load(open(sys.argv[1]))
assert data["recording"]["points"] >= 0, data
print("OK: widgets are fed,", data["recording"])' "$file"

# A track of today one year ago and one of this month, then statistics, look-back, notices and log.
last=$(date -v-1y +%Y-%m-%d)
python3 - "$last" "$PWD/widgets/year.gpx" <<'PY'
import math,sys
rows=[]
for day,km in ((sys.argv[1],600),):
    for i in range(km):
        rows.append(f'<trkpt lat="{53.14+.02*math.sin(i/95):.6f}" lon="{8.21+.03*math.cos(i/95):.6f}"><ele>{20+5*math.sin(i/40):.1f}</ele><time>{day}T{9+i*10//3600:02d}:{i*10//60%60:02d}:{i*10%60:02d}Z</time></trkpt>')
open(sys.argv[2],"w").write('<?xml version="1.0"?><gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1"><trk><trkseg>'+"".join(rows)+"</trkseg></trk></gpx>")
PY
shot() { # name, arguments
    name=$1; shift
    xcrun simctl launch --terminate-running-process "$device" "$id" "${de[@]}" -noQuestions "$@" >/dev/null
    sleep 8
    xcrun simctl io "$device" screenshot "widgets/$name.png"
}
shot import -tab 1 -importFile "$PWD/widgets/year.gpx"
state="$(xcrun simctl get_app_container "$device" "$id" data)/Library/Application Support/WebkontoSyncV1/state.json"
for _ in $(seq 20); do grep -q '"outbox":\[{' "$state" && break; sleep 3; done
shot stats -tab 2
shot heat -tab 1 -lh2gpx_map_ways heat
shot track -showLocal YES
shot splits -showLocal YES -page splits
shot days -showLocal YES -page days
shot share -showLocal YES -page share
shot day -openLink "day=$last"
shot month -openLink "month=${last%-*}"
shot log -openLink log
shot notices -openLink list
shot account -tab 3
shot web -tab 3 -webDemo done
shot web-running -tab 3 -webDemo running
for stage in failed start confirm waiting done; do shot "pair-$stage" -tab 3 -pairStage "$stage"; done
# The app must still run after the last step.
xcrun simctl spawn "$device" launchctl list | grep -q "$id"
# An import over many years: the calendar has to open in the right month.
python3 - "$PWD/widgets/years.gpx" <<'PY'
import sys
segments=[]
for year in range(2014,2027):
    for month in (1,4,7,10):
        for day,km in ((5,3),(18,22),(19,48)):
            segments.append("<trkseg>"+"".join(f'<trkpt lat="{53.1+i*km/60/111.2:.6f}" lon="8.2"><time>{year}-{month:02d}-{day:02d}T09:{i:02d}:00Z</time></trkpt>' for i in range(60))+"</trkseg>")
open(sys.argv[1],"w").write('<?xml version="1.0"?><gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1"><trk>'+"".join(segments)+"</trk></gpx>")
PY
shot import-years -tab 1 -importFile "$PWD/widgets/years.gpx"
shot period -tab 1 -mapTool period
shot period-day -tab 1 -mapTool day
logs="$(xcrun simctl get_app_container "$device" "$id" data)/Library/Application Support/RecordingLogs"
python3 - "$logs" <<'PY'
import glob,json,sys
found=[json.load(open(f)) for f in glob.glob(sys.argv[1]+"/*.json")]
log=max(found,key=lambda l:l["startedAt"])
kinds=[e["kind"] for e in log["events"]]
assert "paused" in kinds and "continued" in kinds and 10<log["pausedSeconds"]<25, log
print("OK: pause", round(log["pausedSeconds"],1), "s", kinds)
PY
data="$(xcrun simctl get_app_container "$device" "$id" data)/Library/Application Support"
python3 -c '
import json,sys
items=json.load(open(sys.argv[1]))["items"]
print("Notices:", sorted(items))' "$data/WebkontoSyncV1/notices.json"
xcrun simctl spawn "$device" log show --last 2m --style compact --predicate 'process == "LH2GPXWidget" OR (process == "chronod" AND eventMessage CONTAINS "LH2GPX" AND messageType >= 16)' | tail -15
