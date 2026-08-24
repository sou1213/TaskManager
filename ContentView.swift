import SwiftUI
import PencilKit
import Vision
import StoreKit

struct AppAlertMessage: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

// ==========================================
// StoreKit Manager
// ==========================================

@MainActor
class StoreManager: ObservableObject {
    @Published var products: [Product] = []
    @Published var purchasedProductIDs: Set<String> = []
    @Published var isLoading = false
    @Published var activeAlert: AppAlertMessage?
    
    // App Store Connectで設定するProduct ID
    let tipProductID = "com.yourapp.tip.small"
    
    init() {
        Task {
            await loadProducts()
            await updatePurchasedProducts()
        }
    }
    
    func loadProducts() async {
        isLoading = true
        do {
            products = try await Product.products(for: [tipProductID])
        } catch {
            print("Failed to load products: \(error)")
            activeAlert = AppAlertMessage(
                title: "商品情報を読み込めませんでした",
                message: "通信状態を確認して、しばらくしてからアプリを再起動してください。\n\n詳細: \(error.localizedDescription)"
            )
        }
        isLoading = false
    }
    
    func purchase(_ product: Product) async -> Bool {
        do {
            let result = try await product.purchase()

            switch result {
            case .success(let verification):
                let transaction = try checkVerified(verification)
                await transaction.finish()
                await updatePurchasedProducts()
                return true
            case .userCancelled:
                return false
            case .pending:
                activeAlert = AppAlertMessage(
                    title: "購入処理は保留中です",
                    message: "承認などが完了すると購入が確定します。App Storeの状態をご確認ください。"
                )
                return false
            @unknown default:
                activeAlert = AppAlertMessage(
                    title: "購入を完了できませんでした",
                    message: "App Storeから不明な応答が返されました。しばらくしてからもう一度お試しください。"
                )
                return false
            }
        } catch {
            print("Purchase failed: \(error)")
            activeAlert = AppAlertMessage(
                title: "購入を完了できませんでした",
                message: "通信状態とApp Storeの設定を確認して、もう一度お試しください。\n\n詳細: \(error.localizedDescription)"
            )
            return false
        }
    }
    
    func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            throw StoreError.failedVerification
        case .verified(let safe):
            return safe
        }
    }
    
    func updatePurchasedProducts() async {
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result {
                purchasedProductIDs.insert(transaction.productID)
            }
        }
    }
    
    enum StoreError: LocalizedError {
        case failedVerification

        var errorDescription: String? {
            "購入情報の検証に失敗しました。"
        }
    }
}

// ==========================================
// データモデル
// ==========================================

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

    var seriesID: UUID {
        carryoverGroupID ?? id
    }

    var isCarriedOver: Bool {
        carriedFromDate != nil
    }
}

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

enum DrawingTool {
    case pen
    case eraser
}

// ==========================================
// TaskManager
// ==========================================

class TaskManager: ObservableObject {
    @Published var tasks: [TaskItem] = []
    @Published var collapsedPeriods: Set<Period> = []
    @Published var currentTool: DrawingTool = .pen
    @Published var activeAlert: AppAlertMessage?
    @Published var isCompletedCollapsed = true
    
    private var ocrTimers: [UUID: Timer] = [:]
    private let fileName = "tasks_v15.json"
    
    init() {
        loadTasks()
        performDailyRollover()
    }
    
    func toggleCollapse(for period: Period) {
        withAnimation {
            if collapsedPeriods.contains(period) {
                collapsedPeriods.remove(period)
            } else {
                collapsedPeriods.insert(period)
            }
        }
    }
    
    func toggleTool() {
        withAnimation {
            currentTool = (currentTool == .pen) ? .eraser : .pen
        }
    }
    
    // OCR処理（ダークモード対応）
    func convertHandwrittenToDigitalText(from drawingData: Data, for taskID: UUID) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let drawing: PKDrawing
            do {
                drawing = try PKDrawing(data: drawingData)
            } catch {
                self.presentError(
                    title: "文字認識を開始できませんでした",
                    message: "手書きデータを読み取れませんでした。描画し直してから、もう一度お試しください。",
                    underlyingError: error
                )
                return
            }
            
