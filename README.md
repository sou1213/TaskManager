# TaskManager

TaskManager is an iOS daily planner with handwriting through PencilKit, task scheduling, local notifications, and JSON backup and restore. The current implementation is a SwiftUI app in `TaskManager.xcodeproj`; the feature notes in `docs/` provide further context.

## Open and build

Open `TaskManager.xcodeproj` in Xcode and run the `TaskManager` scheme on an iOS simulator or device. From a terminal:

```sh
xcodebuild -project TaskManager.xcodeproj -scheme TaskManager -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
```

## Work with coding agents

Read `AGENTS.md` for repository rules. Plans go in `.plans/`, decisions in `.decisions/`, and current project guidance in `.project/`. Run the shared verification command before completing a change:

```sh
source .venv/bin/activate
python3 scripts/verify.py
```

The local `.venv` is for the template's Python tools; Xcode builds the app. The checked-in CI workflow also runs the shared verification command. There is currently no automated app test target, so the runner's test phases remain disabled.

The harness comes from [coding-agent-project-template](https://github.com/popyson1648/coding-agent-project-template). Its original instructions are in `README.ja.md`; template-origin files are covered by `LICENSE`.
