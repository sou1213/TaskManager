import Foundation
import CryptoKit

/// Immutable revisions make retries idempotent and preserve both sides of offline edits.
struct PlannerRevision: Codable, Identifiable, Hashable {
    var id: UUID
    var objectID: UUID
    var parents: Set<UUID>
    var deviceID: UUID
    var createdAt: Date
    var task: TaskItem?
    var tab: CustomTaskTab?
    var deleted: Bool

    func validate() throws {
        guard !parents.contains(id), (task != nil) != (tab != nil),
              task?.id == objectID || tab?.id == objectID else { throw PlannerSyncError.invalidRevision }
        if let task {
            guard task.height.isFinite, task.height > 0, task.endDate >= task.startDate,
                  task.notificationLeadMinutes.map({ (0...1440).contains($0) }) ?? true else {
                throw PlannerSyncError.invalidRevision
            }
        }
        if let tab {
            guard !tab.name.isEmpty, tab.name == CustomTaskTab.normalizedName(tab.name),
                  tab.name.count <= CustomTaskTab.maximumNameLength else { throw PlannerSyncError.invalidRevision }
        }
    }
}

struct PlannerWorkspace: Codable {
    var version = 1
    var account: String?
    var deviceID = UUID()
    var revisions: [UUID: PlannerRevision] = [:]
    var pending: Set<UUID> = []
    var engineState: Data?
    var lastSync: Date?
    var draftState: PlannerState?

    var groups: [UUID: [PlannerRevision]] { Dictionary(grouping: revisions.values, by: \.objectID) }

