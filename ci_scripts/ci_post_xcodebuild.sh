#!/bin/sh
# Xcode Cloud, nach jedem xcodebuild: Bei einem für TestFlight signierten Build
# die letzten Commit-Titel als „Was testen?“-Text ablegen. Xcode Cloud liest
# TestFlight/WhatToTest.<Sprache>.txt neben ci_scripts automatisch ein.
set -e

if [ -z "$CI_APP_STORE_SIGNED_APP_PATH" ] || [ ! -d "$CI_APP_STORE_SIGNED_APP_PATH" ]; then
    exit 0
fi

cd "$CI_PRIMARY_REPOSITORY_PATH"
git fetch --deepen 5 >/dev/null 2>&1 || true
NOTES=$(git log -5 --pretty=format:"• %s")
[ "$LH2GPX_CLOUDKIT_ENV" = "Development" ] && NOTES="CloudKit: Development-Build (Mehr → CloudKit-Schema anlegen)
$NOTES"

mkdir -p TestFlight
printf '%s\n' "$NOTES" > TestFlight/WhatToTest.de-DE.txt
printf '%s\n' "$NOTES" > TestFlight/WhatToTest.en-US.txt
echo "ci_post_xcodebuild: TestFlight-Hinweise geschrieben"
