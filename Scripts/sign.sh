#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${BUILD_CERTIFICATE_BASE64:?Missing BUILD_CERTIFICATE_BASE64}"
: "${P12_PASSWORD:?Missing P12_PASSWORD}"
: "${BUILD_PROVISION_PROFILE_BASE64:?Missing BUILD_PROVISION_PROFILE_BASE64}"
: "${RUNNER_TEMP:?GitHub runner required}"
umask 077
scratch="$(mktemp -d "$RUNNER_TEMP/dilo.XXXXXX")"
keychain="$scratch/dilo.keychain-db"
keypass="$(openssl rand -hex 32)"
installed=""
cleanup() {
    security delete-keychain "$keychain" >/dev/null 2>&1 || true
    if [[ -n "$installed" ]]; then rm -f "$installed"; fi
    rm -f "$scratch/identity.p12" "$scratch/app.mobileprovision" "$scratch/profile.plist"
}
trap cleanup EXIT
printf '%s' "$BUILD_CERTIFICATE_BASE64" | /usr/bin/base64 -D > "$scratch/identity.p12"
printf '%s' "$BUILD_PROVISION_PROFILE_BASE64" | /usr/bin/base64 -D > "$scratch/app.mobileprovision"
unset BUILD_CERTIFICATE_BASE64 BUILD_PROVISION_PROFILE_BASE64
security cms -D -i "$scratch/app.mobileprovision" > "$scratch/profile.plist"
python3 Scripts/profile.py "$scratch"
uuid="$(cat "$scratch/uuid")"
team="$(cat "$scratch/team")"
bundle="$(cat "$scratch/bundle")"
security create-keychain -p "$keypass" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$keypass" "$keychain"
security import "$scratch/identity.p12" -P "$P12_PASSWORD" -f pkcs12 -k "$keychain" -T /usr/bin/codesign -T /usr/bin/security
unset P12_PASSWORD
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keypass" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain"
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles"
test ! -e "$profiles/$uuid.mobileprovision"
installed="$profiles/$uuid.mobileprovision"
cp "$scratch/app.mobileprovision" "$installed"

archive="$scratch/Dilo.xcarchive"
xcodebuild -project Dilo.xcodeproj -scheme Dilo -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$archive" \
    DILO_SIGN_STYLE=Manual DILO_SIGN_IDENTITY="Apple Distribution" \
    DEVELOPMENT_TEAM="$team" DILO_BUNDLE_ID="$bundle" \
    DILO_PROFILE="$uuid" archive
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$scratch/export" \
    -exportOptionsPlist "$scratch/exportOptions.plist"
ipas=("$scratch"/export/*.ipa)
test "${#ipas[@]}" -eq 1 && test -s "${ipas[0]}"
unzip -q "${ipas[0]}" -d "$scratch/verify"
app="$scratch/verify/Payload/Dilo.app"
codesign --verify --strict --deep "$app"
test -s "$app/embedded.mobileprovision"
test -s "$app/PrivacyInfo.xcprivacy"
test -s "$app/Qwen-LICENSE.txt"
find "$app" -type f -name '*.metallib' -size +0c -print | grep -q .
test "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")" = "$bundle"
mkdir -p build/artifacts
cp "${ipas[0]}" build/artifacts/Dilo-AdHoc.ipa
