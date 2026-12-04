#!/bin/bash
# Builds the SwiftPM executable and wraps it in build/VoiceNote.app so macOS
# privacy prompts (mic, system audio) work. Usage: scripts/bundle.sh [debug|release]
set -euo pipefail
# xcode-select may still point at the Command Line Tools, which lack the SwiftUI macros.
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
cd "$(dirname "$0")/.."

CONFIG="${1:-debug}"
swift build -c "$CONFIG"
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/VoiceNote.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/VoiceNote" "$APP/Contents/MacOS/VoiceNote"
cp Resources/Info.plist "$APP/Contents/Info.plist"
find "$BIN_DIR" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$APP/Contents/Resources/" \;

# Prefer a real Apple Development certificate: macOS ties privacy permissions (mic, system
# audio) to the signature, and ad-hoc signatures change on every build.
IDENTITY="$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ { print $2; exit }')"
codesign --force --sign "${IDENTITY:--}" --entitlements Resources/VoiceNote.entitlements "$APP"
echo "Built $APP (signed: ${IDENTITY:-ad-hoc})"
