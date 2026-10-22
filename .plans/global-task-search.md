# Plan

## Status

done

## Date

2026-10-21

## Issues

None

## Goal

Search current and historical tasks across tabs and open the original day from contextual results.

## Success Criteria

- [x] Search matches recognized handwriting across all stored dates/tabs, including completed tasks.
- [x] Results show date, tab (or no tab), completion state, and recognized content in newest-date order.
- [x] Selecting a result opens its original day and reveals the matching task, including collapsed completed tasks; returning retains the query.
- [x] Empty/whitespace queries restore the normal day view; no matches show a clear empty state.
- [x] Focused search checks, configured build, and integrated simulator navigation checks pass without changing existing user data.

## Scope

Search projection, SwiftUI results/navigation, day focus handling, and feature documentation.

## Non-goals

New OCR, date/tab query syntax, schema changes, notifications, purchases, external writes.

## Assumptions

Recognized text remains the search source; unrecognized handwriting and images cannot match. Identical carryover records on distinct days remain distinct results.

## Stop Conditions

- Success: all criteria supported by integrated evidence.
- No progress: two consecutive cycles without measurable progress.
- Limits: at most eight cycles and 50 minutes after first implementation action.
- Other: missing tools, unresolved material verification gap, or approval boundary.

## Approval Boundaries

- Already-authorized actions: implement requested search and navigation, build and inspect local simulator; use isolated synthetic verification data only.
- Actions requiring confirmation: existing-data deletion/replacement, external writes, purchases, publication, weaker checks, or increasing loop limits.

## Steps

Inspect current scopes; implement global results and original-day navigation; verify filtering and UI navigation; document final behavior.

## Progress

- [x] Inspect current search/date/tab/completion filtering.
- [x] Implement global search and focused day navigation.
- [x] Verify integrated behavior and document evidence.

## Loop State

- Current cycle: 6 / 8
- Last material observation: final configured generic simulator build passed. Integrated iPad search for Japanese こん finds two original September history records across EFT/no tab; opening the matching day and returning preserves both query/results. Original historical records and tab remain; no task mutations were used for verification. Synthetic testing used a separate app ID, which was removed after verification; phone text size was restored. Final source review found no persistence or notification changes.
- Next action: none; user-facing preview retains the actual historical search results.
- Consecutive cycles without material progress: 0
- Stop or escalation reason: success; required integrated evidence is complete.

## Verification

- [x] Seven focused checks passed against the actual PlannerTaskSearch declaration: `/private/tmp/check-planner-search.swift` compiled with minimal TaskItem fixtures; dates/tabs/statuses, case folding, Japanese substring, whitespace/empty/no-match and deterministic ordering covered.
- [x] Simulator: isolated iPhone fixtures verified metadata and three global results from Today, empty Work tab and day history; completed/past/current navigation, current editing controls, retained query, no-match/whitespace and accessibility-large wrapping passed. iPad original Japanese history search and return passed. Task IDs and original historical records were inspected without writes; no test records were inserted in the original app.
- [x] `PATH=/Users/amia/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin:$PATH python3 scripts/verify.py`: passed generic arm64/x86_64 build; `/private/tmp/taskmanager-global-search-verify.log`.
- [x] `git diff --check` and task-start baseline review passed; model/storage/OCR/notification behavior is unchanged.
- [x] Browser proof: `/Users/amia/.codex/visualizations/2026/10/21/01a15c73-4af9-71a0-9115-7f1ce1868752/global-search-ipad.png`; accessibility proof: `global-search-accessibility.jpg` alongside it.

## Open Issues

None.
