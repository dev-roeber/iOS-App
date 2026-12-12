#!/bin/sh
# Xcode Cloud: setzt die Build-Nummer auf CI_BUILD_NUMBER, damit jeder Upload
# eine eindeutige, steigende Nummer hat. Lokal passiert nichts.
set -e

if [ -z "$CI_BUILD_NUMBER" ]; then
    echo "ci_pre_xcodebuild: kein CI_BUILD_NUMBER, lokale Build-Nummer bleibt"
    exit 0
fi

cd "$CI_PRIMARY_REPOSITORY_PATH"
sed -i '' "s/CURRENT_PROJECT_VERSION = [0-9]*;/CURRENT_PROJECT_VERSION = $CI_BUILD_NUMBER;/g" LH2GPX.xcodeproj/project.pbxproj
echo "ci_pre_xcodebuild: CURRENT_PROJECT_VERSION=$CI_BUILD_NUMBER"
