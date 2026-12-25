import SwiftUI

private struct TaskDragSourceModifier: ViewModifier {
    let task: TaskItem
    let isEnabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content.draggable(TaskDragPayload(taskID: task.id)) {
                Label(
                    task.recognizedText.isEmpty ? "手書き予定" : task.recognizedText,
                    systemImage: "rectangle.and.hand.point.up.left"
                )
                .font(.headline)
                .lineLimit(1)
                .padding(12)
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        } else {
            content
        }
    }
}

struct TaskRowView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let task: TaskItem
    @ObservedObject var store: TaskManager
    @ObservedObject var canvasController: CanvasSessionController
    let isReadOnly: Bool
    let allowsCompletion: Bool
    let showsTabBadge: Bool
    @State private var showTimePicker = false
    @State private var localDrawingData: Data
    @State private var pulseScale: CGFloat = 1.0

    private var timeLabel: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                Text(task.startDate, style: .time).fixedSize()
                Text("–")
                Text(task.endDate, style: .time).fixedSize()
                editTimeIcon
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(task.startDate, style: .time).fixedSize()
                    editTimeIcon
                }
                HStack(spacing: 4) {
                    Text("〜")
                    Text(task.endDate, style: .time).fixedSize()
                }
            }
        }
        .font(.subheadline.weight(.medium))
        .monospacedDigit()
    }

    @ViewBuilder
    private var editTimeIcon: some View {
        if !isReadOnly {
            Image(systemName: "pencil")
                .font(.caption)
                .accessibilityHidden(true)
        }
    }

    private var taskIndicators: some View {
        HStack(spacing: 8) {
            if task.isImportant {
                Image(systemName: "star.fill").foregroundStyle(.yellow).font(.caption)
            }
            if task.notificationLeadMinutes != nil {
                Image(systemName: "bell.fill").foregroundStyle(.blue).font(.caption)
            }
            if task.isCarriedOver {
                Text("繰越")
                    .font(.caption2.bold())
                    .foregroundColor(.blue)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.blue.opacity(0.12))
                    .clipShape(Capsule())
            }
            if showsTabBadge, let tab = store.tab(for: task.customTabID) {
                Label(tab.name, systemImage: "folder.fill")
                    .font(.caption2.bold())
                    .foregroundColor(.blue)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.blue.opacity(0.12))
                    .clipShape(Capsule())
            }
        }
        .font(.caption)
    }

    init(
        task: TaskItem,
        store: TaskManager,
        canvasController: CanvasSessionController,
        isReadOnly: Bool = false,
        allowsCompletion: Bool = true,
        showsTabBadge: Bool = true
    ) {
        self.task = task
        self.store = store
        self.canvasController = canvasController
        self.isReadOnly = isReadOnly
        self.allowsCompletion = allowsCompletion
        self.showsTabBadge = showsTabBadge
        self._localDrawingData = State(initialValue: task.drawingData)
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        completionControl
                        Spacer()
                        taskActions
                    }
                    taskContent
                }
            } else {
                HStack(alignment: .top, spacing: 12) {
                    completionControl
                    taskContent
                    taskActions
                }
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) {
            Divider()
                .overlay(Color(UIColor.separator))
                .padding(.leading, 64)
                .padding(.horizontal)
        }
        .onChange(of: task.drawingData) { _, newDrawingData in
            if localDrawingData != newDrawingData {
                localDrawingData = newDrawingData
            }
        }
        .sheet(isPresented: $showTimePicker) {
            ScheduleEditorView(task: task, store: store)
        }
    }


    private var taskActions: some View {
        VStack(spacing: 4) {
            moreMenu
            if !isReadOnly { dragHandle }
        }
    }

    private var dragHandle: some View {
        Menu {
            if !isReadOnly {
                if store.customTabs.isEmpty {
                    Button("作成したタブはありません") { }
                        .disabled(true)
                } else {
                    Menu {
                        ForEach(store.customTabs) { tab in
                            Button {
                                assign(to: tab.id)
                            } label: {
                                Label(
                                    tab.name,
                                    systemImage: task.customTabID == tab.id
                                        ? "checkmark.circle.fill"
                                        : "folder"
                                )
                            }
                        }
                    } label: {
                        Label("タブへ追加", systemImage: "folder.badge.plus")
                    }
                }

                if task.customTabID != nil {
                    Button {
                        assign(to: nil)
                    } label: {
                        Label("タブから外す", systemImage: "folder.badge.minus")
                    }
                }
            }
        } label: {
            Image(systemName: "line.3.horizontal")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("予定をタブへ移動")
        .accessibilityHint("長押ししてタブへドラッグするか、タップして移動先を選んでください")
        .accessibilityIdentifier("task.drag.\(task.id.uuidString)")
        .modifier(TaskDragSourceModifier(task: task, isEnabled: !isReadOnly))
    }

    private var completionControl: some View {
        // 完了ボタン with パルスエフェクト
        ZStack {
            // パルスエフェクト（完了時のみ表示）
            if pulseScale > 1.0 {
                Circle()
                    .fill(Color.green.opacity(0.3))
                    .frame(width: 30, height: 30)
                    .scaleEffect(pulseScale)
                    .opacity(Double(2 - pulseScale))
            }

            // チェックマーク
            Button {
                guard allowsCompletion else { return }
                if !task.isCompleted && !reduceMotion {
                    // パルスエフェクト発動
                    pulseScale = 1.0
                    withAnimation(.easeOut(duration: 0.5)) {
                        pulseScale = 2.0
                    }
                    // リセット
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        pulseScale = 1.0
                    }
                }
                store.toggleCompletion(task)
            } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundColor(task.isCompleted ? .green : .gray)
                    .scaleEffect(pulseScale > 1.0 ? 1.2 : 1.0)
                    .animation(.spring(response: 0.3, dampingFraction: 0.5), value: pulseScale)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(!allowsCompletion)
            .accessibilityLabel(task.isCompleted ? "完了を取り消す" : "予定を完了にする")
            .accessibilityValue(task.isCompleted ? "完了" : "未完了")
            .accessibilityIdentifier("task.complete.\(task.id.uuidString)")
        }
        .frame(width: 44, height: 44)
        .padding(.top, 8)
    }

    private var taskContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            if isReadOnly {
                timeLabel
                    .foregroundStyle(.primary)
            } else {
                Button {
                    canvasController.releaseInputFocus()
                    showTimePicker = true
                } label: {
                    timeLabel
                        .foregroundStyle(Color.accentColor)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("時間と通知を編集")
                .accessibilityValue("\(task.startDate.formatted(date: .omitted, time: .shortened))から\(task.endDate.formatted(date: .omitted, time: .shortened))")
            }

            if task.isImportant || task.notificationLeadMinutes != nil || task.isCarriedOver
                || (showsTabBadge && store.tab(for: task.customTabID) != nil) {
                taskIndicators
            }

            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(UIColor.systemGroupedBackground))

                if !task.hasHandwriting && !isReadOnly && !task.isCompleted {
                    Text("ここに予定を手書き")
                        .font(.subheadline)
                        .lineLimit(2)
                        .foregroundStyle(.secondary)
                        .padding(16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                CanvasView(
                    taskID: task.id,
                    data: $localDrawingData,
                    isCompleted: task.isCompleted || isReadOnly,
                    sessionController: isReadOnly ? nil : canvasController,
                    onUpdate: { newData in
                        guard !isReadOnly else { return }
                        localDrawingData = newData
                        store.updateDrawing(id: task.id, data: newData)
                    }
                )
                .opacity(task.isCompleted ? 0.5 : 1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    task.recognizedText.isEmpty
                        ? "手書きの予定。文字は認識されていません"
                        : "手書きの予定: \(task.recognizedText)"
                )

            }
            .frame(height: task.height)
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        canvasController.activeTaskID == task.id && !isReadOnly
                            ? Color.accentColor
                            : Color(UIColor.separator).opacity(0.35),
                        lineWidth: canvasController.activeTaskID == task.id && !isReadOnly ? 1.5 : 0.5
                    )
            }

            if !task.recognizedText.isEmpty {
                Label(task.recognizedText, systemImage: "text.viewfinder")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private var moreMenu: some View {
        if !isReadOnly {
            Menu {
                Button {
                    store.toggleImportance(task)
                } label: {
                    Label(task.isImportant ? "重要を解除" : "重要にする",
                          systemImage: task.isImportant ? "star.slash" : "star")
                }
                Button(role: .destructive) {
                    store.delete(task)
                } label: {
                    Label("削除", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("予定のその他の操作")
            // PKCanvasView must remain first responder while drawing so that
            // PencilKit can own the tool picker. Release that focus as soon
            // as the menu press begins, before iPadOS presents the menu and
            // attempts to restore a software input view for the responder.
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        canvasController.releaseInputFocus()
                    }
            )
        }
    }

    private func assign(to tabID: UUID?) {
        do {
            try store.assignTask(id: task.id, to: tabID)
        } catch {
            store.reportTabError(error)
        }
    }
}
