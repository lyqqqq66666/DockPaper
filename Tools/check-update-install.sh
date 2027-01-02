#!/bin/bash
# Real Sparkle install in a disposable LSUIElement test app. No DockPaper preferences, keychain or remote feed.
set -euo pipefail
cd "$(dirname "$0")/.."
screens="${1:-}"
if [[ -n "$screens" ]]; then
    mkdir -p "$screens"
    screens=$(cd "$screens" && pwd)
fi
assets="$PWD/assets"
scratch="$(mktemp -d /private/tmp/dp-upgrade.XXXXXXXX)"
trap 'rm -rf "$scratch"' EXIT
Tools/sparkle.sh "$scratch/sdk"
sources=()
for file in Sources/*.swift; do
    if [[ "$file" != Sources/main.swift ]]; then sources+=("$file"); fi
done
swiftc -swift-version 6 -D PANEL_TEST -D DOCKPAPER_SPARKLE -D UPDATE_TEST -F "$scratch/sdk" -framework Sparkle \
    -Xlinker -rpath -Xlinker '@executable_path/../Frameworks' "${sources[@]}" Tools/UpdateProbe.swift Tools/UpdateScreens.swift -o "$scratch/Probe"
cd "$scratch"
if [[ -n "$screens" ]]; then mkdir screens; fi
id="dev.dockpaper.probe.$(uuidgen)"
key="$(swift -e 'import CryptoKit; import Foundation; let k = Curve25519.Signing.PrivateKey(); try k.rawRepresentation.base64EncodedData().write(to:URL(fileURLWithPath:"seed")); print(k.publicKey.rawRepresentation.base64EncodedString())')"
for number in 1 2; do
    app="v$number/Probe.app/Contents"
    mkdir -p "$app"/{MacOS,Frameworks}
    cp Probe "$app/MacOS/"
    if [[ -n "$screens" ]]; then
        mkdir -p "$app/Resources"
        cp "$assets/"*.png "$app/Resources/"
    fi
    ditto sdk/Sparkle.framework "$app/Frameworks/Sparkle.framework"
    cat > "$app/Info.plist" <<PLIST
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleName</key><string>Probe</string>
<key>CFBundleExecutable</key><string>Probe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$number</string>
<key>CFBundleShortVersionString</key><string>$number.0.0</string>
<key>LSUIElement</key><true/>
<key>SUPublicEDKey</key><string>$key</string>
<key>SURequireSignedFeed</key><true/>
<key>SURequireFeedBundleIdentifier</key><true/>
<key>SUVerifyUpdateBeforeExtraction</key><true/>
<key>SUEnableAutomaticChecks</key><false/>
<key>SUAllowsAutomaticUpdates</key><false/>
</dict></plist>
PLIST
    codesign --force --sign - "v$number/Probe.app"
done
hdiutil create -quiet -srcfolder v2 -format UDZO -volname "Update Test" update.dmg
signature="$(sdk/bin/sign_update -f seed update.dmg)"
cat > appcast.xml <<XML
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel>
<title>Probe</title><sparkle:bundleIdentifier>$id</sparkle:bundleIdentifier>
<item><sparkle:version>2</sparkle:version><sparkle:shortVersionString>2.0.0</sparkle:shortVersionString>
<description sparkle:format="plain-text">支持在应用内下载更新
可在准备就绪后选择重启时间</description>
<sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
<enclosure url="https://github.com/lyqqqq66666/DockPaper/releases/download/v2.0.0/DockPaper-2.0.0-universal.dmg" type="application/octet-stream" $signature/>
</item></channel></rss>
XML
sdk/bin/sign_update -f seed appcast.xml
rm seed
mv update.dmg DockPaper-2.0.0-universal.dmg
v1/Probe.app/Contents/MacOS/Probe --later
[[ "$(plutil -extract CFBundleVersion raw v1/Probe.app/Contents/Info.plist)" == 1 ]]
echo 'Deferred update left version A intact'
rm DockPaper-2.0.0-universal.dmg
v1/Probe.app/Contents/MacOS/Probe
for ((i=0;i<60;i++)); do
    if [[ -f relaunched ]]; then
        codesign --verify --strict --deep v1/Probe.app
        [[ "$(plutil -extract CFBundleVersion raw v1/Probe.app/Contents/Info.plist)" == 2 ]]
        if [[ -n "$screens" ]]; then
            cp screens/*.png "$screens/"
        fi
        echo "Signed local A → B install, relaunch and signature check passed"
        exit 0
    fi
    sleep 1
done
echo 'Probe did not relaunch' >&2
exit 1
