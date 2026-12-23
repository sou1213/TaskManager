import Foundation

struct PlannerState: Codable {
    static let supportedVersion = 3

    let version: Int
    var tabs: [CustomTaskTab]
    var tasks: [TaskItem]

    init(version: Int = supportedVersion, tabs: [CustomTaskTab], tasks: [TaskItem]) {
        self.version = version
        self.tabs = tabs
        self.tasks = tasks
    }

    func validate() throws {
        guard (1...Self.supportedVersion).contains(version) else {
            throw PlannerStateError.unsupportedVersion(version)
        }

        var tabIDs = Set<UUID>()
        var tabNames = Set<String>()
        for tab in tabs {
            let normalizedName = CustomTaskTab.normalizedName(tab.name)
            guard !normalizedName.isEmpty,
                  normalizedName.count <= CustomTaskTab.maximumNameLength,
                  normalizedName == tab.name else {
                throw PlannerStateError.invalidTabName
            }
            guard tabIDs.insert(tab.id).inserted else {
                throw PlannerStateError.duplicateTabID
            }
            guard tabNames.insert(CustomTaskTab.comparisonKey(for: tab.name)).inserted else {
                throw PlannerStateError.duplicateTabName
            }
        }

        var taskIDs = Set<UUID>()
        for task in tasks {
            guard taskIDs.insert(task.id).inserted else {
                throw PlannerStateError.duplicateTaskID
            }
            if let customTabID = task.customTabID, !tabIDs.contains(customTabID) {
                throw PlannerStateError.unknownTabReference
            }
            if let leadMinutes = task.notificationLeadMinutes,
               !(0...1440).contains(leadMinutes) {
                throw PlannerStateError.invalidNotificationLead
            }
        }
    }

    var migratedToCurrentVersion: PlannerState {
        PlannerState(tabs: tabs, tasks: tasks)
    }
}

enum PlannerStateError: LocalizedError {
    case unsupportedVersion(Int)
    case invalidTabName
    case duplicateTabID
    case duplicateTabName
    case duplicateTaskID
    case unknownTabReference
    case invalidNotificationLead

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version):
            return "保存データのバージョン \(version) には対応していません。"
        case .invalidTabName:
            return "保存されたタブ名が正しくありません。"
        case .duplicateTabID:
            return "同じIDのタブが重複しています。"
        case .duplicateTabName:
            return "同じ名前のタブが重複しています。"
        case .duplicateTaskID:
            return "同じIDの予定が重複しています。"
        case .unknownTabReference:
            return "存在しないタブを参照している予定があります。"
        case .invalidNotificationLead:
            return "通知タイミングは開始時刻から24時間以内で設定してください。"
        }
    }
}
