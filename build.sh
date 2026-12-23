#!/bin/bash
# Builds build/Habit.app (ad-hoc signed). Usage: ./build.sh [install]
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Habit"

APP=build/Habit.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Habit"
cp Info.plist "$APP/Contents/Info.plist"
# Lets the app update itself from this checkout (see Updater.swift).
plutil -insert HabitSourceDir -string "$PWD" "$APP/Contents/Info.plist"
plutil -insert HabitCommit -string "$(git rev-parse HEAD 2>/dev/null || true)" "$APP/Contents/Info.plist"

mkdir -p build
swift scripts/make-icon.swift build
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP"
echo "Built $APP"

if [ "${1:-}" = "install" ]; then
  rm -rf /Applications/Habit.app
  cp -R "$APP" /Applications/
  echo "Installed to /Applications/Habit.app"
fi
