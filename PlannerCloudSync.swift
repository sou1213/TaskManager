import SwiftUI
import CloudKit
import UIKit

@MainActor
final class PlannerCloudSync: ObservableObject {
    @Published private(set) var workspace = PlannerWorkspace()
    @Published private(set) var status = "iCloud同期はオフです"
    @Published private(set) var isEnabled = false
    @Published private(set) var isWorkspaceReady = true
    @Published private(set) var needsEnrollment = false
    @Published private(set) var isWorking = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var recoveryBackups: [URL] = []
    var onStateChanged: ((PlannerState) -> Void)?

    private var disk: PlannerSyncStore?
    private let fallback: PlannerState
    private var transport: PlannerCloudTransport?
    private var epoch = UUID()
    private var accountRequest = UUID()
    private var observers: [NSObjectProtocol] = []
    private var storageFailed = false
    private var operationErrors: [String: String] = [:]
    private var drawingFinalizeTask: Task<Void, Never>?
    static let containerID = "iCloud.com.sou1213.TaskManager"

    static var supportsCloud: Bool {
        #if targetEnvironment(simulator)
        // Unsigned simulator apps can abort inside CloudKit instead of returning an error.
        return ProcessInfo.processInfo.environment["PLANNER_SIGNED_SIMULATOR_CLOUDKIT"] == "1"
        #else
        return true
        #endif
    }

