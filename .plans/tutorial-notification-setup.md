# Plan

## Status

done

## Date

2026-10-21

## Issues

None

## Goal

Add optional, explicit notification permission setup to the first-run guide.

## Success Criteria

- [x] Completing the practice task offers notification setup before the final confirmation.
- [x] Permission is requested only on an explicit tap; authorized, denied, error, and skipped states provide clear next actions.
- [x] Skipping and relaunch preserve guide progress; Settings replay offers setup again without changing tasks or reminder times.
- [x] Integrated build and simulator checks pass, with browser-visible proof.

## Scope

Guide UI/state, shared permission-status helper, and guide documentation.

## Non-goals

Automatic reminder creation, time changes, data migration, delivery behavior changes, external writes.

## Assumptions

System permission enables notifications for the app; reminders remain configured per task in the existing time editor.

## Stop Conditions

- Success: all criteria supported by integrated verification.
- No progress: two consecutive cycles without new evidence.
- Limits: maximum eight cycles and 45 minutes from implementation start.
- Other: required tooling unavailable or unresolved material verification gap.

## Approval Boundaries

- Already-authorized actions: implement requested guide setup, build, run, and inspect local simulator; change only synthetic verification data.
- Actions requiring confirmation: destructive changes to existing data, external writes, purchases, publication, weakening checks, or increasing limits.

## Steps

Inspect existing permission flow; implement optional setup; verify real simulator behavior and configured build; review and document evidence.

## Progress

- [x] Inspect current guide and notification flow.
- [x] Add optional permission step and durable progress.
- [x] Verify integrated behavior and update documentation.

## Loop State

- Current cycle: 6 / 8
- Last material observation: final configured build and diff check passed; final iPhone screenshot confirms denied instructions wrap fully. Both allowed-state continuation and denied/skip paths work. iPhone skip survives relaunch and Settings replay reoffers setup. Only three synthetic tasks were removed; iPad still shows original history count 3 and EFT tab. Browser proof saved and iPad start screen restored.
- Next action: none for this chunk; optional physical-device Settings-toggle check remains documented.
- Consecutive cycles without material progress: 0
- Stop or escalation reason: success; implementation and required integrated checks passed.

## Verification

- [x] `python3 scripts/verify.py` using bundled Python: generic arm64/x86_64 simulator build passed twice, including after the layout fix; log `/private/tmp/taskmanager-notification-verify.log`.
- [x] Simulator: explicit OS prompt on iPhone; denial switches to Settings/skip; pending setup and skip persist across relaunch; Settings replay resets setup; authorized iPad continues correctly. Request-error actions reviewed in source.
- [x] `git diff --check` and comparison with task-start snapshots: no unintended task/reminder changes.
- [x] Browser-visible proof: `/Users/amia/.codex/visualizations/2026/10/21/01a15c73-4af9-71a0-9115-7f1ce1868752/guide-notification-settings.png`.

## Open Issues

Simulator Settings links may open the root; manual Apps > this app > Notifications navigation works. Switching permission while away and observing the changed return status remains a physical-device check: simulator snapshots omit the switch, browser input did not toggle it, and native CUA was unavailable while the Mac was locked. Same-status return and initially allowed/denied states were verified; scene-active refresh is implemented. This does not block the verified setup, denial, skip, or continuation actions.
