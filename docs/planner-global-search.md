# Global planner search

Search from Today, a custom tab, or a history day. Every entry point searches recognized handwriting across all stored dates and tabs, including completed records. It does not search tab names, dates, drawings without recognized text, or deleted records.

Leading/trailing whitespace is ignored. Matching uses a case-insensitive substring; blank queries restore the normal day view. Results sort by start date descending, then UUID for stable ties. Carryover records on different days appear separately.

Each result shows recognized text, year/month/day and start time, current tab name (or タブなし), and completion state. Selecting it pushes the original day, highlights and scrolls to the matching record, and locally expands completed records. Back returns to the retained query/results. Today remains editable; past days retain their existing read-only drawing/time controls and completion behavior. Sidebar selection resets its detail navigation stack.

No task, backup, OCR, or notification schema changes are required.

## Verification

Build the app using the command in `README.md`, run `python3 scripts/test_sync_safety.py`, and perform these simulator checks:

1. Use separate test-only app storage with current and historical recognized text, multiple tabs and no tab, completed and incomplete records, and an empty recognized string.
2. Search a shared word from Today and from an empty custom tab. Confirm all matching dates/tabs and statuses appear in newest-first order. Check Japanese partial matching and case folding.
3. Open a past completed result while normal completed sections are collapsed. Confirm the date, expanded focused task, and highlight. Return and confirm query/results persist. Repeat with past incomplete and current-day results.
4. Search from the history day. Confirm the same global results and separate navigation/back behavior. Verify current-day editing remains available and past drawing/time editing stays disabled.
5. Enter an unmatched query, clear it, and enter whitespace. Check empty results and restoration of normal day content.
6. Check compact iPhone, iPad split navigation, accessibility-large text and long tab names. Scroll to reach offscreen results. Preserve existing app storage; remove only the isolated verification app.

There is no automated UI test target. Focused projection checks can compile the actual `PlannerTaskSearch` declaration with minimal TaskItem fixtures independently of UIKit; build success alone does not verify navigation.
