import Foundation
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let today = Date()
let task = TaskItem(startDate: today, endDate: today.addingTimeInterval(3600), recognizedText: "Sync test original")
let removed = TaskItem(startDate: today.addingTimeInterval(-86400), endDate: today.addingTimeInterval(-82800), recognizedText: "Deleted test task", preventsAutomaticCarryover: true)
let initial = PlannerState(tabs: [], tasks: [task,removed])
let store = try PlannerSyncStore(root: folder.appendingPathComponent("SyncWorkspaces"), initial: initial)
var a = store.workspace, b = store.workspace
var left = task; left.recognizedText = "Sync test version A"
var right = task; right.recognizedText = "Sync test version B"
try a.capture(PlannerState(tabs: [], tasks: [left,removed]))
try b.capture(PlannerState(tabs: [], tasks: [right,removed]))
try store.transaction {
    try $0.merge(Array(a.revisions.values))
    try $0.merge(Array(b.revisions.values))
    $0.append(task: removed, deleted: true)
}
_ = try store.archiveBeforeImport()
try PlannerSyncStore.write(store.workspace.projection, to: folder.appendingPathComponent("planner_state_v1.json"))
print("Isolated UI fixture: \(store.workspace.conflicts.count) conflict, \(store.workspace.deletedTasks.count) deleted task")
