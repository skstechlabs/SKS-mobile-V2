#!/bin/zsh
# Captures the ONE Home card the iOS walk never got into frame: "Our Vision".
#
#   ios_vision.sh <light|dark> <system|light|dark|unset> <combo-number>
#
# The walk's parity anchor is the clamped END of the Home page, where Vision has
# already scrolled off the top (only Mission and the Values rows are in frame).
# So this goes to that same anchor first — it is self-normalising — and then
# drags BACK up one screen at a time until the OCR'd screen contains both the
# "Our Vision" heading and the first words of its body, which is the frame the
# contrast measurement needs.
set -euo pipefail
HERE=${0:A:h}
OS=${1:?usage: ios_vision.sh <light|dark> <system|light|dark|unset> <n>}
PREF=${2:?}
N=${3:?}
OUT="$HERE/ios-combo-$N-home-vision-card.png"

"$HERE/ios_launch.sh" "$OS" "$PREF" "$HERE/ios-vision-$N-launch.png" 12
TMP=$(mktemp -t iosvision).png
for attempt in 1 2 3 4 5; do
  "$HERE/ios_ui.sh" shot "$TMP" >/dev/null
  "$HERE/ocr" "$TMP" | grep -qi 'Maybe later' || break
  "$HERE/ios_ui.sh" tap 199 778 2 >/dev/null
  sleep 2
done
"$HERE/ios_scroll_bottom.sh" 12 || true

# Back up the page until Vision's heading and body are both on screen.
for i in 1 2 3 4 5 6; do
  "$HERE/ios_ui.sh" shot "$TMP" >/dev/null
  if "$HERE/ocr" "$TMP" | grep -qi 'Our Vision'; then
    cp "$TMP" "$OUT"
    echo "captured Our Vision after $((i - 1)) reverse drags -> $OUT"
    rm -f "$TMP"
    exit 0
  fi
  Y=$(python3 "$HERE/pickstart.py" "$TMP")
  # Reverse of the forward drag: start near the top of the clear margin and
  # pull down, which scrolls the page back up.
  "$HERE/ios_ui.sh" drag 8 200 8 "$Y" 14 >/dev/null
done
echo "Our Vision never came into frame"
rm -f "$TMP"
exit 1
