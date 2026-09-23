# Adopt the coding agent project template

## Status

done

## Date

2026-09-22

## Issues

None

## Goal

Integrate the coding agent project template into the existing TaskManager iOS repository.

## Success Criteria

- [x] Template structure and matching agent rule files are installed without replacing existing app files or edits.
- [x] Project documentation describes the current iOS code and build path.
- [x] Local and CI verification execute a real simulator build using the shared runner.
- [x] Local pre-commit hook invokes verification with Python 3.11+.

## Scope

Add the template harness, tailored documentation, build verification, CI, and local hook. Preserve the current working tree and Git remote.

## Non-goals

Application feature changes, creating tests where none exist, publishing, and pushing.

## Assumptions

The untracked Xcode project is the intended app build target; a baseline simulator build passed on Xcode 27 before template changes.

## Stop Conditions

- Success: all criteria pass on the integrated tree.
- No progress: two consecutive cycles with no new evidence.
- Limits: eight cycles maximum for this chunk.
- Other: stop if existing work would be overwritten or verification cannot establish a usable build.

## Approval Boundaries

- Already-authorized actions (authority source): local template adoption in this named repository, requested by the user.
- Actions requiring confirmation: publishing, pushing, merging, destructive changes, access to secrets, or accepting a material risk.

## Steps

1. Copy the upstream scaffold without replacing project files.
2. Tailor project documentation and configure macOS build verification.
3. Install the local hook and verify the integrated result.

## Progress

- [x] Scaffold and documentation integration.
- [x] Local and CI verification configuration.
- [x] Hook installation and final checks.

## Loop State

- Current cycle: 4 of 8.
- Last material observation: full verification, pre-commit, and CI changed-mode simulator builds passed on the integrated tree.
- Next action: none for this adoption task; define an automated app test target in future work.
- Consecutive cycles without material progress: 0.
- Stop or escalation reason: success.

## Verification

- [x] Baseline `xcodebuild -project TaskManager.xcodeproj -scheme TaskManager -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build`: passed (2026-09-22, Xcode 27).
- [x] `.venv/bin/python3 scripts/verify.py`: build passed on Xcode 27; other phases remain disabled.
- [x] `.venv/bin/pre-commit run --files AGENTS.md scripts/verify.py scripts/run-verification.sh .project/verification.toml`: passed without activating the venv.
- [x] Original modified app file list remained unchanged; no app source or Xcode project was overwritten. Agent rule files are byte-identical; CI YAML uses `macos-latest`.
- [x] `.venv/bin/python3 scripts/verify.py --mode ci --event changed --changed-file ContentView.swift`: selected and passed simulator build.
- [x] TOML and CI YAML parsed; `.venv/` and `.build/` are ignored by Git.

## Open Issues

No automated test target is present. Simulator interaction and iPad hardware behavior are outside this scaffold adoption. GitHub Actions has not run because no commit or push was requested.