            if drawing.strokes.isEmpty {
                DispatchQueue.main.async {
                    if let index = self.tasks.firstIndex(where: { $0.id == taskID }) {
                        self.tasks[index].recognizedText = ""
                        self.saveTasks()
                    }
                }
                return
            }
            
            let bounds = drawing.bounds
            let width = max(bounds.width, 50)
            let height = max(bounds.height, 50)
            let imageSize = CGSize(width: width + 20, height: height + 20)
            
            // 現在のモードを確認して背景色を決定
            let isDarkMode = UIScreen.main.traitCollection.userInterfaceStyle == .dark
            let backgroundColor: UIColor = isDarkMode ? .black : .white
            
            let renderer = UIGraphicsImageRenderer(size: imageSize)
            let image = renderer.image { ctx in
                backgroundColor.setFill()
                ctx.fill(CGRect(origin: .zero, size: imageSize))
                let drawingImage = drawing.image(from: bounds, scale: 1)
                drawingImage.draw(at: CGPoint(x: 10, y: 10))
            }
            
            guard let cgImage = image.cgImage else {
                self.presentError(
                    title: "文字認識に失敗しました",
                    message: "手書き画像を作成できませんでした。描画は保存されています。"
                )
                return
            }
            
            let request = VNRecognizeTextRequest { request, error in
                if let error = error {
                    self.presentError(
                        title: "文字認識に失敗しました",
                        message: "描画は保存されています。しばらくしてから、もう一度手書き内容を編集してください。",
                        underlyingError: error
                    )
                    return
                }

                guard let observations = request.results as? [VNRecognizedTextObservation] else {
                    self.presentError(
                        title: "文字認識に失敗しました",
                        message: "認識結果を取得できませんでした。描画は保存されています。"
                    )
                    return
                }
                let resultText = observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
                
                DispatchQueue.main.async {
                    if let index = self.tasks.firstIndex(where: { $0.id == taskID }) {
                        self.tasks[index].recognizedText = resultText
                        self.saveTasks()
                    }
                }
            }
            
