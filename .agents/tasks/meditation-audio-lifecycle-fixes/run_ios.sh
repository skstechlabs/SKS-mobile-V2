#!/bin/zsh
# Launches the worktree build on the booted iPhone 17 Pro simulator.
# All output goes to the log file. Grep the log, never read it whole.
#
# Note: flutter's own stdout is block-buffered when redirected to a file, so a
# debugPrint can sit unflushed for minutes. The app's prints are instead read
# live from the simulator's system log via watch_app_log.sh.
LOG="/Users/srinath/SKS Techlabs/SKS-mobile-V2/.agents/tasks/meditation-audio-lifecycle-fixes/ios/flutter-run3.txt"
cd "/Users/srinath/SKS Techlabs/SKS-mobile-V2/.worktrees/meditation-fixes"
exec flutter run -d 9F83A07B-6E8A-4E74-8A99-7F398C3C531F > "$LOG" 2>&1
