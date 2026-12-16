#!/bin/zsh
# iOS counterpart of watch_audio.sh: records the app's CoreAudio activity so a
# cue can be shown to have actually played, not merely to have been selected.
#
# The two cue mp3s are 2 ch / 48000 Hz and the silent keep-alive wav is
# 1 ch / 8000 Hz, so the "Created a new in process converter" lines in this
# stream separate cue playback from the keep-alive by sample rate, the same way
# the Android dumpsys trace separates them by piid.
#
#   ./ios_audio.sh /abs/out.txt
# Grep the output; never read it whole.
OUT=${1:?usage: ios_audio.sh /abs/out.txt}
exec xcrun simctl spawn 9F83A07B-6E8A-4E74-8A99-7F398C3C531F log stream \
  --style compact --timeout 0 \
  --predicate 'process == "Runner" AND subsystem == "com.apple.coreaudio"' \
  > "$OUT" 2>&1
