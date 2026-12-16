#!/bin/zsh
# Taps a target and checks the screen actually reacted, retrying at small
# vertical offsets.
#
# cliclick delivers the press at the point ios_ui.sh computes, but the
# Simulator's own scaling means a tap can land a few tens of device pixels off
# the requested row, which is enough to miss a dialog button. Rather than
# calibrate that offset once and trust it, this taps, screenshots, and
# compares: the first offset that changes the screen wins.
#
#   ./tap_until.sh PX PY [settle]   -> prints the offset that landed, or MISS
set -euo pipefail
HERE=${0:A:h}
PX=${1:?px} PY=${2:?py} SETTLE=${3:-2}
before=$(mktemp -t tapb).png
after=$(mktemp -t tapa).png
xcrun simctl io booted screenshot "$before" >/dev/null 2>&1
for dy in 0 -60 60 -120 120; do
  "$HERE/ios_ui.sh" tap $PX $((PY + dy)) $SETTLE >/dev/null
  xcrun simctl io booted screenshot "$after" >/dev/null 2>&1
  d=$("$HERE/diff.py" "$before" "$after" | head -1 | awk '{print $2}')
  if (( $(echo "$d > 1.0" | bc -l) )); then
    echo "landed dy=$dy diff=$d"
    exit 0
  fi
done
echo "MISS at ($PX,$PY)"
exit 1
