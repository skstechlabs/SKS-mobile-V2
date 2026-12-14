#!/bin/zsh
# Cold-starts the Android app with a given in-app theme preference and captures
# the Home "Our Mission / Our Values" parity position.
#
# Radios are switched off across the cold start and back on afterwards. That is
# not a theme concern: a cached Google credential on this emulator otherwise
# restores silently and parks the app on the "Create Profile" gate, which has no
# skip and which this run must not satisfy with invented personal data. With the
# radios down the restore cannot resolve, the login screen appears, and
# "Skip for now" reaches the guest Home the field report describes.
#
# The parity screenshot is taken 8 swipes down, where the visible content is all
# local (translated vision/mission/values text plus bundled icons) and therefore
# identical regardless of what the network returned.
#
# Usage: ./capture_combo.sh <system|light|dark> <screenshot-prefix>
set -euo pipefail

ADB=/opt/homebrew/bin/adb
PKG=com.spiritual.app
PREF="${1:?usage: capture_combo.sh <system|light|dark> <prefix>}"
OUT="${2:?usage: capture_combo.sh <system|light|dark> <prefix>}"
HERE="$(cd "$(dirname "$0")" && pwd)"

$ADB shell svc wifi disable
$ADB shell svc data disable

"$HERE/set_theme_pref.sh" "$PREF"
sleep 24

$ADB shell input tap 540 2284   # login "Skip for now"
sleep 8
$ADB shell input tap 540 2212   # notification primer "Skip for Now"
sleep 8

$ADB shell svc wifi enable
$ADB shell svc data enable
sleep 18

$ADB exec-out screencap -p > "$OUT-home-top.png"

for _ in 1 2 3 4 5 6 7 8; do
  $ADB shell input swipe 540 1800 540 600 300
  sleep 1
done
sleep 5
$ADB exec-out screencap -p > "$OUT-home-vision.png"

python3 "$HERE/compare.py" stats "$OUT-home-top.png" "$OUT-home-vision.png"
