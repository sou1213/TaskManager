# Plan

## Status

done

## Date

2026-10-22

## Issues

None

## Goal

Replace confusing Japanese revision terminology with task change history and concrete content actions.

## Success Criteria

- [x] Recovery labels explain deletion recovery and change history without standalone revision jargon.
- [x] Configured verification and Japanese copy review pass; updated simulator settings are visible.

## Scope

Japanese labels in recovery views and their settings references; corresponding current feature notes.

## Non-goals

Storage/CloudKit behavior, signed-device acceptance.

## Assumptions

The user's wording feedback authorizes a reversible UI copy correction.

## Stop Conditions

- Success: criteria have evidence.
- No progress: two cycles without new evidence.
- Limits: maximum two cycles.
- Other: unavailable build/runtime tools.

## Approval Boundaries

- Already-authorized actions: local copy changes, build and simulator preview refresh.
- Confirmation required: external writes, destructive actions, scope expansion.

## Steps

Review wording; update related labels; verify build and rendered settings.

## Progress

- [x] Inspect all recovery terminology.
- [x] Update wording and verify.

## Loop State

- Current cycle: 2 / 2
- Last material observation: the UI uses standalone 版 in navigation, comparisons and confirmations.
- Next action: none; final generic simulator build installed and settings runtime snapshot confirms corrected change-history label.
- Consecutive cycles without material progress: 0
- Stop or escalation reason: success

## Verification

- [x] Japanese copy lint and final hash review.
- [x] `python3 scripts/verify.py` and diff check.
- [x] Simulator settings show corrected label.

## Open Issues

Existing CloudKit real-device acceptance remains separate and incomplete.

Final evidence: configured build and 38 safety checks passed (`/private/tmp/recovery-labels-verify-final.log`); diff check and copy lint/hash verification passed. Warnings reviewed: intentional requested terminology replacement and actionable conflict guidance. No persistence or transport behavior changed.
