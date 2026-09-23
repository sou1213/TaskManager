# Plan

## Status

done

## Date

2026-09-23

## Issues

None

## Goal

Assess whether the current iOS app can be submitted to the App Store and identify evidence-backed blockers and remaining external checks.

## Success Criteria

- [x] Inspect release settings, app capabilities, privacy and purchase paths, store assets, and test coverage.
- [x] Run the configured verification and an unsigned iOS Release archive or record why either cannot run.
- [x] Compare submission requirements with current Apple documentation and give a ranked readiness verdict.

## Scope

Read-only app audit and local verification. This plan records findings; app code and release settings are outside scope.

## Non-goals

Changing app behavior, signing in to App Store Connect, uploading, submitting, or publishing.

## Assumptions

The Xcode project and TaskManager scheme are the distribution source. Existing working-tree changes belong to the user.

## Stop Conditions

- Success: All criteria have supported findings, including explicit unknowns that require Apple account access.
- No progress: Two consecutive cycles without new evidence.
- Limits: Maximum four verification cycles for this audit.
- Other: Stop at any external write, credential access, publish, or material risk decision.

## Approval Boundaries

- Already-authorized actions (authority source): Repository inspection and local build checks implied by the user's readiness-analysis request.
- Actions requiring confirmation: Any App Store Connect write, credential access, upload, submission, or publication.

## Steps

1. Inspect repository and release configuration.
2. Verify local build and archive.
3. Check Apple's current submission requirements and report blockers.

## Progress

- [x] Step 1: Configuration inspected.
- [x] Step 2: Simulator build and unsigned device Release archive passed.
- [x] Step 3: Compared current Apple submission requirements and prepared report.

## Loop State

- Current cycle: 3 of 4; audit complete.
- Last material observation: The unsigned Release archive passed outside the tool sandbox; archive metadata shows no Team or SigningIdentity. Current source has placeholder app name and product ID.
- Next action: Address the documented release gaps in a separate implementation task, then sign and validate a new archive and complete App Store Connect setup.
- Consecutive cycles without material progress: 0.
- Stop or escalation reason: Audit objective met. Publication readiness is not established; account configuration and device testing remain outside this audit's available evidence.

## Verification

- [x] `source .venv/bin/activate && python3 scripts/verify.py`: passed; only simulator build is enabled.
- [x] `xcodebuild ... -configuration Release -destination 'generic/platform=iOS' ... archive`: passed outside the tool sandbox with `CODE_SIGNING_ALLOWED=NO`. First attempt failed due to tool sandbox denial at the SwiftUI macro server.

## Findings

- Xcode 27 with iOS 27 SDK meets Apple's current Xcode 26 / iOS 26 minimum submission requirement.
- Archive bundle ID is `com.sou1213.TaskManager`, version `1.0` build `1`, minimum iOS `18.1`, with iPhone and iPad support. Archive `Team` and `SigningIdentity` are empty.
- Display name is `マイアプリ`, while in-app information names the product `手書き一日計画`. The tip product ID is the placeholder `com.yourapp.tip.small`; the project contains no explicit In-App Purchase capability or local StoreKit configuration.
- The 1024 × 1024 app icon is present and has no alpha channel.
- Only an unsigned simulator build runs in configured verification. There is no app test target or enabled functional, accessibility, performance, or purchase test phase. The current build was not installed or exercised on an iPhone or iPad in this audit.
- `DesignMockups/` images have dimensions that do not match Apple's required iPhone / iPad screenshot sizes. App Store Connect screenshots and metadata may exist externally but are not verifiable from the repository.
- No support or privacy policy URL is recorded in the repository. Apple requires both in App Store Connect, and its review guideline asks for an in-app contact route.
- Xcode project, assets, verification config, and CI workflow are untracked in Git, so a checkout of the current commit cannot reproduce this archive.

## Open Issues

- App Store Connect account, agreements, identifiers, products, and metadata are not visible from this repository.
