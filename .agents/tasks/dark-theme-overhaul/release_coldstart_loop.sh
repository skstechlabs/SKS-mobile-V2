#!/bin/zsh
# Re-runs the controlled loop that exposed the release-only startup crash
# ("Defect found on the release build" in runtime-verification.md):
#   force-stop -> start -> wait -> is MainActivity actually in front?
# and counts ScheduledNotificationBootReceiver / TypeToken crashes in logcat
# for each iteration. Then exercises the receiver directly, which is the code
# path the crash came from (BOOT_COMPLETED / MY_PACKAGE_REPLACED).
#
# Usage: ./release_coldstart_loop.sh <iterations>
set -euo pipefail

ADB=/opt/homebrew/bin/adb
PKG=com.spiritual.app
N="${1:-4}"

for i in $(seq 1 $N); do
  $ADB logcat -c
  $ADB shell am force-stop $PKG
  sleep 2
  $ADB shell am start -n $PKG/.MainActivity > /dev/null
  sleep 12
  TOP=$($ADB shell dumpsys activity activities | grep -m1 topResumedActivity || true)
  CRASH=$($ADB logcat -d | grep -c -E "FATAL EXCEPTION|TypeToken must be created|ScheduledNotificationBootReceiver" || true)
  echo "iteration $i: top=[${TOP##*topResumedActivity=}] crash_lines=$CRASH"
done

echo "--- direct receiver broadcast (BOOT_COMPLETED) ---"
$ADB logcat -c
$ADB shell am broadcast -a android.intent.action.BOOT_COMPLETED \
  -n $PKG/com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver
sleep 5
echo "crash_lines=$($ADB logcat -d | grep -c -E "FATAL EXCEPTION|TypeToken must be created|Unable to start receiver" || true)"
$ADB logcat -d | grep -E "TypeToken|Unable to start receiver|FATAL" || echo "(no TypeToken / receiver failure in logcat)"
