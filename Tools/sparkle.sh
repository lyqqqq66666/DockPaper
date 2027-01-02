#!/bin/bash
# Pinned upstream distribution. Only the build machine ever downloads the SDK.
set -euo pipefail
version=2.11.2
digest=5bf1bedbee125ed4de7fa2499969976ba5bd8e2a5bd0c2e3a6ad8757178ac528
root="${DOCKPAPER_SPARKLE_CACHE:-$HOME/Library/Caches/dev.dockpaper.build}/$version"
mkdir -p "$root"
archive="$root/Sparkle.tar.xz"
if [[ ! -f "$archive" ]]; then
    temp="$(mktemp "$root/archive.XXXXXXXX")"
    trap 'rm -f "$temp"' EXIT
    curl --proto '=https' --proto-redir '=https' --fail --location --retry 2 --max-time 180 \
        "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz" -o "$temp"
    [[ "$(shasum -a 256 < "$temp" | cut -d ' ' -f 1)" == "$digest" ]] || exit 1
    mv "$temp" "$archive"
fi
if [[ "$(shasum -a 256 < "$archive" | cut -d ' ' -f 1)" != "$digest" ]]; then
    echo "Sparkle $version checksum mismatch: $archive" >&2
    exit 1
fi
mkdir -p "$1"
tar -xf "$archive" -C "$1"
