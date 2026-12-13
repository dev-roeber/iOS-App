#!/bin/sh
# Xcode Cloud, vor jedem xcodebuild:
# 1. Build-Nummer = CI_BUILD_NUMBER, damit jeder Upload eine eindeutige,
#    steigende Nummer hat.
# 2. Optional: Workflow-Variable LH2GPX_CLOUDKIT_ENV=Development schaltet einen
#    Release-/TestFlight-Build auf die CloudKit-Development-Umgebung, um das
#    Schema ohne Mac anzulegen. Ohne Variable bleibt Release auf Production.
# Lokal (ohne CI_BUILD_NUMBER) passiert nichts.
set -e

if [ -z "$CI_BUILD_NUMBER" ]; then
    echo "ci_pre_xcodebuild: kein CI_BUILD_NUMBER, lokaler Build bleibt unverändert"
    exit 0
fi

PROJECT="$CI_PRIMARY_REPOSITORY_PATH/LH2GPX.xcodeproj/project.pbxproj"

sed -i '' "s/CURRENT_PROJECT_VERSION = [0-9]*;/CURRENT_PROJECT_VERSION = $CI_BUILD_NUMBER;/g" "$PROJECT"
echo "ci_pre_xcodebuild: CURRENT_PROJECT_VERSION=$CI_BUILD_NUMBER"

case "$LH2GPX_CLOUDKIT_ENV" in
    Development|Production)
        sed -i '' "s/CLOUDKIT_ENVIRONMENT = [A-Za-z]*;/CLOUDKIT_ENVIRONMENT = $LH2GPX_CLOUDKIT_ENV;/g" "$PROJECT"
        echo "ci_pre_xcodebuild: CLOUDKIT_ENVIRONMENT=$LH2GPX_CLOUDKIT_ENV"
        ;;
    "") ;;
    *) echo "ci_pre_xcodebuild: LH2GPX_CLOUDKIT_ENV muss Development oder Production sein"; exit 1 ;;
esac
