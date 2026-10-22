# TaskManager

TaskManager is an iOS daily planner with handwriting through PencilKit, task scheduling, local notifications, and JSON backup and restore. The current implementation is a SwiftUI app in `TaskManager.xcodeproj`; the feature notes in `docs/` provide further context.

## Open and build

Open `TaskManager.xcodeproj` in Xcode and run the `TaskManager` scheme on an iOS simulator or device. From a terminal:

```sh
xcodebuild -project TaskManager.xcodeproj -scheme TaskManager -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

## Tests

On macOS with Xcode installed, run the revision-store and backup safety checks:

```sh
python3 scripts/test_sync_safety.py
```

The test harness compiles production store and Codable implementations with a PencilKit rendering stub. It does not verify actual CloudKit delivery or Apple Pencil behavior. GitHub CI runs this suite and the simulator build directly.

## Feature notes

- [First-run guide and notification setup](docs/planner-first-run-guide.md)
- [Global task search](docs/planner-global-search.md)
- [CloudKit setup and remaining device checks](docs/cloudkit-sync.md)
- [Custom task tabs and drawing interactions](docs/custom-task-tabs-v1.1.md)
