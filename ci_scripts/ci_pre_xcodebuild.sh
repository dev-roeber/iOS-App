#!/bin/sh
# Xcode Cloud, vor jedem xcodebuild:
# Build-Nummer = CI_BUILD_NUMBER, damit jeder Upload eine eindeutige,
# steigende Nummer hat.
# Lokal (ohne CI_BUILD_NUMBER) passiert nichts.
set -e

if [ -z "$CI_BUILD_NUMBER" ]; then
    echo "ci_pre_xcodebuild: kein CI_BUILD_NUMBER, lokaler Build bleibt unverändert"
    exit 0
fi

python3 "$CI_PRIMARY_REPOSITORY_PATH/ci_scripts/check_intent_descriptions.py"

PROJECT="$CI_PRIMARY_REPOSITORY_PATH/LH2GPX.xcodeproj/project.pbxproj"

sed -i '' "s/CURRENT_PROJECT_VERSION = [0-9]*;/CURRENT_PROJECT_VERSION = $CI_BUILD_NUMBER;/g" "$PROJECT"
echo "ci_pre_xcodebuild: CURRENT_PROJECT_VERSION=$CI_BUILD_NUMBER"

