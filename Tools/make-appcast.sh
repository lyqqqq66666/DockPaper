#!/bin/bash
# Default to notarized images. The explicit free distribution path still
# verifies the ad-hoc signatures, universal slices, feed and EdDSA signature.
set -euo pipefail
mode=notarized
if [[ "${1:-}" == --ad-hoc ]]; then
  mode=adhoc
  shift
fi
if [[ $# -ne 3 ]]; then
  echo 'Usage: Tools/make-appcast.sh [--ad-hoc] path/to/DockPaper-...-universal.dmg notes.txt output-directory' >&2
  exit 1
fi
root="$(cd "$(dirname "$0")/.." && pwd)"
dmg="$1"
notes="$2"
output="$3"
[[ -s "$dmg" && -s "$notes" ]]
temp="$(mktemp -d /private/tmp/dp-feed.XXXXXXXX)"
mount="$temp/mounted"
cleanup() {
  if [[ -d "$mount" ]]; then
    hdiutil detach -quiet "$mount" || { echo 'Could not unmount image; retained staging directory.' >&2; return; }
  fi
  rm -rf "$temp"
}
trap cleanup EXIT
"$root/Tools/sparkle.sh" "$temp/sdk"
swiftc -swift-version 6 "$root/Sources/UpdatePackage.swift" "$root/Tools/VerifyRelease.swift" -o "$temp/verify"
codesign --verify --strict "$dmg"
if [[ "$mode" == notarized ]]; then
  xcrun stapler validate "$dmg"
else
  codesign -dv "$dmg" 2>&1 | grep -qx 'Signature=adhoc'
  echo "Ad-hoc distribution: no Developer ID or Apple notarization. macOS may block first launch." >&2
fi
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$dmg" >/dev/null
app="$mount/DockPaper.app"
"$root/Tools/check-compatibility.sh" --verify "$app"
if [[ "$mode" == notarized ]]; then
  spctl --assess --type execute "$app"
else
  codesign -dv "$app" 2>&1 | grep -qx 'Signature=adhoc'
fi
plist="$app/Contents/Info.plist"
version="$(plutil -extract CFBundleShortVersionString raw "$plist")"
build="$(plutil -extract CFBundleVersion raw "$plist")"
public="$(plutil -extract SUPublicEDKey raw "$plist")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$build" =~ ^[1-9][0-9]*$ ]]
[[ "$(basename "$dmg")" == "DockPaper-$version-universal.dmg" ]]
[[ "$(plutil -extract CFBundleIdentifier raw "$plist")" == dev.dockpaper.app ]]
sign=("$temp/sdk/bin/sign_update" --account dev.dockpaper.updates)
if [[ -n "${DOCKPAPER_SPARKLE_KEY_FILE:-}" ]]; then
  sign=("$temp/sdk/bin/sign_update" --ed-key-file "$DOCKPAPER_SPARKLE_KEY_FILE")
fi
archive="$("${sign[@]}" "$dmg")"
summary="$(head -n 3 "$notes" | sed 's/\&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')"
cat > "$temp/appcast.xml" <<XML
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
<channel><title>DockPaper</title><sparkle:bundleIdentifier>dev.dockpaper.app</sparkle:bundleIdentifier>
<item><title>DockPaper $version</title>
<sparkle:version>$build</sparkle:version>
<sparkle:shortVersionString>$version</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
<description sparkle:format="plain-text">$summary</description>
<enclosure url="https://github.com/lyqqqq66666/DockPaper/releases/download/v$version/DockPaper-$version-universal.dmg" type="application/octet-stream" $archive/>
</item></channel></rss>
XML
"${sign[@]}" "$temp/appcast.xml"
"$temp/verify" "$temp/appcast.xml" "$dmg" "$public" dev.dockpaper.app "$build"
mkdir -p "$output"
(cd "$(dirname "$dmg")" && shasum -a 256 "$(basename "$dmg")") > "$output/SHA256SUMS.txt"
cp "$temp/appcast.xml" "$output/appcast.xml"
echo "Local appcast ready for $version ($build)"
