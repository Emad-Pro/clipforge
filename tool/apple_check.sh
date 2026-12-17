#!/usr/bin/env bash
# Runs the clipforge checks on a Mac: the package tests, then real renders on
# macOS and on an iPhone simulator. Everything goes to apple_check.log in the
# repository root, and the rendered videos are copied to apple_videos/.
#
#   git clone -b apple https://github.com/Emad-Pro/clipforge
#   bash clipforge/tool/apple_check.sh

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOG="$ROOT/apple_check.log"
VIDEOS="$ROOT/apple_videos"
: >"$LOG"
rm -rf "$VIDEOS" && mkdir -p "$VIDEOS"
RESULTS=()

section() { printf '\n=== %s\n' "$1" | tee -a "$LOG"; }

# run <label> <command...>: logs the output and records PASS or FAIL.
run() {
  local label="$1"
  shift
  printf '\n$ %s\n' "$*" >>"$LOG"
  if "$@" >>"$LOG" 2>&1; then
    RESULTS+=("PASS  $label")
    echo "PASS  $label"
  else
    RESULTS+=("FAIL  $label")
    echo "FAIL  $label   (details in apple_check.log)"
  fi
}

# Copies every video a test reported ("... -> /path/file.mp4") since log line
# <from> to apple_videos/<prefix>_<name>.
collect_videos() {
  local prefix="$1" from="$2"
  tail -n +"$from" "$LOG" | grep -oE -- '-> /[^ ]+\.mp4' | sed 's/^-> //' | sort -u | while read -r f; do
    [ -f "$f" ] && cp "$f" "$VIDEOS/${prefix}_$(basename "$f")"
  done
}

section "Tools"
{
  sw_vers
  uname -m
  xcodebuild -version
  flutter --version
  flutter config --list 2>/dev/null | grep -i swift || true
  pod --version 2>/dev/null || echo "CocoaPods: not installed"
} >>"$LOG" 2>&1
sw_vers -productVersion | sed 's/^/macOS /'
xcodebuild -version | head -1

section "Package"
cd "$ROOT" || exit 1
run "flutter pub get (package)" flutter pub get
run "Dart tests" flutter test

cd "$ROOT/example" || exit 1
run "flutter pub get (example)" flutter pub get

section "macOS"
FROM=$(wc -l <"$LOG")
run "macOS: encoder tests" flutter test integration_test/render_test.dart -d macos
run "macOS: the three demos" flutter test integration_test/demos_test.dart -d macos
collect_videos macos "$FROM"

section "iOS simulator"
UDID=$(xcrun simctl list devices available -j | python3 -c "
import json, sys
devices = json.load(sys.stdin)['devices']
phones = [d for runtime, items in devices.items() if 'iOS' in runtime
          for d in items if d['name'].startswith('iPhone')]
print(phones[-1]['udid'] if phones else '')
")
if [ -z "$UDID" ]; then
  RESULTS+=("FAIL  iOS: no iPhone simulator found (Xcode > Settings > Components)")
  echo "FAIL  iOS: no iPhone simulator found"
else
  xcrun simctl list devices | grep "$UDID" | sed 's/^ */Simulator: /' | tee -a "$LOG"
  xcrun simctl boot "$UDID" >>"$LOG" 2>&1 || true
  open -a Simulator
  xcrun simctl bootstatus "$UDID" -b >>"$LOG" 2>&1
  FROM=$(wc -l <"$LOG")
  run "iOS: encoder tests" flutter test integration_test/render_test.dart -d "$UDID"
  run "iOS: the three demos" flutter test integration_test/demos_test.dart -d "$UDID"
  collect_videos ios "$FROM"
fi

section "Summary"
printf '%s\n' "${RESULTS[@]}" | tee -a "$LOG"
echo
echo "Log:    $LOG"
echo "Videos: $VIDEOS"
ls "$VIDEOS" 2>/dev/null | sed 's/^/  /'
open "$VIDEOS" 2>/dev/null || true
