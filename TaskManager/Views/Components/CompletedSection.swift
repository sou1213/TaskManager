import SwiftUI

struct CompletedSection: View {
    @ObservedObject var store: TaskManager
    @ObservedObject var canvasController: CanvasSessionController
    let search: String
    let scope: TaskListScope
    let date: Date
    let isReadOnly: Bool
    let allowsCompletion: Bool
    let focusedTaskID: UUID?
    @State private var isSearchCollapsed = false

    init(
        store: TaskManager,
        canvasController: CanvasSessionController,
        search: String,
        scope: TaskListScope,
        date: Date = Date(),
        isReadOnly: Bool = false,
        allowsCompletion: Bool = true,
        focusedTaskID: UUID? = nil
    ) {
        self.store = store
        self.canvasController = canvasController
        self.search = search
        self.scope = scope
        self.date = date
        self.isReadOnly = isReadOnly
        self.allowsCompletion = allowsCompletion
        self.focusedTaskID = focusedTaskID
    }

    private var isCollapsed: Bool {
        focusedTaskID == nil ? store.isCompletedCollapsed : isSearchCollapsed
    }

    var tasks: [TaskItem] {
        store.completedTasksFor(date: date, search: search, scope: scope)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                if focusedTaskID != nil {
                    isSearchCollapsed.toggle()
                } else {
                    store.toggleCompletedCollapse()
                }
            } label: {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("完了済み")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(tasks.count)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal)
                .padding(.top, 14)
                .padding(.bottom, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider()
                .overlay(Color(UIColor.separator))
                .padding(.horizontal)

            if !isCollapsed {
                if tasks.isEmpty {
                    Text("完了した予定はありません")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding()
                } else {
                    ForEach(tasks) { task in
                        TaskRowView(
                            task: task,
                            store: store,
                            canvasController: canvasController,
                            isReadOnly: isReadOnly,
                            allowsCompletion: allowsCompletion,
                            showsTabBadge: scope == .allToday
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
    }
}