    init(initial: PlannerState, root: URL? = nil) {
        fallback = initial
        do {
            let root = root ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("SyncWorkspaces", isDirectory: true)
            disk = try PlannerSyncStore(root: root, initial: initial)
            try disk?.transaction { try $0.sealDraft() }
            isWorkspaceReady = disk?.workspace.account == nil
            if !isWorkspaceReady { status = "iCloudアカウントを確認中です" }
            refreshPublished()
        } catch {
            storageFailed = true; errorMessage = error.localizedDescription
            status = "保存データを確認してください"
        }
        isEnabled = UserDefaults.standard.bool(forKey: "planner.cloudSync.enabled")
        observers.append(NotificationCenter.default.addObserver(forName: .CKAccountChanged,
            object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.accountChanged() }
            })
        observers.append(NotificationCenter.default.addObserver(forName: .plannerCloudRemoteChange,
            object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in await self?.refreshIfNeeded() }
            })
        if isEnabled || disk?.workspace.account != nil { Task { await activate(enrollingLocal: false) } }
    }

    var currentState: PlannerState {
        guard isWorkspaceReady else { return PlannerState(tabs: [], tasks: []) }
        return disk?.workspace.projection ?? fallback
    }
    var pendingCount: Int { workspace.pending.count + (workspace.draftState == nil ? 0 : 1) }

    func saveLocal(_ state: PlannerState, drawingUpdate: Bool = false) throws {
        guard let disk, !storageFailed else { throw PlannerSyncError.unsupportedWorkspace }
        guard isWorkspaceReady else { throw PlannerSyncError.wrongAccount }
        drawingFinalizeTask?.cancel()
        if drawingUpdate {
            try state.validate()
            try disk.transaction { $0.draftState = state }
            refreshPublished()
            if isEnabled { status = "手書きを端末に保存しました・送信準備中です" }
            drawingFinalizeTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(1200)) }
                catch { return }
                self?.flushDraft()
            }
        } else {
            try disk.transaction { try $0.capture(state) }
            refreshPublished(); scheduleUpload()
        }
    }

    func flushDraft() {
        drawingFinalizeTask?.cancel(); drawingFinalizeTask = nil
        guard let disk, !storageFailed, disk.workspace.draftState != nil else { return }
        do {
            try disk.transaction { try $0.sealDraft() }
            refreshPublished(); scheduleUpload()
        } catch { storageFailed = true; stopTransport(); fail(error) }
    }

    func importBackup(_ backup: PlannerBackup) throws {
        try backup.validate()
        guard let disk, !storageFailed else { throw PlannerSyncError.unsupportedWorkspace }
        guard isWorkspaceReady else { throw PlannerSyncError.wrongAccount }
        _ = try disk.archiveBeforeImport()
        try disk.transaction { _ = try $0.importCopies(PlannerState(tabs: backup.tabs, tasks: backup.tasks)) }
        refreshPublished(); onStateChanged?(currentState); scheduleUpload()
    }

    @discardableResult
    func recover(_ revision: PlannerRevision) -> Bool {
        do {
            guard let disk, !storageFailed, var task = disk.workspace.revisions[revision.id]?.task else {
                throw PlannerSyncError.missingRevision
            }
            task.id = UUID(); task.carryoverGroupID = nil; task.carriedFromDate = nil
            task.preventsAutomaticCarryover = true
            if !currentState.tabs.contains(where: { $0.id == task.customTabID }) { task.customTabID = nil }
            try disk.transaction { $0.append(task: task) }
            refreshPublished(); onStateChanged?(currentState); scheduleUpload()
            return true
        } catch { fail(error); return false }
    }

    func useVersion(_ revision: PlannerRevision) {
        do {
            guard let disk, !storageFailed, let task = disk.workspace.revisions[revision.id]?.task,
                  !(disk.workspace.groups[task.id] ?? []).contains(where: \.deleted) else {
                throw PlannerSyncError.missingRevision
            }
            try disk.transaction { $0.append(task: task) }
            refreshPublished(); onStateChanged?(currentState); scheduleUpload()
        } catch { fail(error) }
    }

    func enable() async {
        guard Self.supportsCloud else { fail(PlannerSyncError.unavailable); return }
        isEnabled = true
        UserDefaults.standard.set(true, forKey: "planner.cloudSync.enabled")
        await activate(enrollingLocal: true, forceSync: true)
    }

    func pause() {
        flushDraft()
        isEnabled = false; UserDefaults.standard.set(false, forKey: "planner.cloudSync.enabled")
        accountRequest = UUID(); stopTransport()
        isWorking = false; status = "iCloud同期は一時停止中です"
    }

    func beginOfflineWorkspace() {
        do {
            accountRequest = UUID(); stopTransport()
            guard let disk, !storageFailed else { throw PlannerSyncError.unsupportedWorkspace }
            try disk.switchAccount(to: nil)
            isEnabled = false; UserDefaults.standard.set(false, forKey: "planner.cloudSync.enabled")
            isWorkspaceReady = true; isWorking = false; errorMessage = nil
            refreshPublished(); onStateChanged?(currentState)
            status = "端末内に保存しています"
        } catch { fail(error) }
    }

    func refreshIfNeeded() async {
        guard isEnabled || workspace.account != nil else { return }
        await activate(enrollingLocal: false, forceSync: true)
    }

    func syncNow() async { await activate(enrollingLocal: false, forceSync: true) }

    private func stopTransport() {
        epoch = UUID()
        let old = transport; transport = nil
        if let old { Task { await old.shutdown() } }
    }

    private func accountChanged() async {
        accountRequest = UUID()
        stopTransport()
        // Immediately hide the old account, even if the new account cannot yet be identified.
        do {
            if let disk, disk.workspace.account != nil {
                try disk.switchAccount(to: nil)
                isWorkspaceReady = true
                refreshPublished(); onStateChanged?(currentState)
            }
        } catch { storageFailed = true; fail(error); return }
        if isEnabled { await activate(enrollingLocal: false) }
    }

    private func activate(enrollingLocal: Bool, forceSync: Bool = false) async {
        guard Self.supportsCloud else {
            status = "実機でiCloud同期を設定してください"; isWorking = false; return
        }
        guard let disk, !storageFailed else { return }
        flushDraft()
        let request = UUID(); accountRequest = request
        status = "iCloudアカウントを確認中です"; isWorking = true
        do {
            let container = CKContainer(identifier: Self.containerID)
            let accountStatus = try await container.accountStatus()
            guard accountRequest == request else { return }
            guard accountStatus == .available else {
                stopTransport()
                if accountStatus == .noAccount || accountStatus == .restricted {
                    if disk.workspace.account != nil {
                        try disk.switchAccount(to: nil)
                        isWorkspaceReady = true
                        refreshPublished(); onStateChanged?(currentState)
                    }
                    status = "iCloudにサインインすると同期できます"
                } else { status = "iCloudを一時的に利用できません" }
                if enrollingLocal, disk.workspace.account == nil {
                    isEnabled = false; UserDefaults.standard.set(false, forKey: "planner.cloudSync.enabled")
                }
                isWorking = false
                return
            }
            let accountID = try await container.userRecordID().recordName
            guard accountRequest == request else { return }
            let changedWorkspace = disk.workspace.account != accountID
            if changedWorkspace, disk.workspace.account == nil, !enrollingLocal,
               (!disk.workspace.projection.tasks.isEmpty || !disk.workspace.projection.tabs.isEmpty) {
                stopTransport()
                needsEnrollment = true; isWorkspaceReady = true; isWorking = false
                refreshPublished()
                status = "端末内の予定をiCloudへ追加するか確認してください"
                return
            }
            let wasReady = isWorkspaceReady
            if changedWorkspace {
                stopTransport()
                try disk.switchAccount(to: accountID, enrollingLocal: enrollingLocal)
            }
            isWorkspaceReady = true; needsEnrollment = false
            refreshPublished()
            if changedWorkspace || !wasReady { onStateChanged?(currentState) }
            guard isEnabled else { isWorking = false; status = "iCloud同期は一時停止中です"; return }
            operationErrors["setup"] = nil
            errorMessage = operationErrors.values.sorted().joined(separator: "\n").nilIfEmpty
            if transport == nil {
                epoch = UUID()
                let new = PlannerCloudTransport(owner: self, epoch: epoch, account: accountID,
                    container: container, serializedState: disk.workspace.engineState)
                transport = new
                await new.start(pending: disk.workspace.pending)
                UIApplication.shared.registerForRemoteNotifications()
            }
            if forceSync, let transport {
                await transport.enqueue(disk.workspace.pending)
                await transport.synchronize()
            }
            else { scheduleUpload(); status = "同期を待っています"; isWorking = false }
        } catch {
            guard accountRequest == request else { return }
            stopTransport()
            if !isWorkspaceReady, disk.workspace.account != nil {
                do {
                    try disk.switchAccount(to: nil)
                    isWorkspaceReady = true
                    refreshPublished(); onStateChanged?(currentState)
                } catch { storageFailed = true }
            }
            if enrollingLocal, disk.workspace.account == nil {
                isEnabled = false; UserDefaults.standard.set(false, forKey: "planner.cloudSync.enabled")
            }
            operationErrors["setup"] = error.localizedDescription
            fail(error)
        }
    }

    private func scheduleUpload() {
        guard isEnabled, let transport, !storageFailed else { return }
        let pending = workspace.pending
        status = pending.isEmpty ? "変更の確認を待っています" : "\(pending.count)件の変更を送信待ちです"
        Task { await transport.enqueue(pending) }
    }

    fileprivate func isCurrent(_ token: UUID, account: String) -> Bool {
        epoch == token && workspace.account == account && isEnabled && !storageFailed
    }

    fileprivate func outgoing(_ token: UUID, account: String) -> [UUID: PlannerRevision]? {
        guard isCurrent(token, account: account) else { return nil }
        return workspace.revisions.filter { workspace.pending.contains($0.key) }
    }

    fileprivate func receive(_ revisions: [PlannerRevision], token: UUID, account: String) throws {
        guard isCurrent(token, account: account), let disk else { throw PlannerSyncError.wrongAccount }
        do {
            try disk.transaction { try $0.merge(revisions) }
            refreshPublished(); onStateChanged?(currentState); scheduleUpload()
        } catch { storageFailed = true; stopTransport(); fail(error); throw error }
    }

    fileprivate func acknowledge(_ ids: Set<UUID>, token: UUID, account: String) throws {
        guard isCurrent(token, account: account), let disk else { throw PlannerSyncError.wrongAccount }
        do {
            try disk.transaction { $0.pending.subtract(ids) }
            refreshPublished()
        } catch { storageFailed = true; stopTransport(); fail(error); throw error }
    }

    fileprivate func checkpoint(_ data: Data, token: UUID, account: String) throws {
        guard isCurrent(token, account: account), let disk else { throw PlannerSyncError.wrongAccount }
        do { try disk.transaction { $0.engineState = data } }
        catch { storageFailed = true; stopTransport(); fail(error); throw error }
    }

    fileprivate func operationStarted(token: UUID, account: String, scope: String) {
        guard isCurrent(token, account: account) else { return }
        operationErrors[scope] = nil
        errorMessage = operationErrors.values.sorted().joined(separator: "\n").nilIfEmpty
        isWorking = true; status = errorMessage == nil ? "iCloudと同期中です" : "同期を完了できませんでした"
    }

    fileprivate func operationFinished(token: UUID, account: String) {
        guard isCurrent(token, account: account) else { return }
        isWorking = false
        guard errorMessage == nil else { return }
        status = workspace.pending.isEmpty ? "同期処理が終了しました" : "\(workspace.pending.count)件の変更を送信待ちです"
    }

    fileprivate func confirmedRoundTrip(token: UUID, account: String) {
        guard isCurrent(token, account: account), errorMessage == nil,
              workspace.pending.isEmpty, workspace.draftState == nil, let disk else { return }
        do {
            try disk.transaction { $0.lastSync = Date() }
            refreshPublished(); status = "iCloudとの同期を確認しました"; isWorking = false
        } catch { storageFailed = true; stopTransport(); fail(error) }
    }

    fileprivate func transportFailed(_ error: Error, token: UUID, account: String, scope: String = "send") {
        guard isCurrent(token, account: account) else { return }
        operationErrors[scope] = error.localizedDescription
        fail(error)
    }

    fileprivate func processingFailed(_ error: Error, token: UUID, account: String) {
        guard isCurrent(token, account: account) else { return }
        stopTransport(); fail(error)
    }

    private func refreshPublished() {
        if let disk {
            guard isWorkspaceReady else {
                workspace = PlannerWorkspace(); recoveryBackups = []; return
            }
            workspace = disk.workspace
            recoveryBackups = ((try? FileManager.default.contentsOfDirectory(at: disk.recoveryFolder,
                includingPropertiesForKeys: [.creationDateKey])) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
    }

    private func fail(_ error: Error) {
        isWorking = false; status = "同期を完了できませんでした"
        errorMessage = error.localizedDescription
    }
}

private actor PlannerCloudTransport: CKSyncEngineDelegate {
    private weak var owner: PlannerCloudSync?
    private let epoch: UUID
    private let account: String
    private let container: CKContainer
    private var serializedState: Data?
    private var engine: CKSyncEngine?
    private var applyingFetch = false
    private var deferredCheckpoint: Data?
    private let zoneID = CKRecordZone.ID(zoneName: "PlannerRevisions-v1", ownerName: CKCurrentUserDefaultName)
    private let assetFolder: URL

    init(owner: PlannerCloudSync, epoch: UUID, account: String, container: CKContainer, serializedState: Data?) {
        self.owner = owner; self.epoch = epoch; self.account = account; self.container = container
        self.serializedState = serializedState
        assetFolder = FileManager.default.temporaryDirectory.appendingPathComponent("planner-cloud-assets-" + epoch.uuidString)
    }

    func start(pending: Set<UUID>) async {
        do {
            let state = try serializedState.map { try JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) }
            var configuration = CKSyncEngine.Configuration(database: container.privateCloudDatabase,
                stateSerialization: state, delegate: self)
            configuration.automaticallySync = true
            let engine = CKSyncEngine(configuration); self.engine = engine
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
            enqueue(pending)
        } catch { await owner?.transportFailed(error, token: epoch, account: account) }
    }

    func shutdown() { engine = nil }

    func enqueue(_ ids: Set<UUID>) {
        engine?.state.add(pendingRecordZoneChanges: ids.map { .saveRecord(CKRecord.ID(recordName: $0.uuidString, zoneID: zoneID)) })
    }

    func synchronize() async {
        guard let engine else { return }
        do { try await engine.fetchChanges() }
        catch { await owner?.transportFailed(error, token: epoch, account: account, scope: "fetch"); return }
        do {
            try await engine.sendChanges()
            await owner?.confirmedRoundTrip(token: epoch, account: account)
        } catch { await owner?.transportFailed(error, token: epoch, account: account) }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext,
                                   syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard let revisions = await owner?.outgoing(epoch, account: account) else { return nil }
        do {
            try FileManager.default.createDirectory(at: assetFolder, withIntermediateDirectories: true)
            var records: [CKRecord.ID: CKRecord] = [:]
            let changes = Array(syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }.prefix(200))
            let ids = Set(changes.compactMap { change -> UUID? in
                if case .saveRecord(let id) = change { return UUID(uuidString: id.recordName) }
                return nil
            })
            for (id, revision) in revisions where ids.contains(id) {
                let recordID = CKRecord.ID(recordName: id.uuidString, zoneID: zoneID)
                let url = assetFolder.appendingPathComponent(id.uuidString + ".json")
                try PlannerSyncStore.write(revision, to: url)
                let record = CKRecord(recordType: "PlannerRevision", recordID: recordID)
                // Assets use CloudKit's encrypted asset storage; no handwriting/OCR is put in clear text fields.
                record["payload"] = CKAsset(fileURL: url)
                records[recordID] = record
            }
            let preparedRecords = records
            return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { id in
                if let record = preparedRecords[id] { return record }
                syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)])
                return nil
            }
        } catch { await owner?.transportFailed(error, token: epoch, account: account); return nil }
    }

    private func decode(_ record: CKRecord) throws -> PlannerRevision {
        guard record.recordID.zoneID == zoneID, record.recordType == "PlannerRevision",
              let asset = record["payload"] as? CKAsset, let url = asset.fileURL else {
            throw PlannerSyncError.invalidRevision
        }
        let revision = try JSONDecoder().decode(PlannerRevision.self, from: Data(contentsOf: url))
        guard revision.id.uuidString == record.recordID.recordName else { throw PlannerSyncError.invalidRevision }
        try revision.validate()
        return revision
    }

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        guard await owner?.isCurrent(epoch, account: account) == true else { return }
        do {
            switch event {
            case .stateUpdate(let event):
                let data = try JSONEncoder().encode(event.stateSerialization)
                if applyingFetch { deferredCheckpoint = data }
                else { try await owner?.checkpoint(data, token: epoch, account: account) }
            case .accountChange(let event):
                if case .signIn(let currentUser) = event.changeType {
                    // Recheck the engine's identity too: the account may change after our initial lookup.
                    if currentUser.recordName != account {
                        await owner?.accountChangedFromTransport(token: epoch, account: account)
                    }
                } else {
                    await owner?.accountChangedFromTransport(token: epoch, account: account)
                }
            case .fetchedRecordZoneChanges(let event):
                applyingFetch = true
                let incoming = try event.modifications.map { try decode($0.record) }
                try await owner?.receive(incoming, token: epoch, account: account)
                // Physical cloud deletions are not propagated: append-only local revisions remain recoverable.
                if !event.deletions.isEmpty { throw PlannerSyncError.invalidRevision }
                applyingFetch = false
                if let data = deferredCheckpoint {
                    deferredCheckpoint = nil
                    try await owner?.checkpoint(data, token: epoch, account: account)
                }
            case .fetchedDatabaseChanges(let event):
                if !event.deletions.isEmpty { throw PlannerSyncError.invalidRevision }
            case .sentRecordZoneChanges(let event):
                var acknowledged = Set(event.savedRecords.compactMap { UUID(uuidString: $0.recordID.recordName) })
                for failure in event.failedRecordSaves {
                    if failure.error.code == .serverRecordChanged, let server = failure.error.serverRecord {
                        let remote = try decode(server)
                        guard let local = await owner?.outgoing(epoch, account: account)?[remote.id], local == remote else {
                            throw PlannerSyncError.invalidRevision
                        }
                        acknowledged.insert(remote.id)
                        syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(server.recordID)])
                    } else if failure.error.code == .zoneNotFound {
                        syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
                        syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(failure.record.recordID)])
                    } else { await owner?.transportFailed(failure.error, token: epoch, account: account) }
                }
                try await owner?.acknowledge(acknowledged, token: epoch, account: account)
                for id in acknowledged {
                    try? FileManager.default.removeItem(at: assetFolder.appendingPathComponent(id.uuidString + ".json"))
                }
            case .willFetchChanges:
                await owner?.operationStarted(token: epoch, account: account, scope: "fetch")
            case .willSendChanges:
                await owner?.operationStarted(token: epoch, account: account, scope: "send")
            case .didFetchRecordZoneChanges(let event):
                if let error = event.error {
                    await owner?.transportFailed(error, token: epoch, account: account, scope: "fetch")
                }
            case .sentDatabaseChanges(let event):
                for failure in event.failedZoneSaves {
                    await owner?.transportFailed(failure.error, token: epoch, account: account)
                }
            case .didFetchChanges, .didSendChanges:
                await owner?.operationFinished(token: epoch, account: account)
            case .willFetchRecordZoneChanges:
                break
            @unknown default: break
            }
        } catch {
            applyingFetch = false; deferredCheckpoint = nil
            await owner?.processingFailed(error, token: epoch, account: account)
        }
    }
}

extension PlannerCloudSync {
    fileprivate func accountChangedFromTransport(token: UUID, account: String) async {
        guard isCurrent(token, account: account) else { return }
        await accountChanged()
    }
}

extension Notification.Name {
    static let plannerCloudRemoteChange = Notification.Name("planner.cloud.remoteChange")
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
