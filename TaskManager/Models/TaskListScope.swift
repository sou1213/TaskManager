import Foundation

enum Period: String, CaseIterable {
    case morning = "朝"
    case afternoon = "午後"
    case night = "夜"

    var icon: String {
        switch self {
        case .morning: return "sunrise.fill"
        case .afternoon: return "sun.max.fill"
        case .night: return "moon.fill"
        }
    }

    var defaultHour: Int {
        switch self {
        case .morning: return 9
        case .afternoon: return 13
        case .night: return 19
        }
    }
}

enum TaskListScope: Hashable {
    case allToday
    case customTab(UUID)

    var customTabID: UUID? {
        if case .customTab(let id) = self { return id }
        return nil
    }

    func contains(_ task: TaskItem) -> Bool {
        switch self {
        case .allToday:
            return true
        case .customTab(let id):
            return task.customTabID == id
        }
    }
}
