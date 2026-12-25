import SwiftUI

struct TodayView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ObservedObject var store: TaskManager
    let scope: TaskListScope
    let title: String
    let guideStep: PlannerGuideStep?
    let guideTaskID: UUID?
    let onGuideTaskAdded: (UUID) -> Void
    let onDismissGuide: () -> Void
    let onNotificationSetupCompleted: () -> Void
    @StateObject private var canvasController = CanvasSessionController()
    @State private var search = ""
    @State private var addedTaskID: UUID?
    @FocusState private var isSearchFocused: Bool

    init(
        store: TaskManager,
        scope: TaskListScope = .allToday,
        title: String = "今日",
        guideStep: PlannerGuideStep? = nil,
        guideTaskID: UUID? = nil,
        onGuideTaskAdded: @escaping (UUID) -> Void = { _ in },
        onDismissGuide: @escaping () -> Void = {},
        onNotificationSetupCompleted: @escaping () -> Void = {}
    ) {
        self.store = store
        self.scope = scope
        self.title = title
        self.guideStep = guideStep
        self.guideTaskID = guideTaskID
        self.onGuideTaskAdded = onGuideTaskAdded
        self.onDismissGuide = onDismissGuide
        self.onNotificationSetupCompleted = onNotificationSetupCompleted
    }

    private var todayTasks: [TaskItem] {
        store.tasks.filter { Calendar.current.isDateInToday($0.startDate) && scope.contains($0) }
    }

    private var searchQuery: String {
        PlannerTaskSearch.normalizedQuery(search)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            PlannerBackground()

            VStack(spacing: 0) {
                if searchQuery.isEmpty, !dynamicTypeSize.isAccessibilitySize,
                   let guideStep, guideStep != .add {
                    guideCard(for: guideStep)
                        .frame(maxWidth: 820)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            if searchQuery.isEmpty {
                                PlannerDayHeader(
                                    date: Date(), total: todayTasks.count,
                                    completed: todayTasks.filter(\.isCompleted).count
                                )
                                PlannerSyncStatusLine(service: store.syncService)
                                if let guideStep,
                                   guideStep == .add || dynamicTypeSize.isAccessibilitySize {
                                    guideCard(for: guideStep)
                                }
                            }

                            if !searchQuery.isEmpty {
                                PlannerSearchResults(store: store, query: searchQuery)
                            } else if todayTasks.isEmpty {
                                if guideStep != .add {
                                    PlannerEmptyState(
                                        isCustomTab: scope.customTabID != nil,
                                        addTask: addTaskForCurrentPeriod
                                    )
                                }
                            } else {
                                ForEach(Period.allCases, id: \.self) { period in
                                    if guideStep == nil || !store.tasksFor(
                                        date: Date(), period: period, search: searchQuery,
                                        completionState: false, scope: scope
                                    ).isEmpty {
                                        PeriodSection(
                                            store: store, canvasController: canvasController,
                                            period: period, search: searchQuery, scope: scope
                                        )
                                    }
                                }
                                if !store.completedTasksFor(date: Date(), search: searchQuery, scope: scope).isEmpty {
                                    CompletedSection(
                                        store: store, canvasController: canvasController,
                                        search: searchQuery, scope: scope
                                    )
                                }
                            }
                        }
                        .frame(maxWidth: 820)
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 110)
                        .frame(maxWidth: .infinity)
                    }
                    .onChange(of: guideTaskID) { _, id in
                        if let id { proxy.scrollTo(id, anchor: .center) }
                    }
                    .onChange(of: addedTaskID) { _, id in
                        if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                    }
                }
            }

            if searchQuery.isEmpty && !todayTasks.isEmpty {
                addTaskButton.padding(24)
            }
        }
        .navigationTitle(title)
        .searchable(text: $search, prompt: "今日・過去の予定を検索")
        .searchFocused($isSearchFocused)
        .onChange(of: isSearchFocused) { _, isFocused in
            if isFocused { canvasController.releaseInputFocus() }
        }
        .onChange(of: guideStep) { _, step in
            if step == .finished || step == .notifications { canvasController.releaseInputFocus() }
        }
        .onDisappear { canvasController.releaseInputFocus() }
    }

    private func guideCard(for step: PlannerGuideStep) -> some View {
        PlannerGuideCard(step: step, addTask: addTaskForCurrentPeriod,
                         notificationSetupCompleted: onNotificationSetupCompleted) {
            canvasController.releaseInputFocus()
            onDismissGuide()
        }
    }

    @ViewBuilder
    private var addTaskButton: some View {
        if #available(iOS 26.0, *) {
            Button(action: addTaskForCurrentPeriod) {
                Image(systemName: "plus")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(Color.primary)
                    .frame(width: 52, height: 52)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("現在の時間帯に予定を追加")
        } else {
            Button(action: addTaskForCurrentPeriod) {
                Image(systemName: "plus")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 52, height: 52)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay {
                        Circle().stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 0.5)
                    }
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("現在の時間帯に予定を追加")
        }
    }

    private func addTaskForCurrentPeriod() {
        canvasController.releaseInputFocus()
        let now = Date()
        guard let id = store.addTask(in: store.getPeriod(now), scope: scope, referenceDate: now) else { return }
        if guideStep == .add {
            onGuideTaskAdded(id)
        } else {
            addedTaskID = id
        }
    }
}

struct PeriodSection: View {
    @ObservedObject var store: TaskManager
    @ObservedObject var canvasController: CanvasSessionController
    let period: Period
    let search: String
    let scope: TaskListScope

    var tasks: [TaskItem] {
        store.tasksFor(
            date: Date(),
            period: period,
            search: search,
            completionState: false,
            prioritizeImportant: true,
            scope: scope
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            periodHeader

            ForEach(tasks) { task in
                TaskRowView(
                    task: task,
                    store: store,
                    canvasController: canvasController,
                    showsTabBadge: scope == .allToday
                )
                .id(task.id)
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private var periodHeader: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: period.icon)
                    .accessibilityHidden(true)
                Text(period.rawValue)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)

                if store.getPeriod(Date()) == period {
                    Text("いま")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.08), in: Capsule())
                }

                Spacer()

                if !tasks.isEmpty {
                    Text(tasks.count, format: .number)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal)
            .padding(.top, 14)
            .padding(.bottom, 10)

        }
    }
}
