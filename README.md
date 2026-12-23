# TaskManager

**English** · [日本語](README.ja-JP.md)

TaskManager is an iOS daily planner with handwriting through PencilKit, task scheduling, local notifications, and JSON backup and restore. The current implementation is a SwiftUI app in `TaskManager.xcodeproj`; the feature notes in `docs/` provide further context.

## Architecture

**Current implementation** — The Today, History and Settings screens share a single `TaskManager` instance in [ContentView.swift](ContentView.swift).

**Target design** — The diagram and directory tree below describe an **MVVM** design with a shared **Repository**. Each screen has its own view model, while the repository coordinates storage and sync for tasks and tabs.

![MVVM and Repository design. Today, History and Settings share one repository through their view models. Changes from local storage and CloudKit flow back to the screens.](docs/architecture/mvvm-repository.svg)

[Open the diagram](docs/architecture/mvvm-repository.svg) · [Edit the Mermaid source](docs/architecture/mvvm-repository.mmd)

### Responsibilities and data flow

| Layer | Responsibility |
| --- | --- |
| View | Render screen state, forward user actions and manage focus, animations and navigation. |
| ViewModel | Prepare each screen's data, handle actions and present errors. Receive the repository through initializer injection. |
| Model | Define tasks, tabs and planner state. Keep validation and carryover rules independent of SwiftUI. |
| Repository | Own the shared task and tab state for a workspace. Coordinate persistence and sync, then publish changes to observers. |
| Services | Handle framework-specific work such as CloudKit transport, Vision recognition, notifications and StoreKit purchases. |

For example, when someone deletes a tab, the view model sends one request to the repository. The repository removes the tab and clears its ID from the affected tasks in the same update. The tasks remain available. Changes arriving from iCloud reach the screens through the same observation path.

The design calls for one `PlannerRepository` per workspace. Tests and previews can substitute a `MockPlannerRepository` through `PlannerRepositoryProtocol` without opening the live store.

### Target directory structure

```text
TaskManager/
├── App/                 App entry point, dependency injection and ContentView
├── Models/              TaskItem, CustomTaskTab, PlannerState and domain rules
├── Views/
│   ├── Today/           Daily list and period sections
│   ├── History/         Previous days and read-only task details
│   ├── Settings/        Backup, restore and sync controls
│   ├── Editor/          Schedule and tab editors
│   └── Components/      Shared rows, guide cards and PencilKit canvas
├── ViewModels/          Screen state and actions for Today, History and Settings
├── Repositories/        PlannerRepositoryProtocol and its production implementation
├── Services/            Cloud sync, recognition, notifications and purchases
└── Extensions/          Shared Swift type extensions
```

See the current implementations of [CloudKit transport](PlannerCloudSync.swift), [revision storage](PlannerSyncStore.swift) and [local notifications](TaskNotificationManager.swift).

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
