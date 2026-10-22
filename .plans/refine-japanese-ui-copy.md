# Plan

## Status

done

## Date

2026-10-21

## Issues

None

## Goal

Use yomiyasu to refine Japanese app copy, especially onboarding, while keeping a friendly, relaxed tone.

## Success Criteria

- [x] Review Japanese user-facing strings across the app and improve unclear or stiff wording without rewriting already natural copy.
- [x] Preserve function names, values, interpolation, warning strength, operation order, and application behavior; preserve pre-existing edits.
- [x] Run yomiyasu on extracted original/final copy and review every candidate for meaning changes.
- [x] Verify string-only source changes and build the integrated app; inspect affected screens on a booted simulator if available.

## Scope

User-visible Japanese string literals in PlannerPresentation.swift, ContentView.swift, and ScheduleEditorView.swift; this plan. Review notification copy without changing its behavior.

## Non-goals

Logic, identifiers, feature names, stored data, purchase behavior, skill files, and unrelated existing changes.

## Assumptions

Current Python 3.9 lacks tomllib. Attempt the required verifier, then execute its configured xcodebuild command directly as equivalent build evidence if the wrapper still cannot start. No formatter/lint/unit phases are enabled.

## Stop Conditions

- Success: every criterion has relevant integrated evidence.
- No progress: two consecutive cycles without measurable progress.
- Limits: maximum 8 cycles.
- Other: unresolved meaning, missing required tooling, unsafe action, or permission boundary.

## Approval Boundaries

- Already-authorized actions: user requested in-app Japanese editing with yomiyasu and a casual tone; local builds and simulator checks support the change.
- Confirmation required: scope expansion, destructive simulator data changes, external writes, installs of new dependencies, or raising limits.

## Steps

1. Review source strings and their behavior; snapshot current source bytes.
2. Refine selected copy, run yomiyasu, and inspect the exact source delta.
3. Run build verification and inspect affected screens if an already booted simulator is available.

## Progress

- [x] Step 1: reviewed tutorial, settings, alerts, scheduling, notification strings, and actual guide transitions.
- [x] Step 2: applied 20 wording replacements (23 source occurrences) across three files; non-string code and Swift interpolation match pre-task snapshots (11 edited line endings normalized).
- [x] Step 3: configured build passed outside sandbox; iPhone and iPad app display inspected.

## Loop State

- Current cycle: 4 of 8.
- Last material observation: yomiyasu attempt 2 passed meaning-risk/lint checks; all 16 remaining diff candidates reviewed against actual code. Sandboxed build failed because Swift macro sandboxing and CoreSimulator access were denied; same build retried with approved escalation. git diff --check detected preserved CRLF on 11 edited lines; normalized only those lines to LF and the check now passes.
- Next action: none; success criteria satisfied.
- Consecutive cycles without material progress: 0.
- Stop or escalation reason: success, using the preplanned direct-build fallback for the unavailable Python wrapper.

## Verification

- [x] yomiyasu lint/diff and verify passed (run 20261021T050337Z-126d3337, attempt 2, sha256 b057d05f2cc0); all candidates reviewed. Copy check records are under /tmp/taskmanager-japanese-copy/check/.
- [x] Before/after source matches with string contents masked and line endings normalized for comparison; interpolation sequences are unchanged, including counts. Only 11 touched CRLF lines changed to LF; all unrelated bytes were preserved.
- [x] `git diff --check` passed.
- [x] Attempted `python3 scripts/verify.py` (blocked by missing tomllib in Python 3.9.6). Ran its unchanged configured command directly with approved escalation after sandbox macro/CoreSimulator denial: `xcodebuild -project TaskManager.xcodeproj -scheme TaskManager -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build`. BUILD SUCCEEDED; log /tmp/taskmanager-japanese-copy/build-unsandboxed.log. Only warning: App Intents metadata extraction skipped because the app has no AppIntents.framework dependency. No checks disabled or changed.
- [x] XcodeBuildMCP installed/launched the integrated build on booted iPhone 17e and iPad Pro 11-inch (3rd generation), iOS 26.5. UI snapshots and screenshots confirmed iPhone settings, add/write/finished tutorial cards, schedule handwriting help, and iPad settings/add card display without text clipping. Test task BEC5FB95-6AA8-41CF-AAEF-0DF50DFF680D created on iPhone and deleted through its own menu; no existing task deleted. Completion guidance wording also checked statically; physical Apple Pencil input, error alerts, purchase flow, dark mode, and accessibility-large text not exercised in this copy-only task.

## Open Issues

No copy-change concerns remain. The Python verifier wrapper still requires Python 3.11+; the exact enabled build phase passed directly. Other verification phases remain disabled as before.
