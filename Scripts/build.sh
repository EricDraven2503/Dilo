#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD/build"
mkdir -p "$root/artifacts"
args=(-project Dilo.xcodeproj -scheme Dilo -configuration Release
      -derivedDataPath "$root/DerivedData" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO)
python3 Scripts/simulator.py
sim="$root/SimulatorData/Build/Products/Release-iphonesimulator/Dilo.app"
test -x "$sim/Dilo"
ditto -c -k --keepParent "$sim" "$root/artifacts/Dilo-Simulator.zip"

xcodebuild "${args[@]}" -sdk iphoneos -destination 'generic/platform=iOS' build
app="$root/DerivedData/Build/Products/Release-iphoneos/Dilo.app"
test -x "$app/Dilo"
test -s "$app/Jyutping.json"
test -s "$app/Catalog.json"
test -s "$app/PrivacyInfo.xcprivacy"
test -s "$app/Qwen-LICENSE.txt"
find "$app" -type f -name '*.metallib' -size +0c -print | grep -q .
test "$(/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$app/Info.plist")" = '18.0'
/usr/libexec/PlistBuddy -c 'Print :NSMicrophoneUsageDescription' "$app/Info.plist"
/usr/libexec/PlistBuddy -c 'Print :NSSpeechRecognitionUsageDescription' "$app/Info.plist"
xcrun lipo "$app/Dilo" -verify_arch arm64

stage="$(mktemp -d "$root/unsigned.XXXXXX")"
mkdir "$stage/Payload"
ditto "$app" "$stage/Payload/Dilo.app"
(cd "$stage" && /usr/bin/zip -q -r -y "$root/artifacts/Dilo-unsigned.ipa" Payload)
unzip -tq "$root/artifacts/Dilo-unsigned.ipa"
