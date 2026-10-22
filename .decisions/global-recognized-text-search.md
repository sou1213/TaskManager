# Decision

## Title

Global recognized-text search with original-day navigation

## Date

2026-10-21

## Status

accepted

## Decision

Use one recognized-text search across all stored dates, tabs and completion states from Today and history screens. Display date, current tab and completion metadata; push the original day with task focus. Keep separate daily carryover records searchable.

## Context

The user needs to find previously written tasks without remembering their date or tab. Existing search only filtered the active today's list.

## Alternatives

- Date/tab-scoped search: requires remembering where the task was recorded.
- Search result editing: duplicates planner controls and loses the original day's context.

## Reason

A consistent global scope and explicit metadata make old tasks discoverable. An explicit detail NavigationStack preserves the originating search when returning on compact devices; implicit split-view links replace the detail instead.

## Consequences

No persistence/schema changes. Completion expansion in focused destinations is local, preserving the normal collapse preference. Today stays editable and past-day editing rules remain intact. Search remains limited by existing OCR quality; empty/unrecognized drawings cannot match.

## Revisit Conditions

Consider indexing or filters when stored task volume or measured search latency warrants them.

## Related

- [Plan](../.plans/global-task-search.md)
- [Behavior and checks](../docs/planner-global-search.md)
