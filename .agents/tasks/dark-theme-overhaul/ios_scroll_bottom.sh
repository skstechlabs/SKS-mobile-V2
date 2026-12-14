#!/bin/zsh
# Scrolls the Home page to its end - the Our Vision / Our Mission / Our Values
# block - and stops there. The end of the page is used as the parity reference
# position because it is self-normalising: however many drags it takes, the page
# clamps at the same offset, so every combination lands on the same pixels.
#
#   ios_scroll_bottom.sh [max-drags]
#
# Each iteration re-reads the screen and asks pickstart.py where the left margin
# is currently clear of nested-scrollable cards, because a drag started over the
# calendar or Daily Sadhana card never reaches the page's own scroll view.
set -euo pipefail

HERE=${0:A:h}
MAX=${1:-24}
TMP=$(mktemp -t iosscroll).png
LAST=""

for i in $(seq 1 $MAX); do
  "$HERE/ios_ui.sh" shot "$TMP" >/dev/null
  Y=$(python3 "$HERE/pickstart.py" "$TMP")
  # "Our Values" list is the last thing on the page; once its rows stop moving
  # between iterations the page is at its end.
  MARK=$("$HERE/ocr" "$TMP" | grep -iE 'Surrenderance|Acceptance & Forgiveness' | head -1 | cut -d' ' -f1 || true)
  if [[ -n "$MARK" && "$MARK" == "$LAST" ]]; then
    echo "settled after $((i - 1)) drags at $MARK"
    rm -f "$TMP"
    exit 0
  fi
  LAST="$MARK"
  "$HERE/ios_ui.sh" drag 8 "$Y" 8 150 14 >/dev/null
done
echo "did not settle in $MAX drags (last mark: $LAST)"
rm -f "$TMP"
