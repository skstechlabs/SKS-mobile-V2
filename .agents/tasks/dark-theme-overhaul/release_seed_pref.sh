#!/bin/zsh
# Puts the **release** APK on the emulator with a chosen in-app theme preference
# already stored, without modifying the release artefact itself.
#
# Why the detour: `flutter build apk --release` produces a non-debuggable APK, and
# this emulator runs a Google-Play system image (`ro.debuggable=0`, `adb root`
# refused), so `run-as` — the mechanism `set_theme_pref.sh` uses to write
# `flutter.theme_preference` — is unavailable once the release build is installed.
# The debug APK of the same branch is therefore re-signed with the **release**
# keystore (`apksigner sign --ks android/app/sks-release-key.jks`), which makes it
# an install-compatible sibling of `app-release.apk`: the data directory survives
# `adb install -r` in both directions. The preference is written while the
# debuggable sibling is installed, then the real release APK is laid over the top
# and the data (preference, selected language, notification-primer flag) is kept.
# Every screenshot is taken from the unmodified `app-release.apk`.
#
# `release-prefs-baseline.xml` is the SharedPreferences store captured from the
# debug session, so the release run starts past language selection instead of in
# first-run onboarding, matching the field report's "existing user" condition.
#
# Usage: ./release_seed_pref.sh <system|dark> [apk-dir]
set -euo pipefail

ADB=/opt/homebrew/bin/adb
PKG=com.spiritual.app
XML=/data/data/$PKG/shared_prefs/FlutterSharedPreferences.xml
PREF="${1:?usage: release_seed_pref.sh <system|dark|light> [apk-dir]}"
HERE="$(cd "$(dirname "$0")" && pwd)"
APKDIR="${2:-$HERE/../../../build/app/outputs/flutter-apk}"
TMP=$(mktemp -t themepref)

# 1. debuggable, release-signed sibling (data dir is preserved across this swap)
$ADB shell am force-stop $PKG
$ADB install -r /tmp/app-debug-relsigned.apk > /dev/null
$ADB shell am start -n $PKG/.MainActivity > /dev/null   # materialise the data dir
sleep 12
$ADB shell am force-stop $PKG
sleep 2

# 2. seed the preference store
python3 - "$HERE/release-prefs-baseline.xml" "$TMP" "$PREF" <<'PY'
import re
import sys

src, dst, pref = sys.argv[1], sys.argv[2], sys.argv[3]
with open(src, encoding='utf-8') as fh:
    xml = fh.read()
xml = re.sub(r'[ \t]*<string name="flutter\.theme_preference">[^<]*</string>\n', '', xml)
if pref != 'system':
    xml = xml.replace(
        '</map>',
        '    <string name="flutter.theme_preference">%s</string>\n</map>' % pref)
with open(dst, 'w', encoding='utf-8') as fh:
    fh.write(xml)
PY
$ADB shell "run-as $PKG sh -c 'cat > $XML'" < "$TMP"
rm -f "$TMP"
echo "--- stored preference ---"
$ADB shell "run-as $PKG grep -o 'theme_preference[^/]*' $XML" || echo '(none: default system)'

# 3. lay the real release APK over the top; data survives (same signer)
$ADB install -r "$APKDIR/app-release.apk" 2>&1 | tail -1
$ADB shell dumpsys package $PKG | grep -m1 -E 'flags=|pkgFlags=' || true
