#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -n "${CI_BUILD_NUMBER:-}" ]]; then
    [[ "$CI_BUILD_NUMBER" =~ ^[0-9]+$ ]]
    /usr/bin/sed -i '' -E "s/CURRENT_PROJECT_VERSION = [0-9]+;/CURRENT_PROJECT_VERSION = $CI_BUILD_NUMBER;/g" LH2GPX.xcodeproj/project.pbxproj
fi
