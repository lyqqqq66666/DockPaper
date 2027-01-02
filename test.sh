#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/dockpaper-tests.XXXXXXXX")"
trap 'rm -rf "$scratch"' EXIT
bash Tests/EnergyBudgetChecks.sh
sources=()
for f in Sources/*.swift; do
  if [[ "$f" != "Sources/main.swift" ]]; then sources+=("$f"); fi
done
for test in Tests/*.swift; do
  case "$test" in
    *UpdateChecks.swift) files=(Sources/UpdatePackage.swift) ;;
    *TheaterChecks.swift) files=(Sources/DockTheaterController.swift) ;;
    *WinterSnowTests.swift) files=(Sources/GroundSnow.swift Sources/SnowPhysics.swift) ;;
    *) files=("${sources[@]}") ;;
  esac
  swiftc -swift-version 6 -D PANEL_TEST -warnings-as-errors "${files[@]}" "$test" -o "$scratch/check"
  "$scratch/check"
done
