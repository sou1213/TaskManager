# Decision

## Title

Private CloudKit sync with immutable revisions and additive backup recovery

## Date

2026-10-22

## Status

accepted

## Decision

Use CKSyncEngine on a private CloudKit custom zone. Every task/tab revision is an immutable record; its complete Codable payload is a CKAsset. Persist revisions, pending IDs, engine checkpoints, coalesced drawing drafts and account ownership in one atomic local workspace. Share one TaskManager across app windows.

## Context

The user requested iPhone/iPad sync without losing handwriting on concurrent edits, deletes or account changes, plus visible status and a clear role for existing manual backups. Real devices are currently unavailable.

## Alternatives

- Syncing the whole JSON file: independent device edits can overwrite unrelated changes.
- Last-writer-wins handwriting: silently discards one drawing.
- Migrating all storage to Core Data: adds model migration work without removing the need for an explicit handwritten-conflict/recovery policy.

## Reason

Immutable revision IDs make retries idempotent and preserve both offline branches. Deletion is monotonic for an object ID; recovery creates a fresh ID. Parents establish causality independently of device clocks, which only pick a deterministic display winner. Equivalent concurrent payloads do not prompt a false conflict; different payloads remain inspectable until explicit selection.

## Consequences

- Manual export keeps the existing backup format and includes current visible tasks/tabs. Import previews counts, archives current data in the current account's local recovery folder, and adds new identities. It never replaces the cloud dataset.
- All revisions are retained, including deleted/previous handwriting. No automatic pruning is implemented; storage can grow. Backups of active data do not include the full revision/account journal.
- Each account has a separate hashed workspace filename. Sign-out opens a fresh offline workspace. Re-enrolling offline data requires explicit consent. Prior account workspaces remain on disk and reopen only for that account.
- A cold-start account-bound workspace stays hidden until identity is verified. If verification fails, local-only work is isolated; old data is retained. This favors account isolation over displaying an unverified account cache offline.
- Data, outbox and checkpoints use atomic replacement and iOS file protection. Draw samples are durably staged and sealed after a pause, on scene transitions, and before incoming merges/account changes.
- Assets use CloudKit asset encryption; end-to-end protection depends on the user's iCloud settings. No note text, task metadata or account identifiers are placed in plaintext record fields. Local workspace JSON is protected by OS file protection, not separate app-level encryption.
- Remote physical zone/record deletion is treated as an unexpected reset, not an instruction to destroy local history. Recovery/export remains local. It requires operator review before resuming that zone.
- CloudKit enrollment is opt-in. Unsigned simulators do not construct CKContainer. Signed simulator development can explicitly opt in via an environment flag; no credentials are embedded.

## Revisit Conditions

Revisit retention/compaction after measuring large stores, or when adding collaboration, extension writers, other platforms or mandatory end-to-end encryption independent of iCloud settings.

## Related

- [Plan](../.plans/cloudkit-device-sync.md)
- [Setup and acceptance](../docs/cloudkit-sync.md)
- [Apple CKSyncEngine sample](https://github.com/apple/sample-cloudkit-sync-engine)