            request.recognitionLanguages = ["ja-JP", "en-US"]
            request.recognitionLevel = .accurate
            
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                self.presentError(
                    title: "文字認識に失敗しました",
                    message: "描画は保存されています。しばらくしてから、もう一度手書き内容を編集してください。",
                    underlyingError: error
                )
            }
        }
    }

    func toggleCompletedCollapse() {
        withAnimation {
            isCompletedCollapsed.toggle()
        }
    }
    
    func addTask(in period: Period, referenceDate: Date = Date()) {
        let calendar = Calendar.current
        let start: Date

        if getPeriod(referenceDate) == period {
            start = referenceDate
        } else {
            start = calendar.date(
                bySettingHour: period.defaultHour,
                minute: 0,
                second: 0,
                of: referenceDate
            ) ?? referenceDate
        }

        let end = calendar.date(byAdding: .hour, value: 1, to: start) ?? referenceDate
        let task = TaskItem(startDate: start, endDate: end)
        withAnimation { tasks.append(task) }
        saveTasks()
    }
    
    func delete(_ task: TaskItem) {
        ocrTimers[task.id]?.invalidate()
        withAnimation { tasks.removeAll { $0.id == task.id } }
        saveTasks()
    }
    
    func toggleCompletion(_ task: TaskItem) {
        if let i = tasks.firstIndex(where: { $0.id == task.id }) {
            withAnimation { tasks[i].isCompleted.toggle() }
            saveTasks()
        }
    }
    
    func toggleImportance(_ task: TaskItem) {
        if let i = tasks.firstIndex(where: { $0.id == task.id }) {
            withAnimation { tasks[i].isImportant.toggle() }
            saveTasks()
        }
    }
    
    // 履歴削除（今日のタスクは除外）
    func deleteOldTasks() {
        let today = Calendar.current.startOfDay(for: Date())

        let deletedIDs = Set(tasks.filter {
            Calendar.current.startOfDay(for: $0.startDate) < today
        }.map(\.id))
        deletedIDs.forEach { ocrTimers[$0]?.invalidate() }

        withAnimation {
            tasks.removeAll { task in
                Calendar.current.startOfDay(for: task.startDate) < today
            }
        }
        saveTasks()
    }
    
    var deletableTaskCount: Int {
        let today = Calendar.current.startOfDay(for: Date())
        return tasks.filter {
            Calendar.current.startOfDay(for: $0.startDate) < today
        }.count
    }
    
    func updateTime(id: UUID, start: Date, end: Date) {
        if let i = tasks.firstIndex(where: { $0.id == id }) {
            tasks[i].startDate = start
            tasks[i].endDate = end
            saveTasks()
        }
    }
    
    func updateDrawing(id: UUID, data: Data) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[i].drawingData = data
        
        ocrTimers[id]?.invalidate()
        ocrTimers[id] = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
            self?.convertHandwrittenToDigitalText(from: data, for: id)
        }
        
        saveTasks()
    }
    
    func tasksFor(
        date: Date,
        period: Period,
        search: String = "",
        completionState: Bool? = nil,
        prioritizeImportant: Bool = false
    ) -> [TaskItem] {
        tasks.filter { t in
            Calendar.current.isDate(t.startDate, inSameDayAs: date) &&
            getPeriod(t.startDate) == period &&
            (completionState == nil || t.isCompleted == completionState) &&
            (search.isEmpty || t.recognizedText.localizedCaseInsensitiveContains(search))
        }.sorted { first, second in
            if prioritizeImportant && first.isImportant != second.isImportant {
                return first.isImportant && !second.isImportant
            }
            return first.startDate < second.startDate
        }
    }

    func completedTasksFor(date: Date, search: String = "") -> [TaskItem] {
        tasks.filter { task in
            Calendar.current.isDate(task.startDate, inSameDayAs: date) &&
            task.isCompleted &&
            (search.isEmpty || task.recognizedText.localizedCaseInsensitiveContains(search))
        }.sorted { $0.startDate < $1.startDate }
    }
    
    var pastDates: [Date] {
        let today = Calendar.current.startOfDay(for: Date())
        let dates = Set(tasks.compactMap { t -> Date? in
            let d = Calendar.current.startOfDay(for: t.startDate)
            return d < today ? d : nil
        })
        return dates.sorted(by: >)
    }
    
    func getPeriod(_ date: Date) -> Period {
        let h = Calendar.current.component(.hour, from: date)
        if h < 12 { return .morning }
        if h < 18 { return .afternoon }
        return .night
    }

    func performDailyRollover(referenceDate: Date = Date()) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: referenceDate)
        let groupedTasks = Dictionary(grouping: tasks, by: \.seriesID)
        var carriedTasks: [TaskItem] = []

        for (seriesID, records) in groupedTasks {
            guard let latest = records.max(by: { $0.startDate < $1.startDate }) else { continue }
            let latestDay = calendar.startOfDay(for: latest.startDate)

            guard latestDay < today, !latest.isCompleted else { continue }
            guard !records.contains(where: {
                calendar.isDate($0.startDate, inSameDayAs: today)
            }) else { continue }

            let time = calendar.dateComponents([.hour, .minute, .second], from: latest.startDate)
            let start = calendar.date(
                bySettingHour: time.hour ?? 0,
                minute: time.minute ?? 0,
                second: time.second ?? 0,
                of: today
            ) ?? today
            let duration = max(latest.endDate.timeIntervalSince(latest.startDate), 0)
            let end = start.addingTimeInterval(duration)

            carriedTasks.append(TaskItem(
                drawingData: latest.drawingData,
                isCompleted: false,
                isImportant: latest.isImportant,
                startDate: start,
                endDate: end,
                height: latest.height,
                recognizedText: latest.recognizedText,
                carryoverGroupID: seriesID,
                carriedFromDate: latestDay
            ))
        }

        guard !carriedTasks.isEmpty else { return }
        withAnimation {
            tasks.append(contentsOf: carriedTasks)
        }
        saveTasks()
    }
    
    private var docDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    
    func saveTasks() {
        do {
            let data = try JSONEncoder().encode(tasks)
            try data.write(to: docDir.appendingPathComponent(fileName), options: .atomic)
        } catch {
            presentError(
                title: "タスクを保存できませんでした",
                message: "端末の空き容量とストレージへのアクセス状態を確認してください。直前の変更が次回起動時に失われる可能性があります。",
                underlyingError: error
            )
        }
    }
    
    func loadTasks() {
        let url = docDir.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return }

        do {
            let data = try Data(contentsOf: url)
            tasks = try JSONDecoder().decode([TaskItem].self, from: data)
        } catch {
            presentError(
                title: "保存したタスクを読み込めませんでした",
                message: "保存データは変更せずに残しています。アプリを再起動しても解決しない場合は、データが破損している可能性があります。",
                underlyingError: error
            )
        }
    }

    private func presentError(title: String, message: String, underlyingError: Error? = nil) {
        let detail = underlyingError.map { "\n\n詳細: \($0.localizedDescription)" } ?? ""
        let alert = AppAlertMessage(title: title, message: message + detail)

        DispatchQueue.main.async { [weak self] in
            self?.activeAlert = alert
        }
    }
}

