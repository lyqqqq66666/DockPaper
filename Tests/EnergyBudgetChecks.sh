#!/bin/bash
# Synthetic values exercise the checker only. They are not performance samples.
set -euo pipefail
cd "$(dirname "$0")/.."

fixture() {
  echo "model=$1 os=27.3.1"
  echo "screen=(1512.0, 982.0) @2.0x 外接电源 seconds=8"
  echo "thermal=0 fps=24 displays=1"
  for trial in 1 2 3; do
    echo "paused 0.1 25 0 4"
    echo "dock 3 150 0 4"
    echo "wall 10 400 23 4"
    if [[ "$trial" == 1 ]]; then
      echo "both 80 810 23 4"
    else
      echo "both $2 $3 23 4"
    fi
    echo "full 19 510 23 4"
  done
}

check() {
  local expected="$1" actual=0
  awk -f Tools/check-energy.awk >/dev/null || actual=$?
  [[ "$actual" == "$expected" ]] || { echo "Budget check returned $actual, expected $expected" >&2; return 1; }
}

fixture Mac17,9 12 510 | check 0
fixture Mac17,9 80 510 | check 1
fixture Mac17,9 12 810 | check 1
fixture unknown 12 510 | check 2
fixture Mac17,9 12 510 | sed '$d' | check 2
fixture Mac17,9 12 510 | sed 's/^wall 10 400 23/wall 10 400 0/' | check 2
echo "Budget medians, overages, stalled animation and unmatched samples passed."
