import Foundation
#if !PLANNER_SYNC_SAFETY_TESTS
import PencilKit
#endif

struct TaskItem: Identifiable, Codable, Hashable {
    var id = UUID()
    var drawingData: Data = Data()
    var isCompleted: Bool = false
    var isImportant: Bool = false
    var startDate: Date = Date()
    var endDate: Date = Date()
    var height: CGFloat = 120
    var recognizedText: String = ""
    var carryoverGroupID: UUID? = nil
    var carriedFromDate: Date? = nil
    var customTabID: UUID? = nil
    var notificationLeadMinutes: Int? = nil
    var preventsAutomaticCarryover: Bool? = nil

    var seriesID: UUID {
        carryoverGroupID ?? id
    }

    var isCarriedOver: Bool {
        carriedFromDate != nil
    }

    var hasHandwriting: Bool {
        guard let drawing = try? PKDrawing(data: drawingData) else { return false }
        return !drawing.strokes.isEmpty
    }
}
