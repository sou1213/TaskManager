import SwiftUI
import UserNotifications

enum PlannerGuideStep: Int {
    case add, write, complete, notifications, finished

    var title: String {
        switch self {
        case .add: return "手書きで、1日を整理しよう！！"
        case .write: return "予定を書いてみましょう。"
        case .notifications: return "通知で、予定を忘れずに。"
        case .complete: return "終わったら、左の丸をタップ！"
        case .finished: return "ひとつ目の予定、完了しました！！"
        }
    }

    var message: String {
        switch self {
        case .add: return "まずは予定をひとつ追加しましょう！手書きして、終わったらチェックするだけです。✏️✅"
        case .write: return "予定の空欄に、指やApple Pencilで書いてみましょう。"
        case .complete: return "書いた内容は自動で保存されます。左の丸をタップして、完了にしてみましょう！！あとで元に戻せます😃"
        case .notifications: return "通知を使う場合は、ここで許可できます。予定ごとの通知時刻は、予定の時間をタップして設定してください。"
        case .finished: return "基本の操作はこれだけです。時間をタップすると、時刻や通知も設定できます。あなたのペースで始めていきましょう！！"
        }
    }

    var symbol: String {
        switch self {
        case .add: return "square.and.pencil"
        case .write: return "pencil.tip"
        case .complete: return "checkmark.circle"
        case .notifications: return "bell.badge"
        case .finished: return "checkmark.circle.fill"
        }
    }
}

struct PlannerDayHeader: View {
    let date: Date
    let total: Int
    let completed: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(date.formatted(.dateTime.month(.wide).day().weekday(.wide).locale(Locale(identifier: "ja_JP"))))
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)

            if total == 0 {
                Text("今日のことを、あなたのペースで。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        progressLabel
                        progressTrack
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        progressLabel
                        progressTrack
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }

    private var progressLabel: some View {
        Text(completed == total ? "今日の予定はすべて完了です" : "あと\(total - completed)件 · \(completed)/\(total)件完了")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var progressTrack: some View {
        ProgressView(value: Double(completed), total: Double(max(total, 1)))
            .frame(width: 100)
            .accessibilityLabel("今日の達成状況")
            .accessibilityValue("\(total)件中\(completed)件完了")
    }
}

struct PlannerGuideCard: View {
    let step: PlannerGuideStep
    let addTask: () -> Void
    var notificationSetupCompleted: () -> Void = {}
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: step.symbol)
                    .font(.title2.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 48, height: 48)
                    .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 5) {
                    Text(step == .finished ? "はじめの一歩、完了" : "はじめての予定 · \(step.rawValue + 1)/4")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(step.title)
                        .font(step == .add ? .title2.weight(.semibold) : .headline)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
            }

            Text(step.message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if step == .add {
                Button(action: addTask) {
                    Label("最初の予定を追加", systemImage: "plus")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("guide.add")
            }

            if step == .notifications {
                PlannerNotificationSetup(continueGuide: notificationSetupCompleted)
            } else {
                Button(step == .finished ? "使い始める" : "スキップ", action: dismiss)
                    .font(.subheadline.weight(.medium))
                    .frame(minHeight: 44)
                    .frame(maxWidth: .infinity, alignment: step == .finished ? .center : .leading)
                    .accessibilityIdentifier("guide.dismiss")
            }
        }
        .padding(20)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .stroke(Color.accentColor.opacity(0.14), lineWidth: 1)
        }
        .accessibilityIdentifier("guide.card.\(step.rawValue)")
    }
}

struct PlannerEmptyState: View {
    let isCustomTab: Bool
    let addTask: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "square.and.pencil")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Color.accentColor)
                .padding(20)
                .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 22))
                .accessibilityHidden(true)
            Text(isCustomTab ? "このタブに、予定をひとつ。" : "今日、やりたいことをひとつ。")
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
            Text("予定を追加して、空欄に手書きしてみましょう。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(action: addTask) {
                Label("予定を追加", systemImage: "plus")
                    .font(.body.weight(.semibold))
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 48)
    }
}

#Preview("最初の予定") {
    ZStack {
        PlannerBackground()
        PlannerGuideCard(step: .add, addTask: {}, dismiss: {})
            .padding()
    }
}

#Preview("手書きの案内・ダーク") {
    ZStack {
        PlannerBackground()
        PlannerGuideCard(step: .write, addTask: {}, dismiss: {})
            .padding()
    }
    .preferredColorScheme(.dark)
}

