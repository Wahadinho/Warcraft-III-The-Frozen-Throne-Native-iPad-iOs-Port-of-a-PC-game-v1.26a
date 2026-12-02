#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build/ios"
IPA_NAME="Warcraft_III_TfT_Lite_v1.0.0.ipa"

echo "[1/4] Configuring iOS arm64 CMake Xcode project..."
cmake -S "$ROOT_DIR" -B "$BUILD_DIR" -G Xcode \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=BOTH \
  -DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=BOTH \
  -DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=BOTH \
  -DCMAKE_PREFIX_PATH="$ROOT_DIR/third_party/ios/install" \
  -DRECOMP_LLVM_ROOT="$ROOT_DIR/third_party/ios/install"

echo "[2/4] Building Release arm64 binary..."
xcodebuild -project "$BUILD_DIR/reFrozen.xcodeproj" \
  -scheme refrozen \
  -configuration Release \
  -sdk iphoneos \
  -arch arm64 \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  build

APP_BUNDLE="$BUILD_DIR/Release-iphoneos/refrozen.app"

echo "[3/4] Copying launcher artwork & iPadOS icons..."
cp -f "$ROOT_DIR/assets/roc.jpg" "$ROOT_DIR/assets/TfT.jpg" "$ROOT_DIR/assets/ios_icons/"*.png "$APP_BUNDLE/"
rm -rf "$APP_BUNDLE/WarcraftIII"

echo "[4/4] Packaging $IPA_NAME..."
rm -rf "$BUILD_DIR/Payload" "$BUILD_DIR/$IPA_NAME"
mkdir -p "$BUILD_DIR/Payload"
cp -R "$APP_BUNDLE" "$BUILD_DIR/Payload/"
chflags -R nouchg "$BUILD_DIR/Payload" 2>/dev/null || true
chmod -R u+w "$BUILD_DIR/Payload"
(cd "$BUILD_DIR" && zip -qr "$IPA_NAME" Payload)
rm -rf "$BUILD_DIR/Payload"

ls -lh "$BUILD_DIR/$IPA_NAME"
echo "Done: $BUILD_DIR/$IPA_NAME"