// ==========================================
// Canvas（シンプル版：PKToolPickerなし + ダブルタップ対応）
// ==========================================

private final class WeakCanvasReference {
    weak var canvas: PKCanvasView?

    init(_ canvas: PKCanvasView) {
        self.canvas = canvas
    }
}

private final class TaskCanvasView: PKCanvasView {
    private let taskUndoManager = UndoManager()

    override var undoManager: UndoManager? {
        taskUndoManager
    }
}

final class CanvasSessionController: ObservableObject {
    @Published private(set) var activeTaskID: UUID?
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    private var canvases: [UUID: WeakCanvasReference] = [:]

    func register(_ canvas: PKCanvasView, for taskID: UUID) {
        canvases[taskID] = WeakCanvasReference(canvas)
    }

    func unregister(_ canvas: PKCanvasView, for taskID: UUID) {
        guard canvases[taskID]?.canvas === canvas else { return }
        canvases.removeValue(forKey: taskID)
        if activeTaskID == taskID {
            activeTaskID = nil
            canUndo = false
            canRedo = false
        }
    }

    func activate(_ canvas: PKCanvasView, for taskID: UUID) {
        register(canvas, for: taskID)
        activeTaskID = taskID
        canvas.becomeFirstResponder()
        refreshAvailability()
    }

    func drawingDidChange(for taskID: UUID) {
        guard activeTaskID == taskID else { return }
        refreshAvailability()
    }

    func undo() {
        guard let canvas = activeCanvas else {
            clearUnavailableCanvas()
            return
        }
        canvas.undoManager?.undo()
        refreshAvailability()
    }

    func redo() {
        guard let canvas = activeCanvas else {
            clearUnavailableCanvas()
            return
        }
        canvas.undoManager?.redo()
        refreshAvailability()
    }

    private var activeCanvas: PKCanvasView? {
        guard let activeTaskID else { return nil }
        return canvases[activeTaskID]?.canvas
    }

    private func refreshAvailability() {
        canUndo = activeCanvas?.undoManager?.canUndo ?? false
        canRedo = activeCanvas?.undoManager?.canRedo ?? false
    }

    private func clearUnavailableCanvas() {
        activeTaskID = nil
        canUndo = false
        canRedo = false
    }
}

struct CanvasView: UIViewRepresentable {
    let taskID: UUID
    @Binding var data: Data
    var tool: DrawingTool
    var isCompleted: Bool
    var sessionController: CanvasSessionController?
    var onUpdate: (Data) -> Void
    var onDoubleTap: () -> Void
    
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    
    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = TaskCanvasView()
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.delegate = context.coordinator
        sessionController?.register(canvas, for: taskID)
        
