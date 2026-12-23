import Foundation
#if !PLANNER_SYNC_SAFETY_TESTS
import PencilKit
#endif

struct PlannerBackup: Codable {
    static let currentVersion = 4

    let version: Int
    let createdAt: Date
    let tabs: [CustomTaskTab]
    let tasks: [TaskItem]

    init(
        version: Int = currentVersion,
        createdAt: Date = Date(),
        tabs: [CustomTaskTab],
        tasks: [TaskItem]
    ) {
        self.version = version
        self.createdAt = createdAt
        self.tabs = tabs
        self.tasks = tasks
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case createdAt
        case tabs
        case tasks
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        tabs = try container.decodeIfPresent([CustomTaskTab].self, forKey: .tabs) ?? []
        tasks = try container.decode([TaskItem].self, forKey: .tasks)
    }

    func validate() throws {
        guard (1...Self.currentVersion).contains(version) else {
            throw PlannerBackupError.unsupportedVersion(version)
        }

        do {
            try PlannerState(tabs: tabs, tasks: tasks).validate()
        } catch {
            throw PlannerBackupError.invalidTabs(error.localizedDescription)
        }

        var taskIDs = Set<UUID>()
        for (index, task) in tasks.enumerated() {
            guard taskIDs.insert(task.id).inserted else {
                throw PlannerBackupError.invalidTask(
                    index: index + 1,
                    reason: "同じIDの予定が重複しています。"
                )
            }
            guard task.height.isFinite, task.height > 0 else {
                throw PlannerBackupError.invalidTask(
                    index: index + 1,
                    reason: "手書き欄の高さが正しくありません。"
                )
            }
            guard task.endDate >= task.startDate else {
                throw PlannerBackupError.invalidTask(
                    index: index + 1,
                    reason: "終了時刻が開始時刻より前です。"
                )
            }

            if !task.drawingData.isEmpty {
                do {
                    _ = try PKDrawing(data: task.drawingData)
                } catch {
                    throw PlannerBackupError.invalidTask(
                        index: index + 1,
                        reason: "手書きデータを読み取れません。"
                    )
                }
            }
        }
    }
}

enum PlannerBackupError: LocalizedError {
    case invalidFormat
    case unsupportedVersion(Int)
    case invalidTabs(String)
    case invalidTask(index: Int, reason: String)

    var errorDescription: String? {
        switch self {
        case .invalidFormat:
            return "手書き一日計画のバックアップ形式ではありません。"
        case .unsupportedVersion(let version):
            return "バックアップのバージョン \(version) には対応していません。"
        case .invalidTabs(let reason):
            return "タブ情報が不正です。\(reason)"
        case .invalidTask(let index, let reason):
            return "\(index)件目の予定が不正です。\(reason)"
        }
    }
}
