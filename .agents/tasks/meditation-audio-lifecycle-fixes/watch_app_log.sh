#!/bin/zsh
# Streams only the Flutter app's own log lines out of the simulator's system
# log into a file, so the meditation debugPrints (cue resolution, focus,
# save result) can be read live without depending on flutter run's buffered
# stdout and without capturing the whole 378 KB firehose.
#
#   ./watch_app_log.sh /abs/out.txt
# Grep the output; never read it whole.
OUT=${1:?usage: watch_app_log.sh /abs/out.txt}
exec xcrun simctl spawn 9F83A07B-6E8A-4E74-8A99-7F398C3C531F log stream \
  --style compact --timeout 0 \
  --predicate 'process == "Runner" AND eventMessage CONTAINS[c] "flutter"' \
  > "$OUT" 2>&1
