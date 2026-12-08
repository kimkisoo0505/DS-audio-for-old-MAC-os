#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT_APP="$(dirname "$SCRIPT_DIR")/DS audio Lion.app"
CONTENTS="$OUT_APP/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"

rm -rf "$OUT_APP"
mkdir -p "$MACOS_DIR" "$RES_DIR"

cp "$SCRIPT_DIR/Resources/Info.plist" "$CONTENTS/Info.plist"
cp "$SCRIPT_DIR/Resources/AppIcon.icns" "$RES_DIR/AppIcon.icns"

SDK_PATH="$(xcrun --show-sdk-path --sdk macosx)"

swiftc \
  -O \
  -target x86_64-apple-macosx10.15 \
  -sdk "$SDK_PATH" \
  -framework Cocoa \
  -framework AVFoundation \
  -framework MediaPlayer \
  -framework Security \
  -o "$MACOS_DIR/DSAudioMac" \
  "$SCRIPT_DIR/Sources/DSAudioMac/Models/LyricsParser.swift" \
  "$SCRIPT_DIR/Sources/DSAudioMac/Models/SynologyModels.swift" \
  "$SCRIPT_DIR/Sources/DSAudioMac/Services/KeychainHelper.swift" \
  "$SCRIPT_DIR/Sources/DSAudioMac/Services/LocalStreamProxy.swift" \
  "$SCRIPT_DIR/Sources/DSAudioMac/Services/SynologyAPI.swift" \
  "$SCRIPT_DIR/Sources/DSAudioMac/Services/AudioPlayerManager.swift" \
  "$SCRIPT_DIR/Sources/DSAudioMac/UI/IconHelper.swift" \
  "$SCRIPT_DIR/Sources/DSAudioMac/UI/LionSkeuoViews.swift" \
  "$SCRIPT_DIR/Sources/DSAudioMac/UI/LoginWindowController.swift" \
  "$SCRIPT_DIR/Sources/DSAudioMac/UI/MainWindowController.swift" \
  "$SCRIPT_DIR/Sources/DSAudioMac/main.swift"

codesign --force --deep --sign - "$OUT_APP"

echo "Built: $OUT_APP"
