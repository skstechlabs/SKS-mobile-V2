#!/bin/zsh
# One combination of the iOS dark-theme walk: cold-start in a known state, clear
# the notification prompt, and capture Home at the top and at the parity scroll
# position (Our Vision / Our Mission / Our Values).
#
#   ios_walk.sh <light|dark> <system|light|dark|unset> <combo-number> [drags]
#
# The parity position is the END of the Home page (see ios_scroll_bottom.sh):
# the page clamps there, so every combination lands on the same offset without
# depending on how many drags it took to get there.
set -euo pipefail

HERE=${0:A:h}
OS=${1:?usage: ios_walk.sh <light|dark> <system|light|dark|unset> <n> [drags]}
PREF=${2:?}
N=${3:?}
DRAGS=${4:-8}

"$HERE/ios_launch.sh" "$OS" "$PREF" "$HERE/ios-combo-$N-launch.png" 12
# "Maybe later" on the notification-permission prompt shown on every cold start.
# Retried until the prompt is actually gone: it can appear a second or two after
# the first frame, so a single blind tap sometimes lands before it is there.
TMP=$(mktemp -t ioswalk).png
for attempt in 1 2 3 4 5; do
  "$HERE/ios_ui.sh" shot "$TMP" >/dev/null
  "$HERE/ocr" "$TMP" | grep -qi 'Maybe later' || break
  "$HERE/ios_ui.sh" tap 199 778 2 >/dev/null
  sleep 2
done
rm -f "$TMP"
"$HERE/ios_ui.sh" shot "$HERE/ios-combo-$N-home-top.png" >/dev/null
"$HERE/ios_scroll_bottom.sh" "$DRAGS"
sleep 1
"$HERE/ios_ui.sh" shot "$HERE/ios-combo-$N-home-vision.png" >/dev/null
echo "--- combo $N ($OS OS, $PREF pref) ---"
python3 "$HERE/compare.py" stats "$HERE/ios-combo-$N-home-top.png" \
  "$HERE/ios-combo-$N-home-vision.png"
"$HERE/ocr" "$HERE/ios-combo-$N-home-vision.png" | grep -iE 'our (vision|mission|values)|surrender|practice|service|gratitude' || true
