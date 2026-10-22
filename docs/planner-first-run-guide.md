# Planner presentation and first-run guide

Today displays a Japanese date, scoped completion summary, and a clear add action when empty. At standard text sizes, tasks retain side-by-side controls; accessibility sizes put the controls above the full-width content. Recognized text appears below handwriting instead of covering it.

## Guide behavior

- A new empty planner shows the optional guide automatically. Existing tasks or history suppress automatic onboarding.
- Settings > はじめての使い方 restarts it on Today without deleting existing data.
- The add button creates a real task. The guide advances after a nonempty PencilKit drawing, without requiring OCR recognition.
- Completing the tracked task offers an optional notification-permission step, then shows a confirmation. 使い始める and スキップ dismiss the guide persistently; skipping retains the task.
- Relaunch resumes an unfinished tracked task, following its current-day carryover when present. If only an unfinished past-day record remains, guidance returns to add. Deleting the tracked task or restoring data without it also returns to add.
- Standard text sizes pin drawing/completion guidance above the list; accessibility text sizes make it scrollable. Empty periods are omitted while guidance is active so the tracked task is easier to reach.
- Notification setup reads the actual system status. Only 通知をオンにする requests permission; authorized users see a confirmation, denied users can open Settings, and 今はしない continues without a request. Returning from Settings refreshes status. The guide does not schedule reminders or change task times; reminders are still configured in the existing time editor.
- `planner.guide.v1.notificationSetupCompleted` persists completion or skipping of this step. Settings replay resets it; other task and backup schemas are unchanged.

## Focused verification

Build the app using the command in `README.md`, run `python3 scripts/test_sync_safety.py`, then check the actual app on a simulator:

1. On an empty installation: add, select Pen if necessary, draw a stroke, complete, and dismiss. Relaunch and confirm the guide stays dismissed.
2. Relaunch while a drawing step is in progress and verify task content and guide progress remain.
3. Skip, relaunch, restart from Settings, and delete only the task created for verification. Confirm the guide returns to add.
4. With pre-existing data: confirm automatic onboarding is suppressed, and Settings replay preserves tasks/tabs/history.
5. Verify search with no results, schedule editing, sidebar/tab/history navigation, completion undo, and recognized text below handwriting.
6. At notification setup: relaunch before choosing, skip and relaunch, and replay. Verify the OS prompt appears only after enabling; deny and verify Settings/skip actions; with permission already allowed verify the confirmation. Return from Settings to check status refresh. Some Simulator versions open the Settings root; navigate Apps > this app > Notifications when needed.
7. Inspect iPad light/dark and compact iPhone, including accessibility-large text. Check that controls remain reachable by scrolling and time digits do not break mid-label.

Simulator drawing does not verify physical Apple Pencil pressure, hover, or palm rejection. There is no automated app test target; build success alone does not establish these behaviors.
