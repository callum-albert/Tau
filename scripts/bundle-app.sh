#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${TAU_VERSION:-1.0.0}"
ARCH="$(uname -m)"
if [[ "$ARCH" == "arm64" ]]; then
  PI_ASSET="pi-darwin-arm64.tar.gz"
  OUT_DMG="Tau-macos-arm64.dmg"
else
  PI_ASSET="pi-darwin-x64.tar.gz"
  OUT_DMG="Tau-macos-x64.dmg"
fi

# Prefer MacOSX26.x SDK when running under CommandLineTools without Xcode.app's SwiftUIMacros
if [[ -z "${SDKROOT:-}" ]]; then
  if [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" && ! -d "/Applications/Xcode.app" ]]; then
    export SDKROOT="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
  fi
fi

echo "==> Building Tau ($VERSION) in release mode..."
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/Tau"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "Error: Built binary not found at $BIN_PATH" >&2
  exit 1
fi

CACHE_DIR="$ROOT_DIR/.build-cache"
mkdir -p "$CACHE_DIR"

PI_ARCHIVE="$CACHE_DIR/$PI_ASSET"
if [[ ! -f "$PI_ARCHIVE" ]]; then
  echo "==> Downloading standalone Pi runtime ($PI_ASSET)..."
  if [[ -n "${PI_VERSION:-}" ]]; then
    PI_URL="https://github.com/earendil-works/pi/releases/download/v${PI_VERSION}/${PI_ASSET}"
  else
    PI_URL="https://github.com/earendil-works/pi/releases/latest/download/${PI_ASSET}"
  fi
  curl -fL "$PI_URL" -o "$PI_ARCHIVE"
fi

APP_DIR="$ROOT_DIR/dist/Tau.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/Tau"
chmod +x "$APP_DIR/Contents/MacOS/Tau"

echo "==> Generating AppIcon.icns..."
ICONSET_DIR="$CACHE_DIR/Tau.iconset"
rm -rf "$ICONSET_DIR"
swift "$ROOT_DIR/scripts/generate-icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$APP_DIR/Contents/Resources/AppIcon.icns"

echo "==> Embedding standalone Pi runtime into Tau.app/Contents/Resources/pi..."
tar -xzf "$PI_ARCHIVE" -C "$APP_DIR/Contents/Resources"

KATEX_DIR="$CACHE_DIR/katex"
if [[ ! -f "$KATEX_DIR/katex.min.js" ]]; then
  echo "==> Downloading offline KaTeX assets..."
  mkdir -p "$KATEX_DIR/fonts"
  curl -fsSL https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js -o "$KATEX_DIR/katex.min.js"
  curl -fsSL https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css -o "$KATEX_DIR/katex.min.css"
  grep -oE 'fonts/[^)]+\.woff2' "$KATEX_DIR/katex.min.css" | sort -u | while read -r font; do
    curl -fsSL "https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/${font}" -o "$KATEX_DIR/${font}"
  done
fi

if [[ -d "$KATEX_DIR" ]]; then
  echo "==> Embedding offline KaTeX math renderer into Tau.app/Contents/Resources/katex..."
  rm -rf "$APP_DIR/Contents/Resources/katex"
  cp -R "$KATEX_DIR" "$APP_DIR/Contents/Resources/katex"
fi

if [[ -d "$ROOT_DIR/extensions" ]]; then
  echo "==> Embedding built-in Pi extensions into Tau.app/Contents/Resources/extensions..."
  rm -rf "$APP_DIR/Contents/Resources/extensions"
  cp -R "$ROOT_DIR/extensions" "$APP_DIR/Contents/Resources/extensions"
fi

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>Tau</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.callum.tau</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Tau</string>
    <key>CFBundleDisplayName</key>
    <string>Tau</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
PLIST

SIGN_IDENTITY="${TAU_SIGN_IDENTITY:-}"
if [[ -z "$SIGN_IDENTITY" ]] && security find-identity -v -p codesigning 2>/dev/null | grep -q '"Antigrav Local Dev"'; then
  SIGN_IDENTITY="Antigrav Local Dev"
fi

if [[ -n "$SIGN_IDENTITY" ]]; then
  echo "==> Signing Tau.app with identity '$SIGN_IDENTITY' (preserves macOS TCC folder permissions across updates)..."
  codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_DIR"
else
  echo "==> Ad-hoc signing Tau.app..."
  codesign --force --deep --sign - "$APP_DIR"
fi

echo "==> Creating release DMG ($OUT_DMG)..."
DMG_STAGING="$CACHE_DIR/dmg-staging"
rm -rf "$DMG_STAGING" "$ROOT_DIR/dist/$OUT_DMG"
mkdir -p "$DMG_STAGING"
cp -R "$APP_DIR" "$DMG_STAGING/Tau.app"
ln -s /Applications "$DMG_STAGING/Applications"
hdiutil create -volname "Tau" -srcfolder "$DMG_STAGING" -ov -format UDZO "$ROOT_DIR/dist/$OUT_DMG" >/dev/null
rm -rf "$DMG_STAGING"

echo "==> Done!"
du -sh "$APP_DIR" "$ROOT_DIR/dist/$OUT_DMG"