    func heads(_ versions: [PlannerRevision]) -> [PlannerRevision] {
        let parents = Set(versions.flatMap(\.parents))
        return versions.filter { !parents.contains($0.id) }.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.id.uuidString > $1.id.uuidString
        }
    }

    var projection: PlannerState { draftState ?? committedState }

    private var committedState: PlannerState {
        let live = groups.values.filter { !$0.contains(where: \.deleted) }.compactMap { heads($0).first }
        // Concurrently created/renamed tabs may share a name. Preserve IDs and disambiguate display names.
        var names = Set<String>()
        var tabs = live.compactMap(\.tab).sorted { $0.id.uuidString < $1.id.uuidString }
        for index in tabs.indices {
            let original = tabs[index].name
            var candidate = original
            var suffix = 2
            while !names.insert(CustomTaskTab.comparisonKey(for: candidate)).inserted {
                let tail = " (\(suffix))"
                candidate = String(original.prefix(max(1, CustomTaskTab.maximumNameLength - tail.count))) + tail
                suffix += 1
            }
            tabs[index].name = candidate
        }
        let tabIDs = Set(tabs.map(\.id))
        let tasks = live.compactMap(\.task).map { original in
            var task = original
            if let id = task.customTabID, !tabIDs.contains(id) { task.customTabID = nil }
            return task
        }.sorted { $0.id.uuidString < $1.id.uuidString }
        return PlannerState(tabs: tabs, tasks: tasks)
    }

    var conflicts: [[PlannerRevision]] {
        groups.values.filter { !$0.contains(where: \.deleted) }.map(heads)
            .filter { $0.count > 1 && Set($0.compactMap(\.task)).count > 1 }
            .sorted { $0[0].objectID.uuidString < $1[0].objectID.uuidString }
    }

    var deletedTasks: [PlannerRevision] {
        groups.values.filter { $0.contains(where: \.deleted) }
            .compactMap { versions in versions.filter { $0.task != nil }.sorted { $0.createdAt > $1.createdAt }.first }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var taskVersions: [PlannerRevision] {
        revisions.values.filter { !$0.deleted && $0.task != nil }.sorted { $0.createdAt > $1.createdAt }
    }

    mutating func append(task: TaskItem? = nil, tab: CustomTaskTab? = nil, deleted: Bool = false,
                         parents: Set<UUID>? = nil) {
        guard let objectID = task?.id ?? tab?.id else { return }
        let revision = PlannerRevision(id: UUID(), objectID: objectID,
            parents: parents ?? Set(heads(groups[objectID] ?? []).map(\.id)),
            deviceID: deviceID, createdAt: Date(), task: task, tab: tab, deleted: deleted)
        revisions[revision.id] = revision
        pending.insert(revision.id)
    }

    mutating func capture(_ state: PlannerState) throws {
        try state.validate()
        guard Set(state.tasks.map(\.id)).isDisjoint(with: Set(state.tabs.map(\.id))) else {
            throw PlannerSyncError.invalidRevision
        }
        let old = committedState
        draftState = nil
        let newTasks = Dictionary(uniqueKeysWithValues: state.tasks.map { ($0.id, $0) })
        let oldTasks = Dictionary(uniqueKeysWithValues: old.tasks.map { ($0.id, $0) })
        let newTabs = Dictionary(uniqueKeysWithValues: state.tabs.map { ($0.id, $0) })
        let oldTabs = Dictionary(uniqueKeysWithValues: old.tabs.map { ($0.id, $0) })
        for task in state.tasks where oldTasks[task.id] != task {
            // A stale writer cannot revive an ID that has ever been deleted.
            guard !(groups[task.id] ?? []).contains(where: \.deleted) else { continue }
            let currentHeads = heads(groups[task.id] ?? [])
            let equivalent = currentHeads.filter { $0.task == currentHeads.first?.task }
            append(task: task, parents: Set(equivalent.map(\.id)))
        }
        for task in old.tasks where newTasks[task.id] == nil { append(task: task, deleted: true) }
        for tab in state.tabs where oldTabs[tab.id] != tab {
            guard !(groups[tab.id] ?? []).contains(where: \.deleted) else { continue }
            append(tab: tab)
        }
        for tab in old.tabs where newTabs[tab.id] == nil { append(tab: tab, deleted: true) }
    }

    mutating func sealDraft() throws {
        if let draft = draftState { try capture(draft) }
    }

    mutating func merge(_ incoming: [PlannerRevision]) throws {
        try sealDraft()
        for revision in incoming {
            try revision.validate()
            if let old = revisions[revision.id], old != revision { throw PlannerSyncError.invalidRevision }
            revisions[revision.id] = revision
        }
        for revision in revisions.values {
            guard revisions[revision.id] == revision else { throw PlannerSyncError.invalidRevision }
            for parent in revision.parents {
                if let value = revisions[parent], (value.objectID != revision.objectID || (value.task != nil) != (revision.task != nil)) {
                    throw PlannerSyncError.invalidRevision
                }
            }
        }
        // Iterative cycle detection avoids a deep recursion stack for years of retained versions.
        var indegree: [UUID: Int] = [:]
        var children: [UUID: [UUID]] = [:]
        for revision in revisions.values {
            let knownParents = revision.parents.filter { revisions[$0] != nil }
            indegree[revision.id] = knownParents.count
            for parent in knownParents { children[parent, default: []].append(revision.id) }
        }
        var queue = indegree.filter { $0.value == 0 }.map(\.key)
        var cursor = 0
        while cursor < queue.count {
            let parent = queue[cursor]; cursor += 1
            for child in children[parent] ?? [] {
                indegree[child, default: 0] -= 1
                if indegree[child] == 0 { queue.append(child) }
            }
        }
        guard cursor == revisions.count else { throw PlannerSyncError.invalidRevision }
    }

    /// Restore/import always uses fresh identities, including series and tab relationships.
    mutating func importCopies(_ state: PlannerState) throws -> Int {
        try state.validate()
        try sealDraft()
        let existing = projection
        var tabMap: [UUID: UUID] = [:]
        for old in state.tabs {
            if let same = existing.tabs.first(where: {
                CustomTaskTab.comparisonKey(for: $0.name) == CustomTaskTab.comparisonKey(for: old.name)
            }) { tabMap[old.id] = same.id }
            else {
                var tab = old; tab.id = UUID(); tabMap[old.id] = tab.id; append(tab: tab)
            }
        }
        var seriesMap: [UUID: UUID] = [:]
        for original in state.tasks { seriesMap[original.seriesID] = UUID() }
        for original in state.tasks {
            var task = original
            task.id = UUID()
            task.carryoverGroupID = seriesMap[original.seriesID]
            task.customTabID = original.customTabID.flatMap { tabMap[$0] }
            append(task: task)
        }
        return state.tasks.count
    }
}

enum PlannerSyncError: LocalizedError {
    case invalidRevision, unsupportedWorkspace, unavailable, wrongAccount, missingRevision
    var errorDescription: String? {
        switch self {
        case .invalidRevision: return "同期データを検証できませんでした。端末のデータは残っています。"
        case .unsupportedWorkspace: return "保存データの形式を読み込めません。アプリを更新してください。"
        case .unavailable: return "iCloud同期には、CloudKitを設定して署名した実機用アプリが必要です。"
        case .wrongAccount: return "iCloudアカウントを確認できません。端末のデータは送信していません。"
        case .missingRevision: return "保存した版が見つかりません。"
        }
    }
}

/// All durable changes replace one envelope atomically, including its pending-upload journal.
final class PlannerSyncStore {
    let root: URL
    private(set) var workspace: PlannerWorkspace
    private(set) var fileURL: URL

