#!/bin/bash
# Watch the sources, rebuild the debug app on every change, and relaunch it.
# Uses fswatch when installed, otherwise polls every 2 seconds. Ctrl-C to stop.
set -u
cd "$(dirname "$0")/.."
source Config/app.env
APP="build/debug/$APP_NAME.app"
BIN="$PWD/$APP/Contents/MacOS/$APP_NAME"
WATCH=(Sources Resources Config Package.swift scripts/bundle.sh)
STAMP=build/.dev-stamp

other_copy() {
  # Another Lento (say, one opened from the DMG) shares the same library; wait for it to quit.
  pgrep -f "/$APP_NAME.app/Contents/MacOS/$APP_NAME" | while read -r pid; do
    path=$(ps -o command= -p "$pid")
    [[ "$path" == "$BIN"* ]] || echo "$pid"
  done
}

relaunch() {
  pkill -TERM -f "^$BIN" 2>/dev/null
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -f "^$BIN" >/dev/null || break; sleep 0.3; done
  while [ -n "$(other_copy)" ]; do
    echo "dev: another $APP_NAME is open (pid $(other_copy | tr '\n' ' ')). Quit it and the debug build will open."
    sleep 3
  done
  open -n "$APP"
  echo "dev: launched $(date +%H:%M:%S)"
}

build() {
  echo "dev: building…"
  if scripts/bundle.sh dev >build/dev.log 2>&1; then relaunch
  else echo "dev: build failed, keeping the running app:"; grep -E "error:" build/dev.log | head -5; fi
}

mkdir -p build
touch "$STAMP"
build
if command -v fswatch >/dev/null; then
  fswatch -o -l 1 "${WATCH[@]}" | while read -r _; do build; done
else
  while true; do
    sleep 2
    if [ -n "$(find "${WATCH[@]}" -newer "$STAMP" -type f -not -name '.*' 2>/dev/null | head -1)" ]; then
      touch "$STAMP"; build
    fi
  done
fi
