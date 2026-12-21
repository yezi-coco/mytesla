#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
IOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$IOS_DIR/build"
DERIVED_DIR="$BUILD_DIR/DerivedData"
IPA_PATH="$BUILD_DIR/MyTesla-unsigned.ipa"

echo "==> Regenerating Xcode project..."
python3 "$SCRIPT_DIR/generate_xcodeproj.py"

echo "==> Cleaning build folder..."
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/Payload"

echo "==> Building unsigned Release .app for iPhone (iphoneos)..."
xcodebuild \
  -project "$IOS_DIR/MyTesla.xcodeproj" \
  -scheme MyTesla \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED_DIR" \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  build

APP_PATH="$DERIVED_DIR/Build/Products/Release-iphoneos/MyTesla.app"
if [ ! -d "$APP_PATH" ]; then
  echo "ERROR: Built .app not found at $APP_PATH" >&2
  exit 1
fi

echo "==> Packaging IPA for SideStore..."
cp -R "$APP_PATH" "$BUILD_DIR/Payload/"
(cd "$BUILD_DIR" && zip -qry "$IPA_PATH" Payload)

echo "==> Done! Unsigned IPA ready at:"
echo "    $IPA_PATH"
