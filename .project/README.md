# Project Guide

## What This Project Is

TaskManager is a SwiftUI iOS daily planner with handwriting, scheduled tasks, local notifications, and JSON backup and restore.

## Where To Start

Open `TaskManager.xcodeproj` and its `TaskManager` scheme. Read `docs/` for feature behavior, then inspect `ContentView.swift`, `ScheduleEditorView.swift`, and `TaskNotificationManager.swift` for implementation details.

## Minimum Setup

Use Xcode with an iOS simulator SDK that supports the project's iOS 18.1 deployment target. Activate `.venv` for the Python verification runner and run `python3 scripts/verify.py`.

## Related Documents

- `.project/build.md`
- `.project/structure.md`
- `.project/testing.md`
- `.project/conventions.md`
- `docs/`
