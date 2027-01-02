#!/usr/bin/env bash
# Exercise rejection paths only on disposable copies of the release build.
set -euo pipefail
cd "$(dirname "$0")/.."
verify=./Tools/check-compatibility.sh
"$verify" --verify DockPaper.app
scratch="$(mktemp -d /private/tmp/dockpaper-checks.XXXXXXXX)"
trap 'rm -rf "$scratch"' EXIT
app="$scratch/Test App.app"
ditto --norsrc --noextattr DockPaper.app "$app"
[[ -d "$app" && ! -L "$app" ]]
info="$app/Contents/Info.plist"
main="$app/Contents/MacOS/DockPaper"
saver="$app/Contents/Resources/SnowKitten.saver/Contents/MacOS/SnowKitten"

expect_rejected() {
  if "$verify" --verify "$app" >"$scratch/result" 2>&1 || ! grep -Fq "$1" "$scratch/result"; then
    cat "$scratch/result" >&2
    echo "未检测出预期错误：$1" >&2
    exit 1
  fi
}

cp "$info" "$scratch/original.plist"
plutil -replace LSMinimumSystemVersion -string 27.0 "$info"
expect_rejected 'LSMinimumSystemVersion=27.0'
cp "$scratch/original.plist" "$info"

for file in "$main" "$saver"; do
  cp "$file" "$scratch/original"
  lipo "$file" -thin arm64 -output "$scratch/thin"
  cp "$scratch/thin" "$file"
  expect_rejected '缺少 x86_64'
  cp "$scratch/original" "$file"
done

xcrun vtool -arch arm64 -set-build-version macos 15.0 26.0 -replace \
  -output "$scratch/changed" "$saver" 2>"$scratch/vtool.log" || { cat "$scratch/vtool.log" >&2; exit 1; }
cp "$scratch/changed" "$saver"
expect_rejected 'minos=15.0'
cp "$scratch/original" "$saver"
"$verify" --verify "$app"
echo 'signature test' > "$scratch/bad-license"
mv "$scratch/bad-license" "$app/Contents/Resources/LICENSE"
if "$verify" --verify "$app" >"$scratch/result" 2>&1; then
  echo '未检测到签名损坏' >&2
  exit 1
fi
echo '通过：检查器能识别错误的最低版本、缺少的架构和损坏的签名。'
