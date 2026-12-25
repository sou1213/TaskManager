import SwiftUI

struct HistoryView: View {
    @ObservedObject var store: TaskManager
    @StateObject private var canvasController = CanvasSessionController()
    let date: Date
    var focusedTaskID: UUID? = nil
    @State private var search = ""
    @FocusState private var isSearchFocused: Bool

    private var searchQuery: String { PlannerTaskSearch.normalizedQuery(search) }
    private var isReadOnly: Bool { !Calendar.current.isDateInToday(date) }

    var body: some View {
        ZStack {
            PlannerBackground()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 20) {
                        if !searchQuery.isEmpty {
                            PlannerSearchResults(store: store, query: searchQuery)
                        } else {
                            ForEach(Period.allCases, id: \.self) { period in
                                let periodTasks = store.tasksFor(
                                    date: date, period: period, completionState: false
                                )
                                if !periodTasks.isEmpty {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Image(systemName: period.icon).foregroundStyle(.secondary)
                                            Text(period.rawValue).font(.title3.bold())
                                            Spacer()
                                            Text("\(periodTasks.count)").font(.caption).foregroundStyle(.secondary)
                                        }
                                        .padding(.horizontal)
                                        ForEach(periodTasks) { task in
                                            TaskRowView(
                                                task: task, store: store, canvasController: canvasController,
                                                isReadOnly: isReadOnly, allowsCompletion: true,
                                                showsTabBadge: true
                                            )
                                            .id(task.id)
                                            .overlay {
                                                RoundedRectangle(cornerRadius: 16)
                                                    .stroke(task.id == focusedTaskID ? Color.accentColor : .clear, lineWidth: 2)
                                                    .allowsHitTesting(false)
                                            }
                                        }
                                    }
                                }
                            }
                            CompletedSection(
                                store: store, canvasController: canvasController, search: "",
                                scope: .allToday, date: date, isReadOnly: isReadOnly,
                                allowsCompletion: true, focusedTaskID: focusedTaskID
                            )
                        }
                    }
                    .frame(maxWidth: 820)
                    .padding(.horizontal, 20)
                    .padding(.vertical)
                    .frame(maxWidth: .infinity)
                }
                .task(id: focusedTaskID) {
                    if let focusedTaskID {
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        proxy.scrollTo(focusedTaskID, anchor: .center)
                    }
                }
            }
        }
        .navigationTitle(date.formatted(Date.FormatStyle(date: .long, time: .omitted).locale(Locale(identifier: "ja_JP"))))
        .searchable(text: $search, prompt: "今日・過去の予定を検索")
        .searchFocused($isSearchFocused)
        .onChange(of: isSearchFocused) { _, focused in
            if focused { canvasController.releaseInputFocus() }
        }
        .onDisappear { canvasController.releaseInputFocus() }
    }
}
