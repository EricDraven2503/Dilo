#!/bin/bash
set -euo pipefail

# Pick the highest installed stable Xcode. Keep the change local to this Actions job.
developer="$(python3 - <<'PY'
import pathlib, re
apps = {}
for app in pathlib.Path('/Applications').glob('Xcode*.app'):
    m = re.fullmatch(r'Xcode_(\d+(?:\.\d+)*)\.app', app.name)
    if m and (app / 'Contents/Developer/usr/bin/xcodebuild').exists():
        apps[tuple(map(int, m.group(1).split('.')))] = app
print((apps[max(apps)] if apps else pathlib.Path('/Applications/Xcode.app')) / 'Contents/Developer')
PY
)"
export DEVELOPER_DIR="$developer"
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-version
probe="$(mktemp -d)"
trap 'rm -f "$probe/test.metal" "$probe/test.air"; rmdir "$probe"' EXIT
echo 'kernel void checkMetal() {}' > "$probe/test.metal"
if ! xcrun --sdk iphoneos metal -c "$probe/test.metal" -o "$probe/test.air" >/dev/null 2>&1; then
    xcodebuild -downloadComponent metalToolchain
    xcrun --sdk iphoneos metal -c "$probe/test.metal" -o "$probe/test.air"
fi
echo "DEVELOPER_DIR=$DEVELOPER_DIR" >> "${GITHUB_ENV:?GitHub Actions env missing}"
