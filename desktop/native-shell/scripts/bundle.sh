#!/usr/bin/env bash
# Build the Rust core (staticlib) + SwiftUI shell and assemble SoundCloud.app.
#
# Usage: native-shell/scripts/bundle.sh [debug|release]   → native-shell/build/SoundCloud.app
# Env:
#   SC_ARCH=arm64|x86_64   cross-build for that arch (default: host)
#   SC_DMG=1               also produce build/SoundCloud_<version>_<aarch64|x64>.dmg
#                          (the asset name the built-in updater looks for)
#   SC_SDK=/path/to/sdk    SDK override
set -euo pipefail

CONFIG="${1:-release}"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
DESKTOP="$(cd "$HERE/.." && pwd)"
ARCH="${SC_ARCH:-$(uname -m)}"
case "$ARCH" in
  arm64|aarch64) ARCH=arm64; TRIPLE=aarch64-apple-darwin; DMG_ARCH=aarch64 ;;
  x86_64|x64) ARCH=x86_64; TRIPLE=x86_64-apple-darwin; DMG_ARCH=x64 ;;
  *) echo "unknown arch $ARCH" >&2; exit 1 ;;
esac

# The Command Line Tools ship without SwiftUI's macro plugins for the 27 SDK;
# use 26.x there. With full Xcode the default SDK is fine.
if [[ -n "${SC_SDK:-}" ]]; then
  SDK="$SC_SDK"
elif [[ "$(xcode-select -p)" == *CommandLineTools* && -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
  SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
else
  SDK="$(xcrun --show-sdk-path)"
fi

echo "▸ core (cargo, feature native, $TRIPLE)"
(cd "$DESKTOP/src-tauri" && cargo build --release --lib --no-default-features --features native --target "$TRIPLE")
export SC_CORE_LIB_DIR="$DESKTOP/src-tauri/target/$TRIPLE/release"

echo "▸ shell (swift build -c $CONFIG --arch $ARCH)"
(cd "$HERE" && SDKROOT="$SDK" swift build -c "$CONFIG" --arch "$ARCH")
BIN_DIR="$(cd "$HERE" && SDKROOT="$SDK" swift build -c "$CONFIG" --arch "$ARCH" --show-bin-path)"

APP="$HERE/build/SoundCloud.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/SoundCloud" "$APP/Contents/MacOS/SoundCloud"
for b in "$BIN_DIR"/*.bundle; do [[ -e "$b" ]] && cp -R "$b" "$APP/Contents/Resources/"; done
cp "$DESKTOP/src-tauri/icons/icon.icns" "$APP/Contents/Resources/AppIcon.icns"

VERSION="$(sed -n 's/^version = "\(.*\)"/\1/p' "$DESKTOP/src-tauri/Cargo.toml" | head -1)"
# Same bundle id as the Tauri build: the updater swaps the app in place and
# macOS treats it as the same app (Dock, Login Items, permissions).
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>SoundCloud</string>
  <key>CFBundleDisplayName</key><string>SoundCloud</string>
  <key>CFBundleIdentifier</key><string>com.soundcloud.desktop</string>
  <key>CFBundleExecutable</key><string>SoundCloud</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>NSLocalNetworkUsageDescription</key><string>LAN sync between your SoundCloud devices.</string>
</dict>
</plist>
PLIST

# Guard: the app must only link system libraries (a build-machine dylib path
# here means users get "cannot be opened" at launch).
FOREIGN="$(otool -L "$APP/Contents/MacOS/SoundCloud" | tail -n +2 | awk '{print $1}' | grep -vE '^(/System/|/usr/lib/)' || true)"
if [[ -n "$FOREIGN" ]]; then
  echo "✗ non-system dylib dependencies:" >&2
  echo "$FOREIGN" >&2
  exit 1
fi

codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

# Smoke test from a relocated copy: resources must resolve inside the .app,
# not via the build directory SwiftPM bakes into Bundle.module.
SMOKE="$(mktemp -d)"
ditto "$APP" "$SMOKE/SoundCloud.app"
if ! SC_SELFTEST=1 "$SMOKE/SoundCloud.app/Contents/MacOS/SoundCloud"; then
  rm -rf "$SMOKE"
  echo "✗ packaged app failed its self-test" >&2
  exit 1
fi
rm -rf "$SMOKE"
echo "✓ $APP"

if [[ "${SC_DMG:-}" == 1 ]]; then
  DMG="$HERE/build/SoundCloud_${VERSION}_${DMG_ARCH}.dmg"
  STAGE="$(mktemp -d)"
  ditto "$APP" "$STAGE/SoundCloud.app"
  ln -s /Applications "$STAGE/Applications"
  cp "$HERE/scripts/README_MACOS.txt" "$STAGE/README_MACOS.txt"
  rm -f "$DMG"
  hdiutil create -volname SoundCloud -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
  rm -rf "$STAGE"
  echo "✓ $DMG"
fi
