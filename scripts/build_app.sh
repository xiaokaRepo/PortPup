#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ARCH="arm64"
VERSION="1.0.0"
PACKAGE_RELEASE=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --arch)
      ARCH="$2"
      shift 2
      ;;
    --version)
      VERSION="${2#v}"
      shift 2
      ;;
    --package-release)
      PACKAGE_RELEASE=1
      shift
      ;;
    *)
      echo "Unknown option: $1" >&2
      exit 1
      ;;
  esac
done

BUILD_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$BUILD_DIR/PortPup.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
SDK_PATH="$(xcrun --show-sdk-path)"

compile_slice() {
  local target_arch="$1"
  local out_bin="$2"
  echo "==> Compiling PortPup ($target_arch, -Osize)..."
  mkdir -p "$(dirname "$out_bin")"
  swiftc \
    -Osize \
    -whole-module-optimization \
    -target "${target_arch}-apple-macosx13.0" \
    -sdk "$SDK_PATH" \
    -framework AppKit \
    -framework ServiceManagement \
    "$ROOT_DIR"/Sources/PortPup/*.swift \
    -o "$out_bin"
  strip -x "$out_bin" || true
}

cd "$ROOT_DIR"
BIN_PATH="$ROOT_DIR/.build/release/PortPup-${ARCH}"

if [[ "$ARCH" == "universal" ]]; then
  ARM_BIN="$ROOT_DIR/.build/release/PortPup-arm64"
  X64_BIN="$ROOT_DIR/.build/release/PortPup-x86_64"
  compile_slice "arm64" "$ARM_BIN"
  compile_slice "x86_64" "$X64_BIN"
  lipo -create -output "$BIN_PATH" "$ARM_BIN" "$X64_BIN"
else
  compile_slice "$ARCH" "$BIN_PATH"
fi

echo "==> Packaging PortPup.app (v${VERSION}, ${ARCH})..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$RESOURCES_DIR/zh-Hans.lproj" "$RESOURCES_DIR/en.lproj"
cp "$BIN_PATH" "$MACOS_DIR/PortPup"

cat > "$RESOURCES_DIR/zh-Hans.lproj/InfoPlist.strings" <<'STRINGS'
"CFBundleDisplayName" = "看门狗";
"CFBundleName" = "看门狗";
STRINGS

cat > "$RESOURCES_DIR/en.lproj/InfoPlist.strings" <<'STRINGS'
"CFBundleDisplayName" = "PortPup";
"CFBundleName" = "PortPup";
STRINGS

# Generate AppIcon.icns directly using host-compatible binary
ICON_RUNNER="$MACOS_DIR/PortPup"
if [[ "$ARCH" == "x86_64" && "$(uname -m)" == "arm64" && -x "$ROOT_DIR/.build/release/PortPup-arm64" ]]; then
  ICON_RUNNER="$ROOT_DIR/.build/release/PortPup-arm64"
fi
"$ICON_RUNNER" --export-icns "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>PortPup</string>
    <key>CFBundleExecutable</key>
    <string>PortPup</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.portpup.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>PortPup</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

echo "==> Ad-hoc signing PortPup.app..."
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --deep --strict "$APP_BUNDLE"

if [[ "$PACKAGE_RELEASE" -eq 1 ]]; then
  ARTIFACT_BASE="PortPup-v${VERSION}-macos-${ARCH}"
  ZIP_PATH="$BUILD_DIR/${ARTIFACT_BASE}.zip"
  echo "==> Creating ZIP archive: ${ZIP_PATH}"
  rm -f "$ZIP_PATH"
  ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

  if [[ "$ARCH" == "universal" ]]; then
    DMG_PATH="$BUILD_DIR/${ARTIFACT_BASE}.dmg"
    DMG_STAGE="$(mktemp -d)"
    cp -R "$APP_BUNDLE" "$DMG_STAGE/"
    ln -s /Applications "$DMG_STAGE/Applications"
    rm -f "$DMG_PATH"
    echo "==> Creating DMG image: ${DMG_PATH}"
    hdiutil create -volname "PortPup" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null
    rm -rf "$DMG_STAGE"
  fi
fi

echo "==> Done!"
du -sh "$APP_BUNDLE" "$MACOS_DIR/PortPup" "$RESOURCES_DIR/AppIcon.icns"
