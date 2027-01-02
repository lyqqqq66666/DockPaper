#!/usr/bin/env bash
# Check the current working tree with the real packaging script, including uncommitted changes.
set -euo pipefail

fail() {
  printf '兼容性检查失败：%s\n' "$*" >&2
  exit 1
}

check_binary() {
  local file="$1" expected="$2" archs arch version
  shift 2
  archs="$(lipo -archs "$file")"
  printf '  %s  [%s]\n' "${file##*/}" "$archs"
  for arch in "$@"; do
    case " $archs " in
      *" $arch "*) ;;
      *) fail "$file 缺少 $arch" ;;
    esac
    version="$(xcrun vtool -arch "$arch" -show-build "$file" |
      awk '$1 == "platform" { platform=$2 } $1 == "minos" && platform == "MACOS" { print $2 }')"
    [[ "$version" == "$expected" ]] || fail "$file ($arch) minos=${version:-未知}，期望 $expected"
  done
  [[ "$(wc -w <<< "$archs" | tr -d ' ')" == "$#" ]] || fail "$file 有额外架构：$archs"
}

check_bundle() {
  local app="$1" expected="$2" saver declared
  shift 2
  saver="$app/Contents/Resources/SnowKitten.saver"
  declared="$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")"
  [[ "$declared" == "$expected" ]] || fail "LSMinimumSystemVersion=${declared}，期望 $expected"
  check_binary "$app/Contents/MacOS/DockPaper" "$expected" "$@"
  check_binary "$saver/Contents/MacOS/SnowKitten" "$expected" "$@"
  local framework="$app/Contents/Frameworks/Sparkle.framework" executable arch
  for executable in "$framework/Sparkle" "$framework/Autoupdate" "$framework/Updater.app/Contents/MacOS/Updater"; do
    for arch in "$@"; do
      lipo -verify_arch "$arch" "$executable" || fail "Sparkle 缺少 $arch"
    done
  done
  codesign --verify --deep --strict --all-architectures "$framework"
  codesign --verify --strict --all-architectures "$saver"
  codesign --verify --deep --strict --all-architectures "$app"
  printf '  通过：最低版本 %s，App 与屏保的架构、签名均符合预期。\n' "$expected"
}

if [[ $# -eq 2 && "$1" == --verify ]]; then
  check_bundle "$2" 26.0 arm64 x86_64
  exit 0
elif [[ $# -ne 0 ]]; then
  echo "用法：$0 [--verify DockPaper.app]" >&2
  exit 2
fi

cd "$(dirname "$0")/.."
printf '本机 macOS %s (%s)，SDK %s\n' "$(sw_vers -productVersion)" "$(uname -m)" "$(xcrun --sdk macosx --show-sdk-version)"
# Use a local temp directory even when the checkout is inside iCloud Drive.
scratch="$(mktemp -d /private/tmp/dockpaper-compat.XXXXXXXX)"
trap 'rm -rf "$scratch"' EXIT
cp -R build.sh LICENSE Sources Wallpaper Saver assets "$scratch/"
mkdir "$scratch/Tools"
cp Tools/sparkle.sh "$scratch/Tools/"
cd "$scratch"
unset MIN_MACOS MACOSX_DEPLOYMENT_TARGET

echo '1/4  默认构建，检查发布基线'
./build.sh
check_bundle DockPaper.app 26.0 arm64

echo '2/4  正式通用构建，检查 Apple Silicon 和 Intel'
./build.sh --universal
check_bundle DockPaper.app 26.0 arm64 x86_64

echo '3/4  旧系统试编译，检查 API 可用性保护'
MIN_MACOS=15.0 ./build.sh --universal
check_bundle DockPaper.app 15.0 arm64 x86_64

echo '4/4  macOS 27 目标，仅检查 Apple Silicon'
MIN_MACOS=27.0 ./build.sh
check_bundle DockPaper.app 27.0 arm64
echo '编译与签名检查完成。未运行各系统的真机测试，未改变正式最低版本。'