        // Apple Pencil ダブルタップ
        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = context.coordinator
        canvas.addInteraction(pencilInteraction)
        
        return canvas
    }
    
    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        context.coordinator.parent = self

        if context.coordinator.lastData != data {
            if let d = try? PKDrawing(data: data) {
                context.coordinator.isApplyingExternalDrawing = true
                canvas.drawing = d
                canvas.undoManager?.removeAllActions()
                context.coordinator.isApplyingExternalDrawing = false
                sessionController?.drawingDidChange(for: taskID)
            }
            context.coordinator.lastData = data
        }
        
        // ツール切替
        if tool == .eraser {
            canvas.tool = PKEraserTool(.bitmap)
        } else {
            canvas.tool = PKInkingTool(.pen, width: CGFloat(5))
        }
        
        canvas.isUserInteractionEnabled = !isCompleted
    }

    static func dismantleUIView(_ canvas: PKCanvasView, coordinator: Coordinator) {
        coordinator.parent.sessionController?.unregister(canvas, for: coordinator.parent.taskID)
    }
    
    class Coordinator: NSObject, PKCanvasViewDelegate, UIPencilInteractionDelegate {
        var parent: CanvasView
        var lastData = Data()
        var isApplyingExternalDrawing = false
        
        init(_ parent: CanvasView) { self.parent = parent }
        
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isApplyingExternalDrawing else { return }
            let newData = canvasView.drawing.dataRepresentation()
            parent.data = newData
            lastData = newData
            parent.onUpdate(newData)
            parent.sessionController?.drawingDidChange(for: parent.taskID)
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            parent.sessionController?.activate(canvasView, for: parent.taskID)
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            parent.sessionController?.drawingDidChange(for: parent.taskID)
        }
        
        // Apple Pencil ダブルタップ
        func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
            parent.onDoubleTap()
        }
    }
}

// ==========================================
// Views
// ==========================================

enum SidebarDestination: Hashable {
    case today
    case history(Date)
    case settings
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject var store = TaskManager()
    @StateObject var storeManager = StoreManager()
    @State private var selectedDestination: SidebarDestination = .today
    
    private var activeErrorAlert: Binding<AppAlertMessage?> {
        Binding(
            get: { store.activeAlert ?? storeManager.activeAlert },
            set: { newValue in
                guard newValue == nil else { return }
                if store.activeAlert != nil {
                    store.activeAlert = nil
                } else {
                    storeManager.activeAlert = nil
                }
            }
        )
    }

    var body: some View {
        NavigationSplitView {
            List {
                Section("メイン") {
                    Button { selectedDestination = .today } label: {
                        Label("今日", systemImage: "calendar")
                    }
                }
                if !store.pastDates.isEmpty {
                    Section("履歴") {
                        ForEach(store.pastDates, id: \.self) { date in
                            Button {
                                selectedDestination = .history(date)
                            } label: {
                                Label(
                                    date.formatted(date: .abbreviated, time: .omitted),
                                    systemImage: "clock.arrow.circlepath"
                                )
                            }
                        }
                    }
                }
                Section {
                    Button { selectedDestination = .settings } label: {
                        Label("設定", systemImage: "gear")
                    }
                }
            }
            .navigationTitle("メニュー")
        } detail: {
            switch selectedDestination {
            case .today:
                TodayView(store: store)
            case .history(let date):
                HistoryView(store: store, date: date)
            case .settings:
                SettingsView(store: store, storeManager: storeManager)
            }
        }
        .alert(item: activeErrorAlert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("OK"))
            )
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                store.performDailyRollover()
            }
        }
    }
}

struct TodayView: View {
    @ObservedObject var store: TaskManager
    @StateObject private var canvasController = CanvasSessionController()
    @State private var search = ""
    
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color(UIColor.systemGroupedBackground).ignoresSafeArea()
            
