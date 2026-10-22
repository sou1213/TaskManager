# Plan

## Status

done

## Date

2026-09-24

## Issues

None

## Goal

Improve the dark- and light-mode UX issues observed in the September 24 simulator audit, one independently verifiable change at a time.

## Success Criteria

- [x] A search with no matching tasks clearly says there are no results, without showing the add button.
- [x] An unfiltered empty task list has a restrained, useful hint without changing the section-based layout.
- [x] History dates are displayed in Japanese, and read-only history times do not look editable.
- [x] Settings do not display an unavailable support control.
- [x] Secondary counts remain legible in both appearances without adding a colored accent to the add button.
- [x] Handwritten task content has a meaningful accessibility description when recognized text exists, with a safe fallback.

## Scope

Today, history, settings, task-row presentation and accessibility in `ContentView.swift`; focused UI verification in light and dark simulator appearances.

## Non-goals

New features, navigation redesign, changing PencilKit drawing behavior, changing Liquid Glass styling, deployment, commit, or push.

## Assumptions

The previously captured dark/light screenshots are representative. Native system colors and controls remain preferable to custom hard-coded colors.

## Stop Conditions

- Success: all criteria have direct evidence and configured verification passes.
- No progress: two consecutive cycles without measurable progress.
- Limits: maximum 8 cycles for this chunk, within this task turn.
- Other: stop at an unresolved product decision, unavailable required simulator/build tooling, or a material regression.

## Approval Boundaries

- Already-authorized actions (authority source): edit in-scope UI code, run local builds and simulator checks (user request).
- Actions requiring confirmation: external writes, destructive or irreversible action, secret or credential access, purchase, merge, deploy, publish, scope expansion, verification weakening, material-risk acceptance, or raising/resetting this limit.

## Steps

1. Add search and empty-list feedback; check light/dark UI.
2. Correct history date locale and read-only time affordance.
3. Hide unavailable support section and improve low-contrast counts.
4. Add handwriting accessibility descriptions.
5. Run configured verification and final light/dark review.

## Progress

- [x] Step 1: search and empty-list feedback; light/dark simulator screenshots checked.
- [x] Step 2: history dates and time affordance; sidebar and history screenshots checked.
- [x] Step 3: settings and contrast; light/dark screenshots checked.
- [x] Step 4: handwriting accessibility; simulator accessibility snapshot checked for both fallback and recognized text.
- [x] Step 5: integrated verification; configured build passed.

## Loop State

- Current cycle: 4 of 8; complete.
- Last material observation: final build succeeded; Japanese no-results text and no plus were visible in light and dark; history date/title and static time, conditional support section, and coherent handwriting label were observed in simulator.
- Next action: none.
- Consecutive cycles without material progress: 0.
- Stop or escalation reason: none.

## Verification

- [x] `/Users/amia/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin/python3 scripts/verify.py`: `BUILD SUCCEEDED` on final integrated state.
- [x] Simulator light mode: no-results text and absence of plus, empty-list hint, Japanese history, and settings without unavailable support were checked.
- [x] Simulator dark mode: no-results text and absence of plus, empty-list hint, history and settings contrast were checked; appearance restored to light.
- [x] Accessibility inspection: simulator snapshot showed `手書きの予定。文字は認識されていません` and `手書きの予定: こんにころわ` for existing history drawings.

## Open Issues

None.
