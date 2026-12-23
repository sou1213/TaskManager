import Foundation

var checks = 0
func check(_ condition: @autoclosure () throws -> Bool, _ name: String) throws {
    guard try condition() else { print("FAIL: \(name)"); exit(1) }
    checks += 1; print("PASS: \(name)")
}
func expectFailure(_ name: String, _ operation: () throws -> Void) throws {
    do { try operation() } catch { checks += 1; print("PASS: \(name)"); return }
    print("FAIL: \(name) did not throw"); exit(1)
}

// Keep wire keys literal so a change to the encoder cannot hide a compatibility break.
let legacyStateJSON = Data("""
{
    "version": 1, "tabs": [],
    "tasks": [{
        "id": "914EECC5-BE34-4724-AF04-B22602447C67", "drawingData": "AQID",
        "isCompleted": false, "isImportant": true, "startDate": 0, "endDate": 3600,
        "height": 120, "recognizedText": "legacy"
    }]
}
""".utf8)
let legacyState = try JSONDecoder().decode(PlannerState.self, from: legacyStateJSON)
try legacyState.validate()
let migrated = legacyState.migratedToCurrentVersion
let reloaded = try JSONDecoder().decode(PlannerState.self, from: JSONEncoder().encode(migrated))
try check(reloaded.version == PlannerState.supportedVersion && reloaded.tasks == legacyState.tasks
          && reloaded.tasks.first?.drawingData == Data([1, 2, 3]), "legacy state survives migration and reload")

let legacyBackupJSON = Data(#"{"version":1,"createdAt":"2023-11-14T22:13:20Z","tasks":[]}"#.utf8)
let legacyBackup = try PlannerBackupDocument.decode(legacyBackupJSON)
try check(legacyBackup.version == 1 && legacyBackup.tabs.isEmpty, "backup without tabs is still readable")
try expectFailure("malformed backup JSON rejected") {
    _ = try PlannerBackupDocument.decode(Data("{".utf8))
}

let root = FileManager.default.temporaryDirectory.appendingPathComponent("sync-safety-" + UUID().uuidString)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root) }
let tab = CustomTaskTab(name: "Work")
let task = TaskItem(drawingData: Data([1,2,3]), startDate: Date(timeIntervalSince1970: 1700000000),
                    endDate: Date(timeIntervalSince1970: 1700003600), recognizedText: "initial", customTabID: tab.id)
let initial = PlannerState(tabs: [tab], tasks: [task])
var base = PlannerWorkspace(); try base.capture(initial); base.pending = []
var a = base, b = base
a.deviceID = UUID(); b.deviceID = UUID()
var penA = task; penA.drawingData = Data([4,5]); penA.recognizedText = "pen A"
var penB = task; penB.drawingData = Data([6,7]); penB.recognizedText = "pen B"
try a.capture(PlannerState(tabs: [tab], tasks: [penA]))
try b.capture(PlannerState(tabs: [tab], tasks: [penB]))
try a.merge(Array(b.revisions.values)); try b.merge(Array(a.revisions.values))
try check(a.conflicts.count == 1 && a.conflicts[0].count == 2, "two concurrent handwriting heads retained")
try check(Set(a.taskVersions.compactMap { $0.task?.drawingData }) == Set([task.drawingData, penA.drawingData, penB.drawingData]), "all handwriting bytes preserved")
try check(a.projection.tasks == b.projection.tasks, "replicas converge regardless of delivery order")
let before = a.revisions.count
try a.merge(Array(b.revisions.values))
try check(a.revisions.count == before, "duplicate delivery is idempotent")
var continued = a.projection.tasks[0]; continued.recognizedText = "continued editing"
try a.capture(PlannerState(tabs: [tab], tasks: [continued]))
try check(a.conflicts.count == 1, "ordinary editing does not silently resolve the other head")
a.append(task: penB)
try check(a.conflicts.isEmpty && a.taskVersions.count >= 5, "explicit selection resolves heads without deleting versions")
var equivalentA = base, equivalentB = base
var equivalent = task; equivalent.recognizedText = "same offline edit"
try equivalentA.capture(PlannerState(tabs: [tab], tasks: [equivalent]))
try equivalentB.capture(PlannerState(tabs: [tab], tasks: [equivalent]))
try equivalentA.merge(Array(equivalentB.revisions.values))
try check(equivalentA.conflicts.isEmpty, "identical concurrent content does not create a false conflict")
equivalent.recognizedText = "next real edit"
try equivalentA.capture(PlannerState(tabs: [tab], tasks: [equivalent]))
try check(equivalentA.conflicts.isEmpty, "editing equivalent heads consumes both without a false conflict")
var deletion = base, stale = base
try deletion.capture(PlannerState(tabs: [tab], tasks: []))
try stale.capture(PlannerState(tabs: [tab], tasks: [penB]))
try deletion.merge(Array(stale.revisions.values)); try stale.merge(Array(deletion.revisions.values))
try check(deletion.projection.tasks.isEmpty && stale.projection.tasks.isEmpty, "delete beats concurrent stale edit on both replicas")
try deletion.capture(initial)
try check(deletion.projection.tasks.isEmpty, "reusing deleted ID cannot resurrect it")
try check(!deletion.deletedTasks.isEmpty, "deleted content remains recoverable")
_ = try deletion.importCopies(initial)
try check(deletion.projection.tasks.count == 1 && deletion.projection.tasks[0].id != task.id, "restore uses a fresh identity")

