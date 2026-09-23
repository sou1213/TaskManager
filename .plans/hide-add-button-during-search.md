# Plan

## Status

done

## Date

2026-09-23

## Issues

None

## Goal

Hide the floating add-task button while the Today or custom-tab task list has an active search query, then restore it when the query is cleared.

## Success Criteria

- [x] The add-task button is visible when the search query is empty.
- [x] The add-task button is absent visually and from accessibility while the search query is non-empty.
- [x] Clearing the query restores the add-task button without changing task creation behavior.
- [x] Repository verification passes and the behavior is confirmed in the iPad Simulator.

## Scope

- Update the `TodayView` floating add-button presentation condition.
- Verify empty, filtered, and cleared search states.

## Non-goals

- Change search matching behavior.
- Change how tasks are created or where they are scheduled.
- Modify unrelated project settings or existing task plans.

## Assumptions

- A non-empty `search` value means the list is actively filtered, matching the existing `tasksFor` behavior.
- Removing the button conditionally from the SwiftUI hierarchy also removes it from accessibility.

## Stop Conditions

- Success: all success criteria have direct build and simulator evidence.
- No progress: stop after two consecutive cycles without new evidence.
- Limits: maximum 4 cycles for this chunk.
- Other: stop if verification requires changing unrelated files or if the existing search behavior differs from the stated assumption.

## Approval Boundaries

- Already-authorized actions (authority source): edit the search/add-button UI and run local build/simulator verification, authorized by the user in this task.
- Actions requiring confirmation: push to `git@github.com:sou1213/TaskManager.git`, destructive actions, secrets, deployment, publishing, or unrelated scope expansion.

## Steps

1. Inspect the current `TodayView` search and floating-button composition.
2. Derive floating-button visibility directly from `search.isEmpty`.
3. Run configured repository verification.
4. Install in the booted iPad Simulator and verify visible, hidden, and restored states.

## Progress

- [x] Step 1: Located `search` and `addTaskButton` in `TodayView`.
- [x] Step 2: Implement conditional presentation.
- [x] Step 3: Run configured verification.
- [x] Step 4: Verify the interaction in Simulator.

## Loop State

- Current cycle: 4 of 4
- Last material observation: the iPad Simulator showed `id: plus` with an empty query, removed it visually and from accessibility for `Zzzz`, then restored it after clearing the query.
- Next action: none; all success criteria are satisfied.
- Consecutive cycles without material progress: 0
- Stop or escalation reason: none

## Verification

- [x] `/Users/amia/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 scripts/verify.py`: configured build succeeds.
- [x] iPad Simulator interaction: empty query shows add button; entered query hides it; clearing query restores it.

## Open Issues

None
