# Build

## Prerequisites

- Xcode with an iOS 18.1 or newer simulator SDK. The local baseline build used Xcode 27.
- Python 3.11+ for `scripts/verify.py` and pre-commit for the local hook.

## Setup

Open `TaskManager.xcodeproj` in Xcode and select the `TaskManager` scheme. For command-line verification, activate `.venv` with `source .venv/bin/activate`. The commit hook uses `scripts/run-verification.sh`, which finds `.venv` or another Python 3.11+ automatically.

## Build

Run `python3 scripts/verify.py` for the configured full check. The enabled build phase executes:

```sh
xcodebuild -project TaskManager.xcodeproj -scheme TaskManager -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

## Run

Select an iOS simulator or a configured device in Xcode and run the `TaskManager` scheme. Simulator build verification does not launch the app.

## Common Failures

If `tomllib` is missing, activate `.venv` or use Python 3.11+. If Xcode cannot find a simulator SDK, install an appropriate Xcode platform. The Xcode project is currently untracked in Git and must be included when publishing this build configuration.
