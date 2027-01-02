#!/usr/bin/env bash
set -euo pipefail

APP_NAME="DockPaper"
BUNDLE_ID="dev.dockpaper.app"
BUILD_DIR="build"
APP_BUNDLE="${APP_NAME}.app"
STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/dockpaper-stage.XXXXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT
STAGE_BUNDLE="${STAGE_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${STAGE_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
MIN_MACOS="${MIN_MACOS:-26.0}"
APP_VERSION="${DOCKPAPER_VERSION:-0.6.0}"
BUILD_NUMBER="${DOCKPAPER_BUILD:-16}"
UPDATE_KEY="${DOCKPAPER_UPDATE_PUBLIC_KEY:-}"
[[ "$APP_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$BUILD_NUMBER" =~ ^[1-9][0-9]*$ ]] || exit 1
if [[ -n "$UPDATE_KEY" && ! "$UPDATE_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]]; then
  echo "Invalid Ed25519 update public key" >&2; exit 1
fi
IDENTITY="${DOCKPAPER_SIGN_IDENTITY:-}"
if [[ -n "$IDENTITY" && -z "$UPDATE_KEY" ]]; then
    echo "Distribution builds require DOCKPAPER_UPDATE_PUBLIC_KEY" >&2
    exit 1
fi
sign_component() {
    if [[ -n "$IDENTITY" ]]; then
        codesign --force --timestamp --options runtime --sign "$IDENTITY" "$@"
    else
        codesign --force --sign - "$@"
    fi
}
UNIVERSAL=false
MAKE_DMG=false
for arg in "$@"; do
  case "$arg" in
    --universal) UNIVERSAL=true ;;
    --dmg) MAKE_DMG=true ;;
    *)
      echo "Unknown option: $arg (supported: --universal --dmg)" >&2
      exit 1
      ;;
  esac
done

# Stage outside iCloud Drive ~/Documents so FileProvider xattrs don't break strict codesign
mkdir -p "${BUILD_DIR}" "${MACOS_DIR}" "${RESOURCES_DIR}"

sdk="$STAGE_DIR/sdk"
./Tools/sparkle.sh "$sdk"
mkdir -p "$CONTENTS_DIR/Frameworks"
ditto "$sdk/Sparkle.framework" "$CONTENTS_DIR/Frameworks/Sparkle.framework"
cp "$sdk/LICENSE" "$RESOURCES_DIR/Sparkle-LICENSE"

compile_app_slice() {
  local arch="$1"
  local out="$2"
  echo "→ Compiling ${APP_NAME} (${arch}-apple-macosx${MIN_MACOS})..."
  swiftc \
    -swift-version 6 -O \
    -target "${arch}-apple-macosx${MIN_MACOS}" \
    -module-cache-path "${BUILD_DIR}/ModuleCache" \
    -D DOCKPAPER_SPARKLE -F "$sdk" -framework Sparkle \
    -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' \
    -framework AppKit \
    -framework AVFoundation \
    -framework SwiftUI \
    -framework SpriteKit \
    -framework ApplicationServices \
    -framework ServiceManagement \
    -framework CoreGraphics \
    -framework IOKit \
    -o "$out" \
    Sources/*.swift
}

if "$UNIVERSAL"; then
  compile_app_slice "arm64" "${STAGE_DIR}/${APP_NAME}-arm64"
  compile_app_slice "x86_64" "${STAGE_DIR}/${APP_NAME}-x86_64"
  lipo -create "${STAGE_DIR}/${APP_NAME}-arm64" "${STAGE_DIR}/${APP_NAME}-x86_64" -output "${MACOS_DIR}/${APP_NAME}"
else
  compile_app_slice "arm64" "${MACOS_DIR}/${APP_NAME}"
fi

cat > "${CONTENTS_DIR}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>${APP_NAME}</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleName</key>
  <string>${APP_NAME}</string>
  <key>CFBundleDisplayName</key>
  <string>DockPaper</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIconName</key>
  <string>AppIcon</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>${APP_VERSION}</string>
  <key>CFBundleVersion</key>
  <string>${BUILD_NUMBER}</string>
  <key>SUPublicEDKey</key><string>${UPDATE_KEY}</string>
  <key>SUEnableAutomaticChecks</key><false/>
  <key>SUAllowsAutomaticUpdates</key><false/>
  <key>SUAutomaticallyUpdate</key><false/>
  <key>SUEnableSystemProfiling</key><false/>
  <key>SURequireSignedFeed</key><true/>
  <key>SURequireFeedBundleIdentifier</key><true/>
  <key>SUVerifyUpdateBeforeExtraction</key><true/>
  <key>LSMinimumSystemVersion</key>
  <string>${MIN_MACOS}</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>同步音乐 App 的歌曲、封面和播放进度，并从桌面控制播放。</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
EOF

