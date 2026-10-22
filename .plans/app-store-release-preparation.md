# Plan

## Status

in-progress

## Date

2026-09-23

## Issues

None

## Goal

Work through the signing, free-app, screenshot-tool, and physical-iPad testing items raised after the readiness audit.

## Success Criteria

- [ ] Obtain the user's signing account and bundle ID choices; configure signing only after the chosen Team is known.
- [ ] Preserve the optional tip in a free app; settle its purchase type and product ID, then verify any app-code change.
- [x] Identify a current free screenshot tool that exports Apple-accepted iPhone and iPad sizes, with usage guidance.
- [x] Give a current, project-specific physical-iPad run and smoke-test procedure.

## Scope

Local project changes needed to align the selected bundle ID and optional tip, and to configure the selected signing Team if available; public tool research and testing instructions.

## Non-goals

Using Apple credentials, App Store Connect writes, uploads, purchases, or publication.

## Assumptions

`TaskManager.xcodeproj` remains the app's distribution source. The user's existing worktree changes must be preserved.

## Stop Conditions

- Success: Every criterion is met with evidence; signing may remain pending if the user's Team choice is unavailable.
- No progress: Two consecutive cycles without new evidence.
- Limits: Maximum six verification cycles for this chunk.
- Other: Stop dependent changes at missing user decisions or any external-write boundary.

## Approval Boundaries

- Already-authorized actions (authority source): Read-only research, local reversible project changes after the user supplies requested signing and tip choices, and local verification from the user's request to address the audit findings.
- Actions requiring confirmation: Apple account or credential access, App Store Connect writes, signed distribution, upload, submission, or publication.

## Steps

1. Ask for signing status, bundle ID, and tip intent.
2. Research free screenshot production tools against Apple's current size specifications.
3. Explain physical-iPad run and smoke test.
4. Apply local project changes implied by the user's answers and verify them.

## Progress

- [~] Step 1: The user says Apple Developer Program enrollment is absent or unknown, wants a better bundle ID, and will keep optional tips in a free app. Follow-up questions about the public app name, publisher namespace, tip type, and membership status are pending.
- [x] Step 2: Screenshot Studio selected as the free primary tool; Apple size requirements checked.
- [x] Step 3: Project-specific physical-iPad run and smoke-test procedure prepared from Apple documentation and repository feature notes.
- [ ] Step 4: Local changes pending decisions.

## Loop State

- Current cycle: 3 of 6.
- Last material observation: The user chose a free app with optional tips and asked to change the current bundle ID. Screenshot Studio 0.5.1 is freely available from its public GitHub release, exports 1320 × 2868 iPhone and 2064 × 2752 iPad PNGs, and runs locally. Apple confirms Xcode Personal Team supports on-device testing and Xcode 27 Device Hub supports cabled iPad pairing and full-resolution screenshots. The project targets iPadOS 18.1 or newer and has Pencil, notification, tab, and backup behavior to check. `xcrun devicectl list devices` timed out while CoreDeviceService initialized, so no physical device was observed.
- Next action: On the user's reply, set the chosen bundle ID and display name, align the tip product ID and type, and configure signing only if the correct Team is known; then run narrow checks and configured verification.
- Consecutive cycles without material progress: 0.
- Stop or escalation reason: Dependent project edits await the user's final public app name, publisher namespace, tip purchase type, and Apple Developer membership or Team status. Research and instructions are complete.

## Verification

- [ ] `python3 scripts/verify.py` in the repository's Python 3.11+ environment after app-code changes.
- [ ] iOS Release archive after signing-related project changes, without credential access or upload.
- [x] Apple screenshot specifications and physical-device instructions checked against official documentation.

## Open Issues

- Developer membership and Xcode sign-in status, target Team, final bundle ID, and whether the tip should be repeatable await the user. The free-app-plus-tip intent is settled.
- Screenshots themselves require current app captures, preferably from a 6.9-inch iPhone simulator and a 13-inch iPad simulator or compatible real device. The tool research is complete; asset creation is not yet requested.
