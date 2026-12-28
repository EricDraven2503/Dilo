#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
TEMP_DIR="$(mktemp -d)"
trap 'rm -f "$TEMP_DIR/DomainTests"; rmdir "$TEMP_DIR"' EXIT
swiftc -frontend -parse Dilo/*.swift Dilo/*/*.swift
python3 Tests/test_profile.py
swiftc -whole-module-optimization -Onone Dilo/Core/*.swift Dilo/StudyModel.swift Dilo/Services/Tutor.swift Dilo/Services/QwenEngine.swift Dilo/Services/SpokenAudio.swift Tests/*.swift -o "$TEMP_DIR/DomainTests"
"$TEMP_DIR/DomainTests" Dilo/Resources/Catalog.json
if [ "${DILO_TESTS_ONLY:-0}" != 1 ] && command -v xcodebuild >/dev/null 2>&1; then
  python3 Scripts/simulator.py
fi
