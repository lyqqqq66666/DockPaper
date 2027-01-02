#!/bin/bash
# Run the same isolated renderer workload against a source checkout or a saved tree.
set -euo pipefail
cd "$(dirname "$0")/.."
src="${1:-.}"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/dockpaper-energy.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
name="PaperProbe$$"
echo "model=$(sysctl -n hw.model) os=$(sw_vers -productVersion)"
app="$tmp/$name.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
mkdir -p "$app/Resources/Wallpaper"
cp "$src/Wallpaper/"*.png "$src/Wallpaper/index.html" "$app/Resources/Wallpaper/"
if [[ -d "$src/assets" ]]; then cp "$src/assets/"*.png "$app/Resources/"; fi
cat > "$app/Info.plist" <<PLIST
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleIdentifier</key><string>dev.dockpaper.probe.$name</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
files=()
for f in "$src"/Sources/*.swift; do
  if [[ "$f" != */main.swift ]]; then files+=("$f"); fi
done
if grep -q 'func wallpaperFPS' "$src/Sources/PowerMonitor.swift"; then
  files+=("-DADAPTIVE_WALLPAPER")
fi
if [[ "${PLAYER_CASES:-0}" == 1 ]]; then
  files+=("-DPLAYER_CASES")
fi
swiftc -swift-version 6 -O -whole-module-optimization -warnings-as-errors "${files[@]}" Tools/EnergyProbe.swift -o "$app/MacOS/$name"
"$app/MacOS/$name"
