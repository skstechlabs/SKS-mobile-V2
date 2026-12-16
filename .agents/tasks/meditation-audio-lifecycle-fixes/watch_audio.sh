#!/bin/zsh
# Samples AudioFlinger's view of the app's players, so a cue can be identified by
# what it actually sounds like to the OS rather than by a debugPrint.
#
# The three meditation players are distinguishable in `dumpsys audio`:
#   48000 Hz, channelMask 0x3 (stereo) -> a spoken cue (all four MP3s are 48 kHz stereo)
#   8000  Hz, channelMask 0x1 (mono)   -> the silent keep-alive (silence_10s.wav)
# and an idle player reports sampleRate=0. So the length of a contiguous run of
# "started @ 48000" is the cue's real playback duration, which is the fingerprint
# that tells the English end cue (2.1 s) from the Telugu one (8.9 s).
#
# Usage: ./watch_audio.sh <out.tsv> <seconds> [interval]
# Columns: epoch  t_rel  piid  state  sampleRate  channelMask  focus
set -euo pipefail
HERE=${0:a:h}
ADB="$HERE/adb.sh"
OUT=${1:?out file}
SECS=${2:?seconds}
IVL=${3:-1}

PID=$("$ADB" shell pidof com.spiritual.app | tr -d '\r\n')
T0=$(python3 -c 'import time;print(time.time())')
printf '# pid=%s t0=%s\n' "$PID" "$T0" > "$OUT"
printf 'epoch\tt_rel\tpiid\tstate\tsampleRate\tchannelMask\tfocus\n' >> "$OUT"

END=$(python3 -c "print($T0 + $SECS)")
while (( $(python3 -c "print(1 if $(python3 -c 'import time;print(time.time())') < $END else 0)") )); do
  NOW=$(python3 -c 'import time;print(time.time())')
  REL=$(python3 -c "print(round($NOW - $T0, 1))")
  DUMP=$("$ADB" shell dumpsys audio 2>/dev/null)
  FOCUS=$(print -r -- "$DUMP" | grep -c "pack: com.spiritual.app" || true)
  print -r -- "$DUMP" | grep "AudioPlaybackConfiguration" | grep "/$PID " | while read -r line; do
    piid=$(print -r -- "$line" | sed -nE 's/.*piid:([0-9]+).*/\1/p')
    st=$(print -r -- "$line" | sed -nE 's/.*state:([a-z]+).*/\1/p')
    sr=$(print -r -- "$line" | sed -nE 's/.*sampleRate=([0-9]+).*/\1/p')
    cm=$(print -r -- "$line" | sed -nE 's/.*channelMask=(0x[0-9a-f]+).*/\1/p')
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$NOW" "$REL" "$piid" "$st" "$sr" "$cm" "$FOCUS" >> "$OUT"
  done
  sleep "$IVL"
done
