# Structure

## Top-level Directories

- `TaskManager.xcodeproj/`: the current Xcode app project and shared scheme.
- `TaskManager/`: app configuration and asset catalog.
- `Assets/` and `DesignMockups/`: image resources and design references.
- `docs/`: feature notes and verification ideas.
- `.plans/`, `.decisions/`, `.project/`, `.template/`: agent plans, decision records, current guidance, and upstream skeletons.
- `scripts/`: shared verification runner and standalone sync safety harness.
- `tests/`: deterministic replica scenarios and isolated simulator fixture generator.

## Important Modules

- `ContentView.swift`: UI, models, persistence, drawing, task management, and backup handling.
- `PlannerPresentation.swift`: date/progress header, empty state, contextual guide cards, global search projection/results, and isolated SwiftUI previews.
- `PlannerSyncStore.swift`: atomic account-partitioned revision ledger, persistent drafts, additive backup import and recovery.
- `PlannerCloudSync.swift`: opt-in CKSyncEngine transport, account gating, durable outbox and sync status.
- `PlannerSyncViews.swift`: account gate, settings status and retained-version recovery UI.
- `ScheduleEditorView.swift`: schedule editing and handwritten time parsing.
- `TaskNotificationManager.swift`: local notification scheduling.
- `MyApp.swift`: SwiftUI app entry point.
- `Package.swift`: generated Swift package manifest; its header says not to edit it by hand.

## Where To Make Changes

Use the Xcode project and Swift files for app changes. Keep feature notes under `docs/`, task plans under `.plans/`, and current workflow guidance under `.project/`.

## Areas That Require Extra Care

Preserve stored task and backup compatibility, notification scheduling, and PencilKit drawing behavior. Confirm device-specific Pencil interactions on hardware when they matter.
