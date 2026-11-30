# Habit

A minimal native macOS habit tracker. SwiftUI, no accounts, no network.
Data lives in `~/Library/Application Support/Habit/data.json`.

## Build

Needs only the Xcode Command Line Tools (macOS 14+).

    ./build.sh            # produces build/Habit.app
    ./build.sh install    # also copies it to /Applications
