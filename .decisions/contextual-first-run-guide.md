# Decision

## Title

Contextual first-run guide using real planner actions

## Date

2026-10-21

## Status

accepted

## Decision

Guide new empty planners through adding one task, making a PencilKit stroke, and completing that task. Show an optional inline card, with a compact pinned card during drawing at standard text sizes. Accessibility text sizes keep the card in the scroll content. Users can skip or restart from Settings.

## Context

The user requested professional visual refinement and a short tutorial while retaining the app's simplicity. Existing installations may contain handwriting and history that must be preserved.

## Alternatives

- Introductory slideshow: explains controls before the user can try them.
- Automatically inserted example tasks: introduces data the user did not choose to create.
- Persistent prompts on every launch: interrupts experienced users.

## Reason

Real actions teach the core flow without blocking navigation or adding synthetic planner data. Stroke presence, rather than OCR success, advances drawing guidance. Existing nonempty planners opt out of automatic presentation.

## Consequences

UserDefaults stores `planner.guide.v1.dismissed` and `planner.guide.v1.taskID`; task/backup schemas are unchanged. A tracked task determines the current step across relaunches. Deleting it returns guidance to the add step. Skipping leaves user-created tasks intact. Explicit compact-column routing makes Today and Settings reachable on iPhone. Notification permission is requested through reminder configuration or an explicit action in the optional final guide setup step; see the notification setup decision.

## Revisit Conditions

Revisit when the main input workflow, multiwindow ownership, or tutorial version changes. Verify Apple Pencil-specific input on physical hardware separately from simulator gestures.

## Related

- [Task plan](../.plans/planner-polish-and-first-run-guide.md)
- [Behavior and manual checks](../docs/planner-first-run-guide.md)

- [Optional notification setup](optional-guide-notifications.md)
