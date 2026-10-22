# Decision

## Title

Optional notification permission after the practice task

## Date

2026-10-21

## Status

accepted

## Decision

Add a fourth guide step after practice completion. Read actual OS authorization, request alert/sound permission only from the enable button, provide Settings guidance after denial, and allow skipping. Persist step completion separately from task data and reset it on Settings replay.

## Context

The user asked to include enabling notifications in the tutorial. The completed practice task cannot receive a reminder, and creating a reminder would require choosing a future time.

## Alternatives

- Automatically request on launch: lacks explicit context and choice.
- Reschedule the practice task: changes user data merely to demonstrate notifications.

## Reason

App permission and per-task reminder timing are separate choices. Explain that distinction and reuse the existing permission service without changing scheduling behavior.

## Consequences

A new UserDefaults guide flag is added; task/backup schemas and times remain unchanged. Authorized, denied, pending, and request-error UI states remain actionable. Returning from Settings refreshes permission. Simulator Settings deep links may land at the root, so the guide also explains manual navigation.

## Revisit Conditions

Revisit when reminder configuration or OS authorization behavior changes.

## Related

- [Plan](../.plans/tutorial-notification-setup.md)
- [Guide decision](contextual-first-run-guide.md)
- [Manual checks](../docs/planner-first-run-guide.md)
