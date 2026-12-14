#!/bin/zsh
# Drives the freshly cold-started app from its first screen to the Home
# "Our Mission / Our Values" scroll position used as the parity reference,
# then writes two screenshots: <prefix>-home-top.png and <prefix>-home-vision.png.
#
# Taps, in order: the OneSignal in-app message's "Maybe later", the login
# screen's "Skip for now", the notification primer's "Skip for Now". Each tap
# is harmless if that screen is absent (the coordinate lands on empty canvas
# on Home). Scroll is a fixed 8 x swipe so the position is reproducible.
#
# Usage: ./goto_home_vision.sh <screenshot-prefix>
set -euo pipefail

ADB=/opt/homebrew/bin/adb
OUT="${1:?usage: goto_home_vision.sh <screenshot-prefix>}"

$ADB shell input tap 540 2196   # OneSignal "Maybe later"
sleep 6
$ADB shell input tap 540 2284   # login "Skip for now"
sleep 10
$ADB shell input tap 540 2212   # notification primer "Skip for Now"
sleep 14

$ADB exec-out screencap -p > "$OUT-home-top.png"

for _ in 1 2 3 4 5 6 7 8; do
  $ADB shell input swipe 540 1800 540 600 300
  sleep 1
done
sleep 5
$ADB exec-out screencap -p > "$OUT-home-vision.png"

python3 "$(dirname "$0")/compare.py" stats "$OUT-home-top.png" "$OUT-home-vision.png"
