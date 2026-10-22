# CloudKit device sync

## Current acceptance status

Local replica, recovery UI and CloudKit adapter are implemented. Builds and deterministic safety tests pass. **Actual signed-device CloudKit communication is not verified.** The available physical iPad is unavailable; the user cannot provide a device pair now. Do not claim production readiness or deploy the schema based on local tests.

## Provisioning

1. In the Apple Developer team `KADLY425HC`, authorize CloudKit and Push Notifications for `com.sou1213.TaskManager`.
2. Create/associate `iCloud.com.sou1213.TaskManager` with that App ID. This is a developer-portal write and was not performed by the agent.
3. In Xcode Signing & Capabilities, confirm that the profile includes this exact container, CloudKit and APNs; Background Modes includes Remote notifications. The checked-in entitlement file supplies those requests. Debug APNs uses development; Release uses production.
4. Run a signed development build. Development schema needs `PlannerRevision` with a `payload` Asset field in custom zone `PlannerRevisions-v1`; normal development writes can initialize it. Do not deploy to Production until device acceptance passes.
5. Sign two devices into the same iCloud Apple Account, install this app, then explicitly enable sync in Settings on each. The app never asks for Apple Account credentials.

Unsigned simulator builds deliberately leave CloudKit unavailable to avoid entitlement-related CloudKit exceptions. A genuinely provisioned simulator may opt in with `PLANNER_SIGNED_SIMULATOR_CLOUDKIT=1`; this is not a substitute for real device acceptance. Visible notification permission is separate from background CloudKit push registration.

## Storage and safety

`Documents/SyncWorkspaces/active.json` points to a version-1 atomic workspace envelope. Account files use SHA-256 of the private user-record name; fresh signed-out/offline files use fresh opaque keys. Workspace files contain immutable revisions, account ownership, device ID, pending uploads, checkpoint data and an optional durable drawing draft. The previous `planner_state_v1.json` is retained as a compatibility mirror; once migrated, the workspace is canonical. Do not hand-edit that mirror to change synced data or downgrade to a mirror-only build expecting automatic ingestion.

A revision stores one full task or tab, parent IDs, author-device ID, timestamp and deletion state. Records are append-only and retries use the same revision ID. Pending IDs are removed only after a persisted acknowledgement. Incoming changes persist before UI publication. Processing/corruption/write errors stop the transport before later checkpoints can acknowledge unapplied input.

Concurrent nonidentical task heads remain available under Settings > 削除した予定・変更履歴. Selecting a version appends a merge revision; other versions stay retained. Deletion permanently hides the original object ID, including late offline edits. Recovery creates a fresh task ID; original date/drawing remain intact. Saved versions are not automatically pruned and can consume substantial local/iCloud storage.

Drawing samples are atomically staged and coalesced for 1.2 seconds before creating a new immutable revision; incoming changes, scene transitions and account changes seal drafts. OCR results check the workspace generation and exact drawing bytes before applying. Daily carryovers use a deterministic series/day ID so two updated devices do not create independent copies for the same day.

Account-bound caches are gated until account identity is verified, including cold starts. Sign-out/switch never attaches the old account's journal to the new account. Unverified/offline work stays separate and requires explicit enrollment before uploading into an account. Prior account workspaces remain on disk. Returning to the verified old account reopens its workspace. For strict isolation, a cold start without identity verification can require a separate offline workspace rather than exposing the old account cache.

Cloud payloads are CKAssets; note text is not indexed in plaintext CloudKit fields. CloudKit asset encryption and the user's Advanced Data Protection settings determine end-to-end coverage. Local files use iOS file protection. Account names in workspace files are not authentication credentials; no tokens are persisted by the app.

## Status

Settings exposes on/off/pause, work in progress, pending changes, errors, manual sync, last confirmed sync and recovery. Today shows status when enabled, in error or when conflicts need attention. A successful awaited fetch/send round trip with no pending drafts/changes updates last sync. Automatic operation completion alone is not presented as proof that every device is current. Retryable transport errors keep pending data; quota/account/schema errors remain visible.

## Backups

- Export retains versions 1–4 compatibility and writes the current active tasks and tabs using the existing ISO8601 JSON format. It is a snapshot, not the revision journal or an account archive.
- Import still validates the original format, previews counts, and requires an explicit “追加して復元” action. It archives current active data first; failure to archive stops import. It adds copied task/series/tab identities, reusing matching tab names, and preserves existing tasks. If sync is enabled, the additions synchronize normally; import does not wipe remote records.
- Pre-import archives are local to the current account/offline recovery folder and are available through ShareLink in recovery. Save the archive to Files and use the ordinary importer to add it again.
- Deleting history creates tombstones. It propagates within the account but remains recoverable. This is why backups remain useful even with sync enabled.

## Verification

On macOS with Xcode installed, build the app using the command in `README.md` and run `python3 scripts/test_sync_safety.py`. The safety suite compiles the actual store and Codable/backup-document implementations with a PencilKit rendering stub. It tests opaque drawing-byte preservation, not PencilKit recognition or real CloudKit. `tests/MakeSyncFixture.swift` creates isolated UI data via `--fixture-dir`; never point it at the real app container.

Local UI checks covered conflict comparison/selection with retained versions, deleted-task recovery with a new ID and restart persistence, account gating and a fresh offline workspace retaining the old workspace, and a real PencilKit stroke saved locally. Native export opened Files. Save/import picker controls were unavailable through the simulator snapshot and native CUA was blocked by the locked Mac, so native file-picker round trip is still manual. Pure checks use the production backup decoder and verify additive import and pre-import archive compatibility.

Before release, use disposable test data on two signed devices:

1. Enable sync on both; confirm task/tab/drawing/text/status convergence in both directions and across relaunches.
2. Go offline on both, edit the same drawing differently, reconnect in both orders; verify both versions, selection, copied recovery and duplicate-delivery idempotency.
3. Delete on one device while editing on the offline peer. Reconnect and verify no automatic resurrection; recover a new copy and verify both devices retain the original versions.
4. Force quit with a pending drawing draft, relaunch offline, then reconnect. Verify bytes and outbox survive; account-bound data remains gated until identity can be verified.
5. Exercise sign-out, account switch while running and while terminated, delayed callbacks and returning to the old account. Verify no cross-account upload, old workspaces retained, and explicit enrollment for separate offline work.
6. Test full iCloud quota, network loss, APNs denial/unavailability, device lock/file protection, disk-write failures, corrupt/unsupported envelopes, missing assets and remote zone resets. No error may erase local history or report a false full sync.
7. Export a real handwritten backup through Files; import it while sync is on and off. Confirm preview, pre-import snapshot, unchanged originals/new IDs and recovery/export of the snapshot. Check data protection and account scoping of archives.
8. Open multiple app windows and edit across them; verify the shared store does not overwrite independent journals. Inspect dark mode, large text, very long history and large drawings on hardware.

Schema/container deployment, actual account enrollment, cloud uploads and production writes were not performed in this session.
