#!/bin/zsh
# Cold-starts the app on the booted simulator in a known state and reports what
# the first settled frame looks like.
#
#   ios_launch.sh <light|dark> <system|light|dark|unset> <out.png>
#
# The OS appearance is set with `simctl ui`, the in-app preference is written
# straight into the app's own NSUserDefaults store (the key
# `ThemeManager.preferenceStorageKey`, which shared_preferences stores as
# `flutter.theme_preference`), and the app is terminated and launched again so
# the value is read on the pre-runApp path. Writing the store is how the
# preference is set because Profile > Appearance needs a signed-in session.
set -euo pipefail

HERE=${0:A:h}
APP=com.spiritual.app
APPEARANCE=${1:?usage: ios_launch.sh <light|dark> <system|light|dark|unset> <out.png>}
PREF=${2:?}
OUT=${3:?}

xcrun simctl terminate booted $APP >/dev/null 2>&1 || true
sleep 1

PLIST="$(xcrun simctl get_app_container booted $APP data)/Library/Preferences/$APP.plist"
if [[ "$PREF" == "unset" || "$PREF" == "system-default" ]]; then
  /usr/libexec/PlistBuddy -c "Delete :flutter.theme_preference" "$PLIST" 2>/dev/null || true
else
  /usr/libexec/PlistBuddy -c "Delete :flutter.theme_preference" "$PLIST" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :flutter.theme_preference string $PREF" "$PLIST"
fi
# cfprefsd caches the file; kill it so the app reads what was just written.
xcrun simctl spawn booted killall -9 cfprefsd 2>/dev/null || true
sleep 1

xcrun simctl ui booted appearance "$APPEARANCE" >/dev/null
sleep 1
xcrun simctl launch booted $APP >/dev/null
sleep "${4:-9}"

xcrun simctl io booted screenshot --type=png "$OUT" 2>/dev/null
echo "appearance=$APPEARANCE pref=$PREF -> $OUT"