let store = try PlannerSyncStore(root: root.appendingPathComponent("store"), initial: initial)
try store.switchAccount(to: "account-A", enrollingLocal: true)
try store.transaction { try $0.capture(PlannerState(tabs: [tab], tasks: [penA])); $0.engineState = Data([9,8]) }
let pendingA = store.workspace.pending
let aFile = store.fileURL
try store.switchAccount(to: "account-B")
try check(store.workspace.projection.tasks.isEmpty && store.workspace.pending.isEmpty, "different account starts empty with no inherited uploads")
var bTask = task; bTask.id = UUID(); bTask.recognizedText = "only B"
try store.transaction { try $0.capture(PlannerState(tabs: [], tasks: [{ var x = bTask; x.customTabID = nil; return x }()])) }
try store.switchAccount(to: "account-A")
try check(store.workspace.projection.tasks[0].recognizedText == "pen A", "returning account restores its own workspace")
try check(store.workspace.pending == pendingA && store.workspace.engineState == Data([9,8]), "pending changes and engine state stay with account")
let reopened = try PlannerSyncStore(root: root.appendingPathComponent("store"), initial: PlannerState(tabs: [], tasks: []))
try check(reopened.workspace.pending == pendingA && reopened.fileURL == aFile, "disk reload keeps canonical workspace and pending journal")
try store.switchAccount(to: nil)
try check(store.workspace.account == nil && store.workspace.projection.tasks.isEmpty, "sign-out opens a fresh offline workspace")
var offlineTask = task; offlineTask.id = UUID(); offlineTask.customTabID = nil
try store.transaction { try $0.capture(PlannerState(tabs: [], tasks: [offlineTask])) }
let offlineFile = store.fileURL
try store.switchAccount(to: "account-A", enrollingLocal: true)
try check(store.workspace.projection.tasks.count == 2, "explicit enrollment merges offline work into an existing account")
try check(FileManager.default.fileExists(atPath: offlineFile.path), "unbound workspace is retained during enrollment")
let ack = store.workspace.pending.first!
try store.transaction { $0.pending.remove(ack) }
let ackReload = try PlannerSyncStore(root: root.appendingPathComponent("store"), initial: initial)
try check(!ackReload.workspace.pending.contains(ack), "only acknowledged revisions leave durable outbox")
let draftStore = try PlannerSyncStore(root: root.appendingPathComponent("drafts"), initial: initial)
let revCount = draftStore.workspace.revisions.count
try draftStore.transaction { $0.draftState = PlannerState(tabs: [tab], tasks: [penA]) }
let draftReload = try PlannerSyncStore(root: root.appendingPathComponent("drafts"), initial: initial)
try check(draftReload.workspace.projection.tasks[0].drawingData == penA.drawingData, "unsealed handwriting survives restart")
try check(draftReload.workspace.revisions.count == revCount, "drawing events coalesce without creating cloud versions per sample")
try draftReload.transaction { try $0.merge(Array(stale.revisions.values.filter { !$0.deleted })) }
try check(draftReload.workspace.taskVersions.contains { $0.task?.drawingData == penA.drawingData }, "incoming changes seal and preserve local draft first")
let importStore = try PlannerSyncStore(root: root.appendingPathComponent("imports"), initial: initial)
let archive = try importStore.archiveBeforeImport()
let archived = try PlannerBackupDocument.decode(Data(contentsOf: archive))
try archived.validate()
try check(archived.tasks[0].drawingData == task.drawingData, "pre-import archive uses existing ISO8601 backup format")
try importStore.transaction { _ = try $0.importCopies(initial) }
try check(importStore.workspace.projection.tasks.count == 2, "backup import preserves existing task and adds a copy")
try check(importStore.workspace.projection.tabs.count == 1, "backup import reuses matching tab without duplicate name")
try check(importStore.workspace.projection.tasks.contains { $0.id == task.id }, "original identity survives import")
var bad = Array(base.revisions.values).first!
bad.parents = [bad.id]
try expectFailure("self-parent revision rejected") { try importStore.transaction { try $0.merge([bad]) } }
var changed = Array(importStore.workspace.revisions.values).first!
try check(importStore.workspace.revisions[changed.id] != nil, "collision test targets an existing revision")
changed.deleted.toggle()
try expectFailure("same revision ID with different content rejected") { try importStore.transaction { try $0.merge([changed]) } }
var cycle1 = Array(base.revisions.values).first { $0.task != nil }!
cycle1.id = UUID()
var cycle2 = cycle1; cycle2.id = UUID(); cycle1.parents = [cycle2.id]; cycle2.parents = [cycle1.id]
try expectFailure("causal cycle rejected") { try importStore.transaction { try $0.merge([cycle1,cycle2]) } }
var deep = PlannerWorkspace()
var parent: UUID?
var chain: [PlannerRevision] = []
for _ in 0..<2500 {
    let revision = PlannerRevision(id: UUID(), objectID: task.id, parents: parent.map { Set([$0]) } ?? [],
        deviceID: UUID(), createdAt: Date(), task: task, tab: nil, deleted: false)
    parent = revision.id; chain.append(revision)
}
try deep.merge(chain.reversed())
try check(deep.revisions.count == 2500 && deep.projection.tasks.count == 1, "deep reversed revision history loads without recursive stack growth")
let beforeFailure = importStore.workspace.revisions.count
let moved = root.appendingPathComponent("moved-imports")
try FileManager.default.moveItem(at: importStore.root, to: moved)
try Data([1]).write(to: importStore.root)
try expectFailure("disk-write failure surfaced") { try importStore.transaction { $0.append(task: penB) } }
try check(importStore.workspace.revisions.count == beforeFailure, "failed transaction does not change in-memory committed state")
try FileManager.default.removeItem(at: importStore.root)
try FileManager.default.moveItem(at: moved, to: importStore.root)
let afterFailure = try PlannerSyncStore(root: importStore.root, initial: initial)
try check(afterFailure.workspace.revisions.count == beforeFailure, "failed transaction preserves previous disk data")
let pointer = root.appendingPathComponent("store/active.json")
try Data("bad json".utf8).write(to: pointer)
try expectFailure("corrupt workspace pointer fails closed without replacing data") { _ = try PlannerSyncStore(root: root.appendingPathComponent("store"), initial: initial) }
var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
let day = Date(timeIntervalSince1970: 1800000000)
try check(UUID.plannerCarryover(series: task.id, day: day, calendar: calendar) == UUID.plannerCarryover(series: task.id, day: day, calendar: calendar), "same carryover series/day has stable cross-device identity")
try check(UUID.plannerCarryover(series: task.id, day: day, calendar: calendar) != UUID.plannerCarryover(series: task.id, day: day.addingTimeInterval(86400), calendar: calendar), "different carryover days have distinct identity")
print("\(checks) safety checks passed")
