import Foundation
import UserNotifications

enum NotificationReconcileOutcome: Equatable {
    case synchronized
    case permissionDenied
    case permissionNotRequested
}

final class TaskNotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = TaskNotificationManager()

    private static let identifierPrefix = "task-reminder."
    private let center = UNUserNotificationCenter.current()

    private override init() {
        super.init()
        center.delegate = self
    }

    func reconcile(
        tasks: [TaskItem],
        requestAuthorization: Bool
    ) async throws -> NotificationReconcileOutcome {
        let status = try await authorizationStatus(requestAuthorization: requestAuthorization)

        switch status {
        case .authorized, .provisional, .ephemeral:
            break
        case .denied:
            return .permissionDenied
        case .notDetermined:
            return .permissionNotRequested
        @unknown default:
            return .permissionDenied
        }

        try Task.checkCancellation()

        let pending = await center.pendingNotificationRequests()
        try Task.checkCancellation()
        let taskReminderIdentifiers = pending
            .map(\.identifier)
            .filter { $0.hasPrefix(Self.identifierPrefix) }
        if !taskReminderIdentifiers.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: taskReminderIdentifiers)
        }

        let now = Date()
        for task in tasks {
            try Task.checkCancellation()
            guard let request = makeRequest(for: task, now: now) else { continue }
            try await center.add(request)
        }

        return .synchronized
    }

    func authorizationStatus(requestAuthorization: Bool = false) async throws -> UNAuthorizationStatus {
        var settings = await center.notificationSettings()

        if settings.authorizationStatus == .notDetermined, requestAuthorization {
            _ = try await center.requestAuthorization(options: [.alert, .sound])
            settings = await center.notificationSettings()
        }

        return settings.authorizationStatus
    }

    private func makeRequest(for task: TaskItem, now: Date) -> UNNotificationRequest? {
        guard !task.isCompleted,
              Calendar.current.isDateInToday(task.startDate),
              let leadMinutes = task.notificationLeadMinutes else {
            return nil
        }

        let deliveryDate = task.startDate.addingTimeInterval(-Double(leadMinutes) * 60)
        guard deliveryDate > now else { return nil }

        let content = UNMutableNotificationContent()
        content.title = leadMinutes == 0
            ? "予定の時間です"
            : "予定の\(leadMinutes)分前です"

        let recognizedText = task.recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        content.body = recognizedText.isEmpty
            ? "\(Self.timeString(task.startDate))〜\(Self.timeString(task.endDate))の予定です"
            : recognizedText
        content.sound = .default
        content.userInfo = ["taskID": task.id.uuidString]

        let components = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: deliveryDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(
            identifier: Self.identifierPrefix + task.id.uuidString,
            content: content,
            trigger: trigger
        )
    }

    private static func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.calendar = Calendar.current
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
