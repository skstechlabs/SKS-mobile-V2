#!/bin/zsh
# Cold-starts the installed **release** APK and walks guest Home down the
# "Our Vision / Our Mission / Our Values" block, capturing a ladder of frames.
#
# Same entry walk as `goto_home_vision.sh` (OneSignal "Maybe later", login
# "Skip for now", notification primer "Skip for Now"; each tap is harmless if
# that screen is absent) and the same radios-off cold start as
# `capture_combo.sh`, for the reason documented there: a cached Google
# credential otherwise restores silently and parks the app on the Create Profile
# gate, which this run must not satisfy with invented personal data. Radios come
# back on before the Home-top capture so the network-fed daily quote can load.
#
# Writes <prefix>-home-top.png plus <prefix>-ladder-01..10.png, one per swipe,
# so the Vision / Mission / Values panels can be located without guessing a
# scroll depth.
#
# IMPORTANT, and the reason the committed captures were taken step by step
# rather than by one run of this script: the release build dies on the first
# launch after `am force-stop` (see "Defect found on the release build" in
# runtime-verification.md). When that happens the app is not in front, the taps
# below land on the launcher, and the frames are of whatever the launcher
# opened. Always confirm
#   adb shell dumpsys activity activities | grep topResumedActivity
# reads `com.spiritual.app/.MainActivity` after the launch and before trusting
# any frame; re-issue `am start` if it does not.
#
# Usage: ./release_walk.sh <screenshot-prefix>
set -euo pipefail

ADB=/opt/homebrew/bin/adb
PKG=com.spiritual.app
OUT="${1:?usage: release_walk.sh <screenshot-prefix>}"

$ADB shell svc wifi disable
$ADB shell svc data disable
$ADB shell am force-stop $PKG
sleep 2
$ADB shell am start -n $PKG/.MainActivity > /dev/null
sleep 22

$ADB shell input tap 540 2196   # OneSignal "Maybe later"
sleep 5
$ADB shell input tap 540 2284   # login "Skip for now"
sleep 8
$ADB shell input tap 540 2212   # notification primer "Skip for Now"
sleep 6

$ADB shell svc wifi enable
$ADB shell svc data enable
sleep 18

$ADB exec-out screencap -p > "$OUT-home-top.png"

for i in 01 02 03 04 05 06 07 08 09 10; do
  $ADB shell input swipe 540 1800 540 600 300
  sleep 2
  $ADB exec-out screencap -p > "$OUT-ladder-$i.png"
done
