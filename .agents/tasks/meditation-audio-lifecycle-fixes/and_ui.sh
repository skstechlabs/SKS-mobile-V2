#!/bin/zsh
# Android emulator UI driver for the meditation verification.
#
# Coordinates are screen pixels (1080 x 2424 on this AVD), which is what both
# `input tap` and `screencap` use, so a point read off a screenshot can be tapped
# straight back. Always goes through adb.sh — see the note in that file about the
# two mismatched adb binaries on this machine.
#
# Usage:
#   ./and_ui.sh tap X Y [settle]
#   ./and_ui.sh key <keycode>              e.g. 4 = BACK, 26 = POWER, 82 = MENU
#   ./and_ui.sh shot /abs/path.png
#   ./and_ui.sh stamp                      device wall clock, for the lock-screen timing
set -euo pipefail
HERE=${0:a:h}
ADB="$HERE/adb.sh"

case "${1:?usage: and_ui.sh <tap|key|shot|stamp>}" in
  tap)
    "$ADB" shell input tap "$2" "$3"
    sleep "${4:-1.5}" ;;
  key)
    "$ADB" shell input keyevent "$2"
    sleep "${3:-1.5}" ;;
  shot)
    "$ADB" exec-out screencap -p > "$2"
    echo "wrote $2" ;;
  stamp)
    "$ADB" shell date +%s.%N ;;
esac
