#!/bin/bash
# Takes the App Store screenshots with simulated data. Usage: store-screenshots.sh <LH2GPX.app> <iphone|iphone-mid|ipad>
set -euo pipefail
app="$1"; kind="$2"; id=de.roeber.LH2GPXWrapper
here="$(cd "$(dirname "$0")" && pwd)"; mkdir -p shots
case "$kind" in
    iphone) pattern='^iPhone .*Pro Max$'; size=1320x2868 ;;
    iphone-mid) pattern='^iPhone [0-9]+ Pro$'; size=1206x2622 ;;
    *) pattern='^iPad Pro 13'; size=2064x2752 ;;
esac
device=$(xcrun simctl list devices available -j | python3 -c '
import json,re,sys
d=[x["udid"] for v in json.load(sys.stdin)["devices"].values() for x in v if re.search(sys.argv[1],x["name"])]
print(d[-1])' "$pattern")
trap 'xcrun simctl shutdown "$device" || true' EXIT
xcrun simctl boot "$device"; xcrun simctl bootstatus "$device" -b >/dev/null
# The status bar of the iPad shows the date in the language of the system.
xcrun simctl spawn "$device" defaults write -g AppleLanguages -array de
xcrun simctl spawn "$device" defaults write -g AppleLocale de_DE
xcrun simctl shutdown "$device"; xcrun simctl boot "$device"; xcrun simctl bootstatus "$device" -b >/dev/null
xcrun simctl status_bar "$device" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
xcrun simctl install "$device" "$app"
xcrun simctl privacy "$device" grant location-always "$id"
data="$(xcrun simctl get_app_container "$device" "$id" data)"
cp "$here/store/demo.gpx" "$data/Documents/demo.gpx"
# -noQuestions keeps the notification prompt out of the pictures.
de=(-AppleLanguages "(de)" -AppleLocale de_DE -noQuestions)
shot() { # name, seconds to wait, launch arguments
    name="$1"; wait="$2"; shift 2
    xcrun simctl launch --terminate-running-process "$device" "$id" "${de[@]}" "$@" >/dev/null
    sleep "$wait"
    xcrun simctl io "$device" screenshot "shots/$kind-$name.png"
}
# simctl reads the way points from standard input.
sed -nE 's/.*lat="([^"]+)" lon="([^"]+)".*/\1,\2/p' "$here/store/demo.gpx" | xcrun simctl location "$device" start --speed=6 --interval=1 -
xcrun simctl launch "$device" "$id" "${de[@]}" -importFile "$data/Documents/demo.gpx" >/dev/null; sleep 15
xcrun simctl launch --terminate-running-process "$device" "$id" "${de[@]}" -startRecording >/dev/null; sleep 100
shot 1-aufnahme 12 -tab 0
shot 2-karte 20 -tab 1
shot 3-strecke 20 -showLocal YES
shot 4-statistik 12 -tab 2
shot 5-konto 8 -tab 3
shot 6-bild-teilen 20 -showLocal YES -page share
shot 7-abfliegen 24 -showLocal YES -page flight
shot 8-relief 10 -showLocal YES -page relief
shot 9-jahr 12 -showLocal YES -page year
shot 10-ebenen 8 -showLocal YES -page layers
shot 11-strecken 8 -showLocal YES -page tracks
shot 12-check 6 -showLocal YES -page check
shot 14-zeitraum 12 -tab 1 -mapTool period
shot 23-tag 14 -tab 1 -mapTool day
shot 24-tage 12 -showLocal YES -page days
shot 15-abspielen 20 -tab 1 -mapTool replay
shot 16-messen 12 -tab 1 -mapTool measure
shot 17-radar 30 -tab 1 -mapTool radar
shot 18-hier 12 -tab 1 -mapTool here
shot 19-heatmap 12 -tab 1 -lh2gpx_map_ways heat
shot 20-folgen 16 -tab 1 -mapTool follow
shot 21-dein-jahr 12 -showLocal YES -page story
shot 22-kuerzen 12 -showLocal YES -page trim
shot 13-geschafft 8 -showLocal YES -page finish
for f in shots/"$kind"-*.png; do
    got=$(sips -g pixelWidth -g pixelHeight "$f" | awk '/pixel/{print $2}' | paste -sd x -)
    echo "$f $got"; [ "$got" = "$size" ]
done
