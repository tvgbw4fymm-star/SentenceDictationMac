#!/bin/bash
# Builds a standalone, locally runnable app in dist/. Does not install, sign for
# distribution, notarize, or push anything.
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$PROJECT_ROOT/dist/逐句听写.app"
BIN_DIR="$PROJECT_ROOT/.build/release"

case "$APP" in
  "$PROJECT_ROOT"/dist/*.app) ;;
  *) echo "Refusing to replace unexpected app path: $APP" >&2; exit 1 ;;
esac

echo "==> Swift release build"
cd "$PROJECT_ROOT"
swift build -c release --product ZhuJuTingXie

echo "==> Assemble app bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Scripts" "$APP/Contents/Resources/Fonts" "$APP/Contents/Resources/Icons"
cp "$BIN_DIR/ZhuJuTingXie" "$APP/Contents/MacOS/ZhuJuTingXie"
chmod +x "$APP/Contents/MacOS/ZhuJuTingXie"
cp "$PROJECT_ROOT/build-support/Info.plist" "$APP/Contents/Info.plist"
cp "$PROJECT_ROOT/build-support/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$PROJECT_ROOT/Resources/Fonts/LXGWWenKai-Light.ttf" "$APP/Contents/Resources/Fonts/"
cp "$PROJECT_ROOT/Resources/Fonts/LICENSE-LXGWWenKai.txt" "$APP/Contents/Resources/Fonts/"
cp "$PROJECT_ROOT/Resources/Fonts/JetBrainsMono-Regular.ttf" "$APP/Contents/Resources/Fonts/"
cp "$PROJECT_ROOT/Resources/Fonts/LICENSE-JetBrainsMono.txt" "$APP/Contents/Resources/Fonts/"
cp "$PROJECT_ROOT/Resources/Fonts/Inter-Regular.ttf" "$APP/Contents/Resources/Fonts/"
cp "$PROJECT_ROOT/Resources/Fonts/Inter-Medium.ttf" "$APP/Contents/Resources/Fonts/"
cp "$PROJECT_ROOT/Resources/Fonts/Inter-SemiBold.ttf" "$APP/Contents/Resources/Fonts/"
cp "$PROJECT_ROOT/Resources/Fonts/Inter-Bold.ttf" "$APP/Contents/Resources/Fonts/"
cp "$PROJECT_ROOT/Resources/Fonts/LICENSE-Inter.txt" "$APP/Contents/Resources/Fonts/"
cp "$PROJECT_ROOT/Resources/Icons/"*.png "$APP/Contents/Resources/Icons/"
cp "$PROJECT_ROOT/Scripts/audio_sentence_splitter.py" "$APP/Contents/Resources/Scripts/"
cp "$PROJECT_ROOT/Scripts/audio_sentence_splitter_v2.py" "$APP/Contents/Resources/Scripts/"
cp "$PROJECT_ROOT/Scripts/dictation_pipeline.py" "$APP/Contents/Resources/Scripts/"

# Defensive: no Python bytecode caches belong in a signed app bundle.
find "$APP" -name '__pycache__' -type d -prune -exec rm -rf {} + 2>/dev/null || true
# macOS file-provider metadata can be attached to bundles under ~/Documents.
xattr -cr "$APP" 2>/dev/null || true

echo "==> Ad-hoc code signature (local QA only)"
# Running from ~/Documents lets iCloud/FileProvider reattach Finder metadata
# between clearing extended attributes and signing. Retry once after a short
# settle delay; sealing and extended attributes are independent.
sign_app() {
  xattr -cr "$APP" 2>/dev/null || true
  xattr -d com.apple.FinderInfo "$APP" 2>/dev/null || true
  xattr -d 'com.apple.fileprovider.fpfs#P' "$APP" 2>/dev/null || true
  codesign --force --deep --sign - --timestamp=none "$APP"
}
if ! sign_app; then
  echo "    signature attempt hit file-provider metadata; retrying"
  sleep 0.5
  sign_app
fi
if codesign --verify --deep --strict "$APP" >/dev/null 2>&1; then
  echo "    strict code signature verification passed"
else
  # Finder/file-provider metadata is not part of the sealed code. Re-check
  # standard content/resource verification if the strict metadata check fails.
  echo "    strict metadata check skipped; verifying sealed content"
  codesign --verify --deep "$APP"
fi

echo "==> Built: $APP"
echo "    Launch: open \"$APP\""
echo "    Bundle ID: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
