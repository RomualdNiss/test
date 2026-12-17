#!/bin/bash
# Depuis la racine sur macOS, avec le compte Apple configuré dans Xcode.
set -euo pipefail
[[ "${1:-}" =~ ^[1-9][0-9]*$ ]] || { echo "Usage : bash scripts/testflight.sh NUMERO"; exit 1; }
test -s Config/Secrets.xcconfig
xcodegen generate
archive="$PWD/build/Fadio-$1.xcarchive"
[[ ! -e "$archive" ]] || { echo "Archive déjà présente"; exit 1; }
mkdir -p build
xcodebuild -quiet -project Fadio.xcodeproj -scheme Fadio -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$archive" \
  -allowProvisioningUpdates CURRENT_PROJECT_VERSION="$1" archive
app="$archive/Products/Applications/Fadio.app"
python3 scripts/check-release.py "$app" --signed
codesign --verify --deep --strict "$app"
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist Config/ExportOptions.plist \
  -exportPath "build/export-$1" -allowProvisioningUpdates
