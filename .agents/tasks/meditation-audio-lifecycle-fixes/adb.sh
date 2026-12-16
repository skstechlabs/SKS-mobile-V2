#!/bin/zsh
# Pin adb to the Android SDK copy.
#
# This machine has two adb binaries on PATH-adjacent paths: /opt/homebrew/bin/adb
# (1.0.41 / 37.0.0-14910828) and the SDK's platform-tools copy
# (1.0.41 / 36.0.2-14143358). They disagree on protocol version, so whichever one
# runs second kills the other's fork-server and restarts its own. `flutter` uses the
# SDK copy, so a bare `adb` from the shell (homebrew) tears down the server mid-install
# and leaves `adb shell` invocations hung forever. Every adb call in this verification
# goes through here.
exec /Users/srinath/Library/Android/sdk/platform-tools/adb "$@"
