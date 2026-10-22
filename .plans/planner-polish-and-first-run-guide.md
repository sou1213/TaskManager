# Plan

## Status

done

## Date

2026-10-21

## Issues

None

## Goal

Refine the existing native planner and implement a short, contextual first-run guide while keeping the live iPad simulator visible in Codex.

## Success Criteria

- [x] Today has a date, restrained progress summary, consistent spacing and section hierarchy, useful empty state, and readable handwriting/recognition presentation.
- [x] The guide follows a real add → draw → complete interaction, can be skipped, remembers dismissal/completion across launches, and can be restarted from Settings.
- [x] Existing installations with tasks are not automatically interrupted; tutorial progress handles deletion, navigation, and app restart without losing tasks.
- [x] Existing handwriting, schedule editing, search, tabs, completion, persistence and notification-permission timing remain functional.
- [x] Configured verification passes; iPad light/dark, compact iPhone, larger text, and key guide states are checked on the integrated app; updated app remains visible in the browser mirror.

## Scope

Native SwiftUI presentation, local tutorial preference/state, focused new view components, Xcode source registration if needed, contributor documentation, decision record, and simulator verification. Preserve all pre-existing working changes in ContentView.swift and project.pbxproj.

## Non-goals

New web prototype, data migration, backend, purchase changes, signing changes, screenshot infrastructure changes, commit, push, publication, or a full navigation redesign.

## Assumptions

The user's current simulator screenshot and previously accepted four refinements are the visual target and scope. Keep system colors, SF Symbols, current blue accent, PencilKit, and existing Liquid Glass add button. No new raster assets are needed. Tutorial uses actual tasks; no synthetic task is silently inserted. Notification permission remains tied to explicit reminder configuration.

## Stop Conditions

- Success: all criteria supported by integrated build and runtime evidence, with final diff reviewed.
- No progress: stop after two consecutive cycles without measurable progress.
- Limits: maximum 8 cycles, maximum 60 minutes from first implementation action; do not reset limits.
- Other: stop at an unresolved material regression, unavailable required verification, conflicting external edits, or authority boundary.

## Approval Boundaries

- Already-authorized actions (authority source): user requests implementation of the discussed refinement and tutorial, including local edits, build/install/relaunch on simulators, reversible UI verification, and maintaining the existing local mirror.
- Actions requiring confirmation: external writes, irreversible data deletion, credential access, purchases, merge/deploy/publish, unrelated project changes, check weakening, material-risk acceptance, or expanding limits. Do not erase user simulator data. Use only tasks created for this verification when changing task state.

## Steps

1. Capture baseline, inspect existing edits, and settle bounded guide state/visual structure.
2. Implement view components and wire tutorial, Settings replay, and task affordances.
3. Build and verify real guide transitions, persistence, skip/replay, existing-data behavior, and core task controls.
4. Inspect iPad light/dark, compact iPhone, larger text, then run configured verification and final diff review.

## Progress

- [x] Step 1: baseline browser screenshot captured; repository changes and build configuration inspected.
- [x] Step 2: contextual guide, presentation components, Settings replay and task affordances implemented; focused build passed.
- [x] Step 3: real guide transitions, persistence, skip/replay, deletion recovery, existing-data behavior, search and schedule entry verified.
- [x] Step 4: visual/accessibility checks, configured verification and final review.

## Loop State

- Current cycle: 8 of 8; complete within 60-minute limit (implementation began at approximately 13:18 JST).
- Last material observation: final configured build passed and its exact app product was installed on iPad. Real drawing advanced to step 3 in dark mode; completion, dismissal, completion undo and deletion passed. Existing history retained recognized handwriting below the drawing and static history times; original history count remains 3 and EFT tab remains. Final browser screenshot shows the initial guide ready for the user.
- Next action: none; hand off the running mirror.
- Consecutive cycles without material progress: 0.
- Stop or escalation reason: success.

## Verification

- [x] Before screenshot: /Users/amia/.codex/visualizations/2026/10/21/01a15c73-4af9-71a0-9115-7f1ce1868752/before-refinement.png.
- [x] `PATH=/Users/amia/.cache/codex-runtimes/codex-primary-runtime/dependencies/python/bin:$PATH python3 scripts/verify.py`: final full verification exit 0, BUILD SUCCEEDED, all selected phases passed. Output: /private/tmp/taskmanager-polish-verification.log. System Python 3.9 lacks tomllib, so the existing supported runtime was used; checks were not changed.
- [x] Cycle 1: XcodeBuildMCP simulator build passed after presentation and guide integration.
- [x] Cycle 2: real iPad guide transitions, in-progress relaunch persistence, existing-data behavior and Settings replay verified. Original history (3 records) and tab retained.
- [x] Cycle 3: guide completion persistence, schedule entry and no-result search passed; iPhone navigation failure reproduced and narrowed to split-view compact routing.
- [x] Cycle 4: compact routing build passed; iPhone automatic guide, skip persistence, replay and deletion recovery passed. Large-text/dark screenshot inspected and layout adaptation selected.
- [x] Cycle 5: build passed; dark accessibility-large guide is scrollable; a time-label wrapping defect was captured and narrowed. Added responsive task-control layout and a vertical time fallback for the next check.
- [x] Cycle 6: adaptive task layout passed its build and accessibility-large/dark screenshot check; evidence saved as iphone-accessibility-dark.jpg. Standard simulator settings restored.
- [x] Cycle 7: configured full verification passed with Python 3.11+; skip-with-task persistence and preserved project changes reviewed. Final review identified and corrected the overnight guide-selection edge case.
- [x] Cycle 8: final configured build passed after carryover-aware guide selection; its product passed the integrated iPad smoke check. Carryover selection was source-reviewed; no system-clock/date mutation was used.
- [x] Simulator interaction: add/draw/complete, skip with/without a created task, settings replay, in-progress and dismissed relaunch persistence, deletion recovery and existing-data behavior.
- [x] Simulator interaction: no-result search has no add action; schedule editor opens with notification timing set to none; custom tab and history navigation, completion summary and undo verified.
- [x] Visual evidence: iPad light/dark and real drawing, compact iPhone fresh guide, accessibility-large dark full-width task content. Artifacts are under /Users/amia/.codex/visualizations/2026/10/21/01a15c73-4af9-71a0-9115-7f1ce1868752/ (refined-planner-final.png, refined-ipad-dark.png, refined-ipad-drawing-dark.png, iphone-accessibility-dark.jpg). Simulator appearance and text-size settings restored.
- [x] Final review: `git diff --check` passed. Source comparisons confirm UIKit drawing and schedule/notification methods unchanged, MyApp.swift unchanged, and task-specific project changes limited to registering PlannerPresentation.swift. Original tasks/tab retained; only verification-created tasks removed. No automatic notification permission added. Actual Pencil pressure/hover/palm rejection and full VoiceOver audit remain outside simulator evidence.

## Open Issues

No unresolved material issue. No automated app test target exists; focused runtime verification supplements the configured build. Physical Apple Pencil behavior still needs a hardware check before release.
