# Plan

## Status

in-progress

## Date

2026-10-22

## Issues

None

## Goal

Implement private CloudKit device sync with durable conflict/deletion recovery, account isolation, visible status, and safe manual backup import.

## Success Criteria

- [x] Local changes and incoming revisions are atomically persisted before acknowledgement; offline work survives restart.
- [x] Concurrent handwriting is retained and inspectable; deletion cannot be undone by a stale device, and recovery creates a new task identity.
- [x] Account changes isolate visible data and pending uploads while preserving each workspace on disk; failed account checks never transfer ownership.
- [x] CKSyncEngine transport, assets, entitlements, and lifecycle wiring compile and report waiting/error/status accurately.
- [ ] Existing backups remain exportable/importable; import previews counts, archives current data, and adds copies without deleting existing tasks or remote history.
- [x] Deterministic multi-replica safety tests, configured verification, and local UI checks pass.
- [ ] Signed iPhone/iPad same-account, offline/conflict/delete and account-change end-to-end checks pass against a provisioned development container.

## Scope

Durable append-only revision store, CloudKit adapter, planner integration, recovery/backup/status UI, capabilities, tests and setup documentation.

## Non-goals

Public database, other-user sharing, Android/web clients, automatic revision pruning, production schema deployment, developer portal changes without explicit authority.

## Assumptions

The current JSON files remain compatibility mirrors; a versioned atomic workspace ledger becomes canonical. Immutable per-object revisions retain all versions. User-visible restore is additive, with new IDs. Unbound existing data is enrolled only after explicit enable. Cloud containers require developer provisioning; signed device access may be unavailable in this session.

## Stop Conditions

- Success: all criteria verified on the integrated state.
- No progress: two consecutive cycles without material evidence.
- Limits: maximum eight implementation/verification cycles; no reset or increase without user approval.
- Other: required provisioning or signed-device access unavailable after all independent local work is reviewable; report the remaining acceptance gap without marking done.

## Approval Boundaries

- Already-authorized actions: local implementation, build/configuration edits, isolated synthetic tests and simulator checks for requested sync/recovery feature.
- Confirmation required: developer portal/container writes, actual existing-data upload, production deployment, deletion of existing cloud data, signing into accounts, credential access, purchases, weakening checks, or expanding limits.

## Steps

Define backup/conflict/account rules; implement durable replica and recovery; add transport and UI; verify local safety and integration; perform provisioned-device acceptance if available.

## Progress

- [x] Inspect current storage, restore and project settings; explain additive backup policy.
- [x] Implement replica, account workspaces and recovery.
- [x] Integrate CloudKit and planner/status UI.
- [x] Verify local safety and build; document provisioning and device acceptance.
- [ ] Verify actual device-to-device sync.

## Loop State

- Current cycle: 8 / 8
- Last material observation: integrated app compiles; safety tests cover replica convergence, monotonic deletion, additive recovery/import, persistent account partitions/outbox, draft durability, corruption and disk failures. Audit added a startup account gate and explicit enrollment of unbound data, plus durable drawing coalescing; transport processing errors stop before future checkpoints.
- Next action: configured build and unit phases passed, as did diff check. Finish final simulator status proof and record the remaining external acceptance gaps. User confirmed that physical devices cannot be provided now; live CloudKit acceptance is deferred, never claimed complete. Isolated account gate hid account-A data, and explicit touch down/up successfully opened an empty offline workspace while retaining all seven account-A revisions. Actual PencilKit drawing was added to the offline workspace. Files export opens its native picker, but save/import controls are not exposed to the available automation while the Mac is locked. Production backup decoding and pure additive import pass; native picker round trip remains manual.
- Consecutive cycles without material progress: 0
- Stop or escalation reason: local eight-cycle limit reached after local integration verification; physical iPhone/iPad pair unavailable (user confirmed), no provisioned CloudKit end-to-end evidence. Native Files save/import controls unavailable to current automation while Mac locked. Keep task in-progress; resume with a new bounded acceptance chunk when dependencies are available.

## Verification

- [x] Pure Swift multi-replica scenarios: concurrency, stale deletes, recovery, duplicate delivery, disk reload, account partition, pending acknowledgement and additive import.
- [x] Configured `python3 scripts/verify.py`, focused source review and diff check.
- [x] Isolated simulator UI: conflict comparison/selection, deleted recovery across relaunch, cold-start account gate and new offline partition; production backup decode/additive import checked in safety harness. Native Files round trip remains unchecked.
- [ ] Signed devices: real CloudKit same-account, offline concurrency/deletion, relaunch and account switch; no success claim based only on builds/fakes.

## Open Issues

Provisioning and physical devices are not yet established. Cloud sync must remain opt-in; unsigned simulator must not instantiate CloudKit.

### Final local evidence (2026-10-22)

- Configured verification passed both build and unit phases; 38 safety checks passed, including deep revision DAG and equivalent concurrent heads. Log: `/private/tmp/planner-sync-final-verify.log`. Initial sandbox-only safety invocation could not write Swift module cache; configured run with Xcode access passed.
- `git diff --check` passed. Japanese sync UI copy lint/diff and final-hash verification ran; version wording retained after manual review because it describes saved handwriting versions.
- Final generic simulator build installed on existing iPad simulator: four existing tasks and the EFT tab/history remain; settings show sync off, recovery entry and additive-backup explanation. Browser preview retained. Screenshot: `cloudkit-settings.png` in task visualization artifacts.
- No developer-portal writes, account sign-in, existing-data cloud upload, production deployment or existing cloud deletion performed.
- Remaining acceptance: signed same-account physical-device scenarios in `docs/cloudkit-sync.md`, native export/save/import round trip and device handwriting appearance. Backups criterion and actual-device criterion remain open.
