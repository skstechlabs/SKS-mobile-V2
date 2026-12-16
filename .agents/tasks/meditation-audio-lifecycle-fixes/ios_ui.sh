#!/bin/zsh
# iOS simulator UI driver for the meditation verification.
#
# The simulator has no `input tap`, and `idb` is not installed on this machine, so
# taps are synthesised as real mouse clicks into the Simulator window with `cliclick`.
# Coordinates are given in *screenshot pixels* (1206 x 2622 for this iPhone 17 Pro),
# exactly like and_ui.sh takes Android screen pixels, so a point read off a
# `simctl io screenshot` can be tapped straight back. The script maps pixel -> macOS
# screen point itself by reading the Simulator window's live position and size from
# System Events, because the window is movable and slightly scaled (403 x 867 points
# for a 1206 x 2622 pixel screen).
#
# Usage:
#   ./ios_ui.sh tap PX PY [settle]
#   ./ios_ui.sh swipe PX1 PY1 PX2 PY2      drag, for scrolling a list
#   ./ios_ui.sh text "what to type"
#   ./ios_ui.sh shot /abs/path.png
#   ./ios_ui.sh lock                       Hardware > Lock (cmd-L) — screen off
#   ./ios_ui.sh home                       Hardware > Home (shift-cmd-H)
#   ./ios_ui.sh stamp                      host wall clock, for the lock-screen timing
set -euo pipefail
SIM=${SIM:-booted}

win_geom() {
  osascript -e 'tell application "System Events" to tell process "Simulator" to get {position, size} of window 1'
}

to_screen() {  # px py -> "x y"
  local g
  g=$(win_geom)
  python3 - "$1" "$2" "$g" <<'PY'
import sys
px, py = float(sys.argv[1]), float(sys.argv[2])
wx, wy, ww, wh = [float(v) for v in sys.argv[3].split(', ')]
print(int(round(wx + px * ww / 1206.0)), int(round(wy + py * wh / 2622.0)))
PY
}

activate() { osascript -e 'tell application "Simulator" to activate'; sleep 0.4; }

case "${1:?usage: ios_ui.sh <tap|swipe|text|shot|lock|home|stamp>}" in
  tap)
    # Move → settle → press → hold → release. A bare `cliclick c:` posts the
    # down and up in the same instant and the Simulator drops it: nothing in the
    # Flutter app ever saw those clicks. The hold is what makes it a real tap.
    activate
    P=$(to_screen "$2" "$3" | tr ' ' ',')
    cliclick m:$P w:400 c:$P
    sleep "${4:-1.5}" ;;
  swipe)
    activate
    cliclick m:$(to_screen "$2" "$3" | tr ' ' ',') dd:$(to_screen "$2" "$3" | tr ' ' ',') \
             m:$(to_screen "$4" "$5" | tr ' ' ',') du:$(to_screen "$4" "$5" | tr ' ' ',')
    sleep "${6:-1.5}" ;;
  text)
    activate
    cliclick -w 20 t:"$2"
    sleep 1 ;;
  shot)
    xcrun simctl io "$SIM" screenshot "$2" >/dev/null 2>&1
    echo "wrote $2" ;;
  lock)
    activate
    cliclick kd:cmd t:l ku:cmd
    sleep 1 ;;
  home)
    activate
    cliclick kd:cmd,shift t:h ku:cmd,shift
    sleep 1 ;;
  stamp)
    date +%s ;;
esac