    init(root: URL, initial: PlannerState) throws {
        self.root = root
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let pointer = root.appendingPathComponent("active.json")
        let key: String
        if FileManager.default.fileExists(atPath: pointer.path) {
            key = try JSONDecoder().decode(String.self, from: Data(contentsOf: pointer))
            guard key == "local" || (key.count == 64 && key.allSatisfy(\.isHexDigit)) else {
                throw PlannerSyncError.invalidRevision
            }
        } else { key = "local" }
        fileURL = root.appendingPathComponent(key + ".json")
        if FileManager.default.fileExists(atPath: fileURL.path) {
            workspace = try Self.read(fileURL)
        } else {
            // Missing a previously active account file is an error, never an invitation to re-upload a mirror.
            guard key == "local", !FileManager.default.fileExists(atPath: pointer.path) else {
                throw PlannerSyncError.invalidRevision
            }
            workspace = PlannerWorkspace()
            try workspace.capture(initial)
            try Self.write(workspace, to: fileURL)
            try Self.write(key, to: pointer)
        }
    }

    static func key(for account: String?) -> String {
        account.map { SHA256.hash(data: Data($0.utf8)).map { String(format: "%02x", $0) }.joined() } ?? "local"
    }

    static func read(_ url: URL) throws -> PlannerWorkspace {
        let value = try JSONDecoder().decode(PlannerWorkspace.self, from: Data(contentsOf: url))
        guard value.version == 1 else { throw PlannerSyncError.unsupportedWorkspace }
        var checked = PlannerWorkspace(); try checked.merge(Array(value.revisions.values))
        guard value.pending.isSubset(of: Set(value.revisions.keys)) else { throw PlannerSyncError.invalidRevision }
        guard value.revisions.allSatisfy({ $0.key == $0.value.id }) else { throw PlannerSyncError.invalidRevision }
        if let account = value.account,
           url.deletingPathExtension().lastPathComponent != Self.key(for: account) {
            throw PlannerSyncError.wrongAccount
        }
        try value.projection.validate()
        return value
    }

    static func write<T: Encodable>(_ value: T, to url: URL, isoDates: Bool = false) throws {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        if isoDates { encoder.dateEncodingStrategy = .iso8601 }
        let data = try encoder.encode(value)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }

    func transaction(_ body: (inout PlannerWorkspace) throws -> Void) throws {
        var next = workspace
        try body(&next)
        try next.projection.validate()
        try Self.write(next, to: fileURL)
        workspace = next
    }

    /// First enrollment is explicit. Later accounts always start in their own workspace.
    func switchAccount(to account: String?, enrollingLocal: Bool = false) throws {
        guard workspace.account != account else { return }
        try transaction { try $0.sealDraft() }
        let key = account == nil ? Self.key(for: "offline:" + UUID().uuidString) : Self.key(for: account)
        let destination = root.appendingPathComponent(key + ".json")
        var next: PlannerWorkspace
        if FileManager.default.fileExists(atPath: destination.path) {
            next = try Self.read(destination)
            guard next.account == account else { throw PlannerSyncError.wrongAccount }
        } else {
            next = PlannerWorkspace(); next.account = account
        }
        let enrolling = enrollingLocal && workspace.account == nil && account != nil
        if enrolling {
            try next.merge(Array(workspace.revisions.values))
            next.pending.formUnion(workspace.revisions.keys)
        }
        try Self.write(next, to: destination)
        if enrolling {
            // The old enrollment seed now belongs to this account too; do not expose it as unbound data.
            var seed = workspace; seed.account = account
            let archive = root.appendingPathComponent("enrollment-" + UUID().uuidString + ".json")
            try Self.write(seed, to: archive)
        }
        // A failure leaves the previous workspace and pointer active; nothing is discarded.
        try Self.write(key, to: root.appendingPathComponent("active.json"))
        fileURL = destination; workspace = next
    }

    func archiveBeforeImport() throws -> URL {
        let folder = recoveryFolder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("before-import-\(UUID().uuidString).json")
        let state = workspace.projection
        try Self.write(PlannerBackup(tabs: state.tabs, tasks: state.tasks), to: url, isoDates: true)
        return url
    }

    var recoveryFolder: URL {
        root.appendingPathComponent("backups-" + Self.key(for: workspace.account), isDirectory: true)
    }
}

extension UUID {
    static func plannerCarryover(series: UUID, day: Date, calendar: Calendar) -> UUID {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        let text = "carryover:\(series.uuidString):\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
        var bytes = Array(SHA256.hash(data: Data(text.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0f) | 0x50; bytes[8] = (bytes[8] & 0x3f) | 0x80
        return UUID(uuid: (bytes[0],bytes[1],bytes[2],bytes[3],bytes[4],bytes[5],bytes[6],bytes[7],bytes[8],bytes[9],bytes[10],bytes[11],bytes[12],bytes[13],bytes[14],bytes[15]))
    }
}