mkdir -p "$RESOURCES_DIR/Wallpaper"
cp Wallpaper/index.html Wallpaper/*.png Wallpaper/Lock.mp4 "$RESOURCES_DIR/Wallpaper/"
saver="$RESOURCES_DIR/SnowKitten.saver/Contents"
mkdir -p "$saver/MacOS" "$saver/Resources"
cp Saver/Info.plist "$saver/"
cp LICENSE "$RESOURCES_DIR/LICENSE"
cp LICENSE "$saver/Resources/LICENSE"
cp Saver/LockStill.png Saver/thumbnail.png Saver/thumbnail@2x.png Saver/preview.png "$saver/Resources/"
if [ -d "Saver/zh_CN.lproj" ]; then
  cp -R Saver/zh_CN.lproj "$saver/Resources/"
fi
mv "$RESOURCES_DIR/Wallpaper/Lock.mp4" "$saver/Resources/"
if "$UNIVERSAL"; then
  swiftc -swift-version 6 -O -target "arm64-apple-macosx${MIN_MACOS}" -parse-as-library -Xlinker -bundle -framework ScreenSaver -framework AVFoundation Saver/Kitten.swift -o "${STAGE_DIR}/SnowKitten-arm64"
  swiftc -swift-version 6 -O -target "x86_64-apple-macosx${MIN_MACOS}" -parse-as-library -Xlinker -bundle -framework ScreenSaver -framework AVFoundation Saver/Kitten.swift -o "${STAGE_DIR}/SnowKitten-x86_64"
  lipo -create "${STAGE_DIR}/SnowKitten-arm64" "${STAGE_DIR}/SnowKitten-x86_64" -output "$saver/MacOS/SnowKitten"
else
  swiftc -swift-version 6 -O -target "arm64-apple-macosx${MIN_MACOS}" -parse-as-library -Xlinker -bundle -framework ScreenSaver -framework AVFoundation Saver/Kitten.swift -o "$saver/MacOS/SnowKitten"
fi
xattr -cr "$saver" || true
sign_component "$RESOURCES_DIR/SnowKitten.saver"
# Copy assets if present
if [ -d "assets" ]; then
  cp -R assets/*.png "${RESOURCES_DIR}/"
  if [ -f "assets/AppIcon.icns" ]; then
    cp -f assets/AppIcon.icns "${RESOURCES_DIR}/"
  fi
fi

# Strip any stray extended attributes, sign, and verify strictly before copying into workspace
xattr -cr "${STAGE_BUNDLE}" 2>/dev/null || true
if [[ -n "$IDENTITY" ]]; then
  framework="$CONTENTS_DIR/Frameworks/Sparkle.framework"
  for helper in "$framework"/Versions/Current/XPCServices/*.xpc "$framework/Autoupdate" "$framework/Updater.app"; do
    sign_component "$helper"
  done
  sign_component "$framework"
  cat > "$STAGE_DIR/app.entitlements" <<'PLIST'
<plist version="1.0"><dict>
  <key>com.apple.security.automation.apple-events</key><true/>
</dict></plist>
PLIST
  sign_component --entitlements "$STAGE_DIR/app.entitlements" "$STAGE_BUNDLE"
else
  sign_component "$STAGE_BUNDLE"
fi
codesign --verify --deep --strict "${STAGE_BUNDLE}"

# FileProvider can add FinderInfo again after codesign. Keep the real bundle
# on the local volume and expose a stable link per checkout when affected.
if [ -e "$APP_BUNDLE" ] && [ ! -L "$APP_BUNDLE" ] && [ ! -f "$APP_BUNDLE/Contents/MacOS/$APP_NAME" ]; then
  echo "Unexpected output at $APP_BUNDLE" >&2
  exit 1
fi

destination="$APP_BUNDLE"
case "$(pwd -P)/" in
  "$HOME/Documents/"*|"$HOME/Desktop/"*|"$HOME/Library/Mobile Documents/"*|"$HOME/Library/CloudStorage/"*) use_local=true ;;
  *) use_local=false ;;
esac
if "$use_local" || [ -L "$APP_BUNDLE" ] || xattr -p 'com.apple.fileprovider.fpfs#P' "$APP_BUNDLE" >/dev/null 2>&1; then
  checkout="$(pwd -P | shasum -a 256 | cut -c1-16)"
  local_build="$HOME/Library/Developer/DockPaper/Builds/$checkout"
  mkdir -p "$local_build"
  destination="$local_build/$APP_BUNDLE"
  rm -rf "$destination"
  ditto --norsrc --noextattr "$STAGE_BUNDLE" "$destination"
  codesign --verify --deep --strict "$destination"
  rm -rf "$APP_BUNDLE"
  ln -s "$destination" "$APP_BUNDLE"
else
  rm -rf "$APP_BUNDLE"
  ditto --norsrc --noextattr "$STAGE_BUNDLE" "$APP_BUNDLE"
fi
codesign --verify --deep --strict "$APP_BUNDLE"
echo "✓ Built, signed & verified $destination (minOS ${MIN_MACOS})!"

if "$MAKE_DMG"; then
  ARCH_SUFFIX="arm64"
  if "$UNIVERSAL"; then ARCH_SUFFIX="universal"; fi
  DMG_NAME="${APP_NAME}-${APP_VERSION}-${ARCH_SUFFIX}.dmg"
  DMG_STAGE="${STAGE_DIR}/dmg-root"
  DMG_TMP="${STAGE_DIR}/${DMG_NAME}"
  DMG_OUT="${BUILD_DIR}/${DMG_NAME}"
  mkdir -p "$DMG_STAGE"
  ditto --norsrc --noextattr "$STAGE_BUNDLE" "${DMG_STAGE}/${APP_BUNDLE}"
  ln -s /Applications "${DMG_STAGE}/Applications"
  hdiutil create -volname "${APP_NAME}" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_TMP" >/dev/null
  if [[ -n "$IDENTITY" ]]; then
    codesign --force --timestamp --sign "$IDENTITY" "$DMG_TMP"
  else
    codesign --force --sign - "$DMG_TMP"
  fi
  rm -f "$DMG_OUT"
  cp "$DMG_TMP" "$DMG_OUT"
  (cd "$BUILD_DIR" && shasum -a 256 "$DMG_NAME" > SHA256SUMS.txt)
  echo "✓ Packaged DMG: ${DMG_OUT}"
  cat "${BUILD_DIR}/SHA256SUMS.txt"
fi
