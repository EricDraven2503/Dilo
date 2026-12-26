#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
TEMP_DIR="$(mktemp -d)"
trap 'rm -f "$TEMP_DIR/DomainTests"; rmdir "$TEMP_DIR"' EXIT
swiftc -frontend -parse Dilo/*.swift Dilo/*/*.swift
python3 Tests/test_profile.py
swiftc Dilo/Core/*.swift Tests/DomainTests.swift Tests/ConversationTests.swift -o "$TEMP_DIR/DomainTests"
"$TEMP_DIR/DomainTests" Dilo/Resources/Catalog.json
if command -v node >/dev/null 2>&1; then
  node --test Tests/ServiceTests.mjs
else
  # WSL can use the host installation when Node is only installed on Windows.
  node.exe --test Tests/ServiceTests.mjs
fi
if [ "${DILO_TESTS_ONLY:-0}" != 1 ] && command -v xcodebuild >/dev/null 2>&1; then
  xcodebuild -project Dilo.xcodeproj -scheme Dilo -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
fi
