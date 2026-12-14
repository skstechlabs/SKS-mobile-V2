#!/bin/zsh
# Drives the booted iOS Simulator by posting real mouse events into the device view.
#
# simctl has no tap/swipe verb, so taps are synthesised with cliclick. The device
# view's frame is read from the Simulator window's accessibility tree (the AXGroup
# child whose aspect ratio matches the device), which gives the exact origin and
# scale needed to convert device points -> screen points. Every command activates
# Simulator first: the window's first click is swallowed as an activation click.
#
# Usage:
#   ./ios_ui.sh frame
#   ./ios_ui.sh tap X Y                     (device points, 402 x 874 on iPhone 17 Pro)
#   ./ios_ui.sh swipe X1 Y1 X2 Y2 [steps]
#   ./ios_ui.sh shot /abs/path.png
set -euo pipefail

CLICLICK=/opt/homebrew/bin/cliclick

activate() {
  osascript -e 'tell application "Simulator" to activate' >/dev/null
  sleep 0.6
}

# echoes "ox oy scale"
frame() {
  osascript <<'OSA'
tell application "System Events" to tell process "Simulator" to tell window 1
  set ps to position of every UI element
  set ss to size of every UI element
  set rs to role of every UI element
end tell
set out to ""
repeat with i from 1 to count of rs
  if item i of rs is "AXGroup" then
    set p to item i of ps
    set s to item i of ss
    set out to ("" & (item 1 of p) & " " & (item 2 of p) & " " & (item 1 of s) & " " & (item 2 of s))
  end if
end repeat
return out
OSA
}

geom() {
  # The accessibility query intermittently reports "window 1 invalid index"
  # while Simulator is coming to the front, so retry rather than mis-place a tap.
  local attempt f
  for attempt in 1 2 3 4 5; do
    activate
    f=(${(z)$(frame 2>/dev/null)})
    if [[ ${#f} -eq 4 && -n "${f[1]:-}" ]]; then
      OX=${f[1]}; OY=${f[2]}; W=${f[3]}; H=${f[4]}
      SCALE=$(python3 -c "print($W/402.0)")
      return 0
    fi
    sleep 1
  done
  echo 'ios_ui.sh: could not read the device view frame' >&2
  exit 1
}

to_screen() { # device points -> screen points
  python3 -c "print(int(round($OX + $1 * $SCALE)), int(round($OY + $2 * $SCALE)))"
}

case "${1:?usage: ios_ui.sh <frame|tap|swipe|shot>}" in
  frame)
    geom; echo "device view origin=($OX,$OY) size=${W}x${H} scale=$SCALE" ;;
  tap)
    geom
    local_pt=($(to_screen "$2" "$3"))
    $CLICLICK c:${local_pt[1]},${local_pt[2]}
    sleep "${4:-1.5}" ;;
  swipe)
    geom
    a=($(to_screen "$2" "$3")); b=($(to_screen "$4" "$5"))
    steps=${6:-12}
    $CLICLICK dd:${a[1]},${a[2]}
    for i in $(seq 1 $steps); do
      x=$(python3 -c "print(int(${a[1]} + (${b[1]}-${a[1]})*$i/$steps))")
      y=$(python3 -c "print(int(${a[2]} + (${b[2]}-${a[2]})*$i/$steps))")
      $CLICLICK -w 10 m:$x,$y
    done
    $CLICLICK du:${b[1]},${b[2]}
    sleep 1.2 ;;
  drag)
    # Slow drag: the pointer dwells at the destination before release so the
    # scrollable settles where it was dragged instead of flinging, which is what
    # makes the parity scroll position repeatable across runs.
    geom
    a=($(to_screen "$2" "$3")); b=($(to_screen "$4" "$5"))
    steps=${6:-20}
    $CLICLICK dd:${a[1]},${a[2]}
    for i in $(seq 1 $steps); do
      x=$(python3 -c "print(int(${a[1]} + (${b[1]}-${a[1]})*$i/$steps))")
      y=$(python3 -c "print(int(${a[2]} + (${b[2]}-${a[2]})*$i/$steps))")
      $CLICLICK -w 30 m:$x,$y
    done
    $CLICLICK -w 250 m:${b[1]},${b[2]}
    $CLICLICK du:${b[1]},${b[2]}
    sleep 1.0 ;;
  shot)
    xcrun simctl io booted screenshot --type=png "$2" 2>/dev/null
    echo "wrote $2" ;;
esac