            ScrollView {
                VStack(spacing: 20) {
                    ForEach(Period.allCases, id: \.self) { period in
                        PeriodSection(
                            store: store,
                            canvasController: canvasController,
                            period: period,
                            search: search
                        )
                            .id("\(period.rawValue)-\(search)")
                    }
                    CompletedSection(
                        store: store,
                        canvasController: canvasController,
                        search: search
                    )
                }
                .padding(.vertical)
                .padding(.bottom, 100)
            }
            
            HStack(spacing: 12) {
                Button { canvasController.undo() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.title3.bold())
                        .foregroundColor(.white)
                        .frame(width: 46, height: 46)
                        .background(canvasController.canUndo ? Color.blue : Color.gray)
                        .clipShape(Circle())
                        .shadow(radius: 3)
                }
                .disabled(!canvasController.canUndo)
                .accessibilityLabel("手書きを取り消す")

                Button { canvasController.redo() } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.title3.bold())
                        .foregroundColor(.white)
                        .frame(width: 46, height: 46)
                        .background(canvasController.canRedo ? Color.blue : Color.gray)
                        .clipShape(Circle())
                        .shadow(radius: 3)
                }
                .disabled(!canvasController.canRedo)
                .accessibilityLabel("手書きをやり直す")

                Button { store.toggleTool() } label: {
                    Image(systemName: store.currentTool == .eraser ? "pencil.tip" : "eraser.fill")
                        .font(.title2)
                        .foregroundColor(.white)
                        .frame(width: 50, height: 50)
                        .background(store.currentTool == .eraser ? Color.blue : Color.orange)
                        .clipShape(Circle())
                        .shadow(radius: 3)
                }
            }
            .padding(24)
        }
        .navigationTitle("今日")
        .searchable(text: $search, prompt: "検索")
    }
}

struct PeriodSection: View {
    @ObservedObject var store: TaskManager
    @ObservedObject var canvasController: CanvasSessionController
    let period: Period
    let search: String
    
    var tasks: [TaskItem] {
        store.tasksFor(
            date: Date(),
            period: period,
            search: search,
            completionState: false,
            prioritizeImportant: true
        )
    }
    
    var isCollapsed: Bool {
        store.collapsedPeriods.contains(period)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button {
                    store.toggleCollapse(for: period)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: period.icon).foregroundColor(.orange)
                        Text(period.rawValue).font(.title3.bold())
                        Text("\(tasks.count)").font(.caption).foregroundColor(.secondary)
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    store.addTask(in: period)
                } label: {
                    Image(systemName: "plus")
                        .font(.headline.bold())
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.blue)
                        .clipShape(Circle())
                }
                .accessibilityLabel("\(period.rawValue)の予定を追加")
            }
            .padding(.horizontal)
            .padding(.vertical, 8)

            if !isCollapsed {
                ForEach(tasks) { task in
                    TaskRowView(task: task, store: store, canvasController: canvasController)
                }
            }
        }
    }
}

struct CompletedSection: View {
    @ObservedObject var store: TaskManager
    @ObservedObject var canvasController: CanvasSessionController
    let search: String

    var tasks: [TaskItem] {
        store.completedTasksFor(date: Date(), search: search)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                store.toggleCompletedCollapse()
            } label: {
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                    Text("完了済み").font(.title3.bold())
                    Spacer()
                    Text("\(tasks.count)").font(.caption).foregroundColor(.secondary)
                    Image(systemName: store.isCompletedCollapsed ? "chevron.right" : "chevron.down")
                        .font(.caption).foregroundColor(.secondary)
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !store.isCompletedCollapsed {
                if tasks.isEmpty {
                    Text("完了した予定はありません")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding()
                } else {
                    ForEach(tasks) { task in
                        TaskRowView(task: task, store: store, canvasController: canvasController)
                    }
                }
            }
        }
    }
}

struct HistoryView: View {
    @ObservedObject var store: TaskManager
    @StateObject private var canvasController = CanvasSessionController()
    let date: Date

