#!/bin/zsh
# Sets the in-app theme preference on the booted Android emulator by writing the
# real SharedPreferences store the app reads (`flutter.theme_preference`, see
# ThemeManager.preferenceStorageKey), then cold-starts the app.
#
# Used because Profile -> Appearance is only reachable from a signed-in session
# (profile_screen.dart:165 renders LoginGate when `_user == null`) and sign-in
# needs an SMS OTP this environment cannot receive. The preference *effect* is
# still observed on the running app; the settings screen itself is not.
#
# Usage: ./set_theme_pref.sh <system|light|dark>
set -euo pipefail

ADB=/opt/homebrew/bin/adb
PKG=com.spiritual.app
XML=/data/data/$PKG/shared_prefs/FlutterSharedPreferences.xml
PREF="${1:?usage: set_theme_pref.sh <system|light|dark>}"
TMP=$(mktemp -t themepref)

$ADB shell am force-stop $PKG
sleep 2

$ADB shell "run-as $PKG cat $XML" > "$TMP"

python3 - "$TMP" "$PREF" <<'PY'
import re
import sys

path, pref = sys.argv[1], sys.argv[2]
with open(path, encoding='utf-8') as fh:
    xml = fh.read()
entry = '    <string name="flutter.theme_preference">%s</string>\n' % pref
xml = re.sub(r'[ \t]*<string name="flutter\.theme_preference">[^<]*</string>\n', '', xml)
if pref != 'unset':
    xml = xml.replace('</map>', entry + '</map>')
with open(path, 'w', encoding='utf-8') as fh:
    fh.write(xml)
PY

$ADB shell "run-as $PKG sh -c 'cat > $XML'" < "$TMP"
rm -f "$TMP"

echo "--- stored preference ---"
$ADB shell "run-as $PKG grep -o 'theme_preference[^/]*' $XML" || echo '(none: default system)'

$ADB shell am start -n $PKG/.MainActivity > /dev/null