/// Requests permission only from the explicit button; returning from Settings refreshes status.
private struct PlannerNotificationSetup: View {
    let continueGuide: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var status: UNAuthorizationStatus?
    @State private var isRequesting = false
    @State private var errorMessage: String?

    private var isEnabled: Bool {
        status == .authorized || status == .provisional || status == .ephemeral
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isEnabled {
                Label("通知はオンになっています", systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("次へ", action: continueGuide)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("guide.notifications.continue")
            } else {
                if status == .denied {
                    Text("通知が許可されていません。設定アプリの「アプリ」からこのアプリを選び、「通知」をオンにできます。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    if status == .denied {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            openURL(url)
                        }
                    } else {
                        isRequesting = true
                    }
                } label: {
                    HStack {
                        if isRequesting { ProgressView() }
                        Text(status == .denied ? "設定を開く" : "通知をオンにする")
                    }
                    .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isRequesting || status == nil)
                .accessibilityIdentifier("guide.notifications.enable")
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                Button("もう一度確認する") { isRequesting = true }
            }

            if !isEnabled {
                Button("今はしない", action: continueGuide)
                    .frame(minHeight: 44)
                    .disabled(isRequesting)
                    .accessibilityIdentifier("guide.notifications.skip")
            }
        }
        .task { await refreshStatus() }
        .task(id: isRequesting) {
            guard isRequesting else { return }
            await refreshStatus(requestAuthorization: true)
            isRequesting = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && !isRequesting {
                Task { await refreshStatus() }
            }
        }
    }

    @MainActor
    private func refreshStatus(requestAuthorization: Bool = false) async {
        do {
            let newStatus = try await TaskNotificationManager.shared.authorizationStatus(
                requestAuthorization: requestAuthorization
            )
            try Task.checkCancellation()
            status = newStatus
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch {
            errorMessage = "通知の許可を確認できませんでした。もう一度試すか、今はしないを選んでください。"
        }
    }
}

/// Global search intentionally retains separate records of a carried task on different days.
enum PlannerTaskSearch {
    static func normalizedQuery(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func results(in tasks: [TaskItem], query: String) -> [TaskItem] {
        let query = normalizedQuery(query)
        guard !query.isEmpty else { return [] }
        return tasks.filter { $0.recognizedText.localizedCaseInsensitiveContains(query) }
            .sorted {
                if $0.startDate != $1.startDate { return $0.startDate > $1.startDate }
                return $0.id.uuidString < $1.id.uuidString
            }
    }
}

struct PlannerSearchResults: View {
    @ObservedObject var store: TaskManager
    let query: String

    var body: some View {
        let results = PlannerTaskSearch.results(in: store.tasks, query: query)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("検索結果 \(results.count)件")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text("すべての日付・タブの手書き認識文字を検索")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if results.isEmpty {
                ContentUnavailableView.search(text: query)
                    .environment(\.locale, Locale(identifier: "ja_JP"))
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(results) { task in
                        NavigationLink {
                            HistoryView(store: store, date: task.startDate, focusedTaskID: task.id)
                        } label: {
                            resultLabel(for: task)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("search.result.\(task.id.uuidString)")
                    }
                }
            }
        }
    }

    private func resultLabel(for task: TaskItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(task.recognizedText)
                .font(.body.weight(.medium))
                .lineLimit(3)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Label(
                task.startDate.formatted(.dateTime.year().month().day().hour().minute().locale(Locale(identifier: "ja_JP"))),
                systemImage: "calendar"
            )
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    tabLabel(for: task)
                    completionLabel(for: task)
                }
                VStack(alignment: .leading, spacing: 8) {
                    tabLabel(for: task)
                    completionLabel(for: task)
                }
            }
            .font(.subheadline)
            Label("この日の予定を開く", systemImage: "arrow.right")
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.accentColor)
        }
        .foregroundStyle(.secondary)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }

    private func tabLabel(for task: TaskItem) -> some View {
        Label(store.tab(for: task.customTabID)?.name ?? "タブなし", systemImage: "folder")
            .fixedSize(horizontal: false, vertical: true)
    }

    private func completionLabel(for task: TaskItem) -> some View {
        Label(task.isCompleted ? "完了済み" : "未完了",
              systemImage: task.isCompleted ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(task.isCompleted ? Color.green : Color.secondary)
    }
}