    var body: some View {
        ZStack {
            Color(UIColor.systemGroupedBackground).ignoresSafeArea()

            ScrollView {
                VStack(spacing: 20) {
                    ForEach(Period.allCases, id: \.self) { period in
                        let periodTasks = store.tasksFor(date: date, period: period)
                        if !periodTasks.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Image(systemName: period.icon).foregroundColor(.orange)
                                    Text(period.rawValue).font(.title3.bold())
                                    Spacer()
                                    Text("\(periodTasks.count)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                .padding(.horizontal)

                                ForEach(periodTasks) { task in
                                    TaskRowView(
                                        task: task,
                                        store: store,
                                        canvasController: canvasController,
                                        isReadOnly: true
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(.vertical)
            }
        }
        .navigationTitle(date.formatted(date: .long, time: .omitted))
    }
}

struct SettingsView: View {
    @ObservedObject var store: TaskManager
    @ObservedObject var storeManager: StoreManager
    @State private var showThankYou = false
    @State private var isPurchasing = false
    @State private var showDeleteConfirmation = false
    
    var body: some View {
        Form {
            // アプリ情報
            Section {
                HStack {
                    Image(systemName: "pencil.and.scribble")
                        .font(.largeTitle)
                        .foregroundColor(.blue)
                        .frame(width: 60, height: 60)
                        .background(Color.blue.opacity(0.1))
                        .cornerRadius(12)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("手書き一日計画")
                            .font(.headline)
                        Text("バージョン 1.0.0")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.leading, 8)
                }
                .padding(.vertical, 8)
            } header: {
                Text("アプリ情報")
            }
            
            // 開発者支援
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Text("このアプリを気に入っていただけましたら、開発者を支援してください！")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    
                    if storeManager.isLoading {
                        HStack {
                            ProgressView()
                            Text("読み込み中...")
                                .foregroundColor(.secondary)
                        }
                    } else if let product = storeManager.products.first {
                        Button {
                            isPurchasing = true
                            Task {
                                let success = await storeManager.purchase(product)
                                if success {
                                    showThankYou = true
                                }
                                isPurchasing = false
                            }
                        } label: {
                            HStack {
                                Image(systemName: "heart.fill")
                                    .foregroundColor(.pink)
                                Text("開発者を支援する")
                                Spacer()
                                if isPurchasing {
                                    ProgressView()
                                } else {
                                    Text(product.displayPrice)
                                        .fontWeight(.bold)
                                }
                            }
                            .padding()
                            .background(Color.pink.opacity(0.1))
                            .cornerRadius(12)
                        }
                        .disabled(isPurchasing)
                    } else {
                        Text("支援機能は現在利用できません")
                            .foregroundColor(.secondary)
                            .font(.caption)
                    }
                }
                .padding(.vertical, 8)
            } header: {
                Text("開発者を支援")
            } footer: {
                Text("チップは任意です。アプリの改善に役立てます。")
            }
            
            // データ管理
            Section {
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    HStack {
                        Image(systemName: "trash")
                        Text("履歴を削除")
                        Spacer()
                        if store.deletableTaskCount > 0 {
                            Text("\(store.deletableTaskCount)件")
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .disabled(store.deletableTaskCount == 0)
            } header: {
                Text("データ管理")
            } footer: {
                Text("今日の予定は削除されません")
            }
            
            // クレジット
            Section {
                Text("Made with ❤️ in Japan")
                    .frame(maxWidth: .infinity, alignment: .center)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("設定")
        .alert("ありがとうございます！", isPresented: $showThankYou) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("開発者を支援していただき、誠にありがとうございます！")
        }
        .alert("履歴を削除しますか？", isPresented: $showDeleteConfirmation) {
            Button("キャンセル", role: .cancel) { }
            Button("削除", role: .destructive) {
                store.deleteOldTasks()
            }
        } message: {
            Text("\(store.deletableTaskCount)件のタスクが削除されます。この操作は取り消せません。")
        }
    }
}
struct TaskRowView: View {
    let task: TaskItem
    @ObservedObject var store: TaskManager
    @ObservedObject var canvasController: CanvasSessionController
    let isReadOnly: Bool
    @State private var showTimePicker = false
    @State private var tempStart = Date()
    @State private var tempEnd = Date()
    @State private var localDrawingData: Data
    @State private var pulseScale: CGFloat = 1.0
    
    init(
        task: TaskItem,
        store: TaskManager,
        canvasController: CanvasSessionController,
        isReadOnly: Bool = false
    ) {
        self.task = task
        self.store = store
        self.canvasController = canvasController
        self.isReadOnly = isReadOnly
        self._localDrawingData = State(initialValue: task.drawingData)
    }
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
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
                    guard !isReadOnly else { return }
                    if !task.isCompleted {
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
                }
                .disabled(isReadOnly)
            }
            .frame(width: 40, height: 40)
            .padding(.top, 8)
            
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    guard !isReadOnly else { return }
                    tempStart = task.startDate
                    tempEnd = task.endDate
                    showTimePicker = true
                } label: {
                    HStack {
                        Text(task.startDate, style: .time)
                        Text("~")
                        Text(task.endDate, style: .time)
                        if task.isImportant {
                            Image(systemName: "star.fill").foregroundColor(.orange).font(.caption)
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
                    }
                    .font(.caption)
                    .foregroundColor(.blue)
                }
                .disabled(isReadOnly)
                
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(UIColor.secondarySystemBackground))
                    
                    CanvasView(
                        taskID: task.id,
                        data: $localDrawingData,
                        tool: store.currentTool,
                        isCompleted: task.isCompleted || isReadOnly,
                        sessionController: isReadOnly ? nil : canvasController,
                        onUpdate: { newData in
                            guard !isReadOnly else { return }
                            localDrawingData = newData
                            store.updateDrawing(id: task.id, data: newData)
                        },
                        onDoubleTap: {
                            guard !isReadOnly else { return }
                            store.toggleTool()
                        }
                    )
                    .opacity(task.isCompleted ? 0.5 : 1)
                    
                    if !task.recognizedText.isEmpty {
                        Text(task.recognizedText)
                            .font(.caption)
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.green.opacity(0.8))
                            .cornerRadius(8)
                            .padding(8)
                    }
                }
                .frame(height: task.height)
            }
            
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
                        .foregroundColor(.gray)
                        .padding(8)
                }
            }
        }
        .padding()
        .background(Color(UIColor.systemBackground))
        .cornerRadius(16)
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(
                    canvasController.activeTaskID == task.id && !isReadOnly ? Color.blue : Color.clear,
                    lineWidth: 2
                )
        }
        .padding(.horizontal)
        .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
        .sheet(isPresented: $showTimePicker) {
            VStack(spacing: 0) {
                HStack {
                    Button("キャンセル") { showTimePicker = false }
                        .foregroundColor(.red)
                    Spacer()
                    Text("時間を編集").font(.headline)
                    Spacer()
                    Button("保存") {
                        store.updateTime(id: task.id, start: tempStart, end: tempEnd)
                        showTimePicker = false
                    }
                    .font(.headline)
                }
                .padding()
                .background(Color(UIColor.secondarySystemBackground))
                
                HStack(spacing: 20) {
                    VStack {
                        Text("開始").font(.caption).foregroundColor(.secondary)
                        DatePicker("", selection: $tempStart, displayedComponents: .hourAndMinute)
                            .datePickerStyle(.wheel)
                            .labelsHidden()
                    }
                    Image(systemName: "arrow.right").foregroundColor(.secondary)
                    VStack {
                        Text("終了").font(.caption).foregroundColor(.secondary)
                        DatePicker("", selection: $tempEnd, in: tempStart..., displayedComponents: .hourAndMinute)
                            .datePickerStyle(.wheel)
                            .labelsHidden()
                    }
                }
                .padding()
                Spacer()
            }
        }
    }
}
