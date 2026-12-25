import SwiftUI
import PencilKit
import Vision
import StoreKit
import UniformTypeIdentifiers
import CoreTransferable

struct AppAlertMessage: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var showsSettingsButton = false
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

private extension UTType {
    static let taskManagerTask = UTType(exportedAs: "com.sou1213.taskmanager.task")
}

struct TaskDragPayload: Codable, Transferable {
    let taskID: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .taskManagerTask)
    }
}

// ==========================================
// TaskManager
// ==========================================

@MainActor
class TaskManager: ObservableObject {
    static let shared = TaskManager()
    @Published var tasks: [TaskItem] = []
    @Published var customTabs: [CustomTaskTab] = []
    @Published var collapsedPeriods: Set<Period> = []
    @Published var activeAlert: AppAlertMessage?
    @Published var isCompletedCollapsed = true
    
    private var ocrTimers: [UUID: Timer] = [:]
    private var notificationSyncTask: Task<Void, Never>?
    private let notificationManager = TaskNotificationManager.shared
    private let stateFileName = "planner_state_v1.json"
    private(set) var syncService: PlannerCloudSync!
    private var workspaceGeneration = UUID()
    private let legacyTaskFileName = "tasks_v15.json"
    
    init() {
        loadState()
        syncService = PlannerCloudSync(initial: PlannerState(tabs: customTabs, tasks: tasks))
        syncService.onStateChanged = { [weak self] state in self?.applySynchronizedState(state) }
        applySynchronizedState(syncService.currentState)
        refreshForActiveState()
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
    
    @discardableResult
    func createTab(named rawName: String) throws -> CustomTaskTab {
        let name = try validatedTabName(rawName)
        let tab = CustomTaskTab(name: name)
        withAnimation {
            customTabs.append(tab)
        }
        saveState()
        return tab
    }

    func renameTab(id: UUID, to rawName: String) throws {
        guard let index = customTabs.firstIndex(where: { $0.id == id }) else {
            throw CustomTaskTabError.tabNotFound
        }
        let name = try validatedTabName(rawName, excluding: id)
        withAnimation {
            customTabs[index].name = name
        }
        saveState()
    }

    func deleteTab(id: UUID) {
        guard customTabs.contains(where: { $0.id == id }) else { return }
        withAnimation {
            customTabs.removeAll { $0.id == id }
            for index in tasks.indices where tasks[index].customTabID == id {
                tasks[index].customTabID = nil
            }
        }
        saveState()
    }

    func assignTask(id taskID: UUID, to tabID: UUID?) throws {
        guard let taskIndex = tasks.firstIndex(where: { $0.id == taskID }) else {
            throw CustomTaskTabError.taskNotFound
        }
        if let tabID, !customTabs.contains(where: { $0.id == tabID }) {
            throw CustomTaskTabError.tabNotFound
        }
        guard tasks[taskIndex].customTabID != tabID else { return }
        withAnimation {
            tasks[taskIndex].customTabID = tabID
        }
        saveState()
    }

    func tab(for id: UUID?) -> CustomTaskTab? {
        guard let id else { return nil }
        return customTabs.first { $0.id == id }
    }

    func todayTaskCount(in tabID: UUID) -> Int {
        tasks.filter {
            Calendar.current.isDateInToday($0.startDate) && $0.customTabID == tabID
        }.count
    }

    func reportTabError(_ error: Error) {
        presentError(
            title: "タブを更新できませんでした",
            message: "入力内容を確認して、もう一度お試しください。",
            underlyingError: error
        )
    }
    
    // OCR処理（ダークモード対応）
    func convertHandwrittenToDigitalText(from drawingData: Data, for taskID: UUID) {
        let generation = workspaceGeneration
        let isDarkMode = UIScreen.main.traitCollection.userInterfaceStyle == .dark
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let drawing: PKDrawing
            do {
                drawing = try PKDrawing(data: drawingData)
            } catch {
                self.presentError(
                    title: "文字認識を開始できませんでした",
                    message: "手書きの内容を読み取れませんでした。書き直してから、もう一度お試しください。",
                    underlyingError: error
                )
                return
            }
            
            if drawing.strokes.isEmpty {
                DispatchQueue.main.async {
                    if self.workspaceGeneration == generation,
                       let index = self.tasks.firstIndex(where: { $0.id == taskID }),
                       self.tasks[index].drawingData == drawingData {
                        self.tasks[index].recognizedText = ""
                        self.saveState()
                        self.reconcileNotifications()
                    }
                }
                return
            }
            
            let bounds = drawing.bounds
            let width = max(bounds.width, 50)
            let height = max(bounds.height, 50)
            let imageSize = CGSize(width: width + 20, height: height + 20)
            
            // 現在のモードを確認して背景色を決定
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
                    message: "手書き画像を作成できませんでした。手書きの内容は保存されています。"
                )
                return
            }
            
            let request = VNRecognizeTextRequest { request, error in
                if let error = error {
                    self.presentError(
                        title: "文字認識に失敗しました",
                        message: "手書きの内容は保存されています。しばらくしてから、もう一度手書き内容を編集してください。",
                        underlyingError: error
                    )
                    return
                }

                guard let observations = request.results as? [VNRecognizedTextObservation] else {
                    self.presentError(
                        title: "文字認識に失敗しました",
                        message: "認識結果を取得できませんでした。手書きの内容は保存されています。"
                    )
                    return
                }
                let resultText = observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
                
                DispatchQueue.main.async {
                    if self.workspaceGeneration == generation,
                       let index = self.tasks.firstIndex(where: { $0.id == taskID }),
                       self.tasks[index].drawingData == drawingData {
                        self.tasks[index].recognizedText = resultText
                        self.saveState()
                        self.reconcileNotifications()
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
                    message: "手書きの内容は保存されています。しばらくしてから、もう一度手書き内容を編集してください。",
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
    
    @discardableResult
    func addTask(
        in period: Period,
        scope: TaskListScope = .allToday,
        referenceDate: Date = Date()
    ) -> UUID? {
        if let tabID = scope.customTabID,
           !customTabs.contains(where: { $0.id == tabID }) {
            reportTabError(CustomTaskTabError.tabNotFound)
            return nil
        }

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
        let task = TaskItem(
            startDate: start,
            endDate: end,
            customTabID: scope.customTabID
        )
        withAnimation { tasks.append(task) }
        saveState()
        return task.id
    }
    
    func delete(_ task: TaskItem) {
        let seriesID = task.seriesID
        let latestSeriesRecordID = tasks
            .filter { $0.seriesID == seriesID }
            .max(by: { $0.startDate < $1.startDate })?.id
        let isLatestSeriesRecord = latestSeriesRecordID == task.id

        ocrTimers[task.id]?.invalidate()
        withAnimation {
            tasks.removeAll { $0.id == task.id }

            if isLatestSeriesRecord,
               let previousIndex = tasks.indices
                .filter({ tasks[$0].seriesID == seriesID })
                .max(by: { tasks[$0].startDate < tasks[$1].startDate }) {
                tasks[previousIndex].preventsAutomaticCarryover = true
            }
        }
        saveState()
        reconcileNotifications()
    }
    
    func toggleCompletion(_ task: TaskItem) {
        if let i = tasks.firstIndex(where: { $0.id == task.id }) {
            withAnimation { tasks[i].isCompleted.toggle() }
            saveState()
            reconcileNotifications()
        }
    }
    
    func toggleImportance(_ task: TaskItem) {
        if let i = tasks.firstIndex(where: { $0.id == task.id }) {
            withAnimation { tasks[i].isImportant.toggle() }
            saveState()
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
        saveState()
        reconcileNotifications()
    }

    func makeBackup() -> PlannerBackup {
        PlannerBackup(tabs: customTabs, tasks: tasks)
    }

    func restoreTasks(from backup: PlannerBackup) throws {
        try syncService.importBackup(backup)
    }

    private func applySynchronizedState(_ state: PlannerState) {
        workspaceGeneration = UUID()
        ocrTimers.values.forEach { $0.invalidate() }
        ocrTimers.removeAll()
        customTabs = state.tabs
        tasks = state.tasks
        do {
            if syncService.isWorkspaceReady { try writeState(state) }
        }
        catch {
            presentError(title: "互換用データを保存できませんでした",
                         message: "同期用の保存領域には残っています。", underlyingError: error)
        }
        reconcileNotifications()
    }

    func reportBackupError(_ error: Error) {
        presentError(
            title: "バックアップを処理できませんでした",
            message: "ファイルを確認して、もう一度お試しください。復元前に作成した退避データは設定から書き出せます。",
            underlyingError: error
        )
    }
    
    var deletableTaskCount: Int {
        let today = Calendar.current.startOfDay(for: Date())
        return tasks.filter {
            Calendar.current.startOfDay(for: $0.startDate) < today
        }.count
    }
    
    @discardableResult
    func updateSchedule(
        id: UUID,
        start: Date,
        end: Date,
        notificationLeadMinutes: Int?
    ) -> Bool {
        guard Calendar.current.isDate(start, inSameDayAs: end), end > start else {
            presentError(
                title: "時間を更新できませんでした",
                message: "終了時刻は同じ日内で開始時刻より後に設定してください。"
            )
            return false
        }
        if let notificationLeadMinutes,
           !(0...1440).contains(notificationLeadMinutes) {
            presentError(
                title: "通知を設定できませんでした",
                message: "通知タイミングは開始時刻から24時間以内で設定してください。"
            )
            return false
        }
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return false }

        tasks[index].startDate = start
        tasks[index].endDate = end
        tasks[index].notificationLeadMinutes = notificationLeadMinutes
        saveState()
        reconcileNotifications(requestAuthorization: notificationLeadMinutes != nil)
        return true
    }
    
    func updateDrawing(id: UUID, data: Data) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[i].drawingData = data
        
        ocrTimers[id]?.invalidate()
        ocrTimers[id] = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.convertHandwrittenToDigitalText(from: data, for: id) }
        }
        
        saveState(drawingUpdate: true)
    }
    
    func tasksFor(
        date: Date,
        period: Period,
        search: String = "",
        completionState: Bool? = nil,
        prioritizeImportant: Bool = false,
        scope: TaskListScope = .allToday
    ) -> [TaskItem] {
        tasks.filter { t in
            Calendar.current.isDate(t.startDate, inSameDayAs: date) &&
            getPeriod(t.startDate) == period &&
            (completionState == nil || t.isCompleted == completionState) &&
            (search.isEmpty || t.recognizedText.localizedCaseInsensitiveContains(search)) &&
            scope.contains(t)
        }.sorted { first, second in
            if prioritizeImportant && first.isImportant != second.isImportant {
                return first.isImportant && !second.isImportant
            }
            return first.startDate < second.startDate
        }
    }

    func completedTasksFor(
        date: Date,
        search: String = "",
        scope: TaskListScope = .allToday
    ) -> [TaskItem] {
        tasks.filter { task in
            Calendar.current.isDate(task.startDate, inSameDayAs: date) &&
            task.isCompleted &&
            (search.isEmpty || task.recognizedText.localizedCaseInsensitiveContains(search)) &&
            scope.contains(task)
        }.sorted { $0.startDate < $1.startDate }
    }

    private func validatedTabName(_ rawName: String, excluding excludedID: UUID? = nil) throws -> String {
        let name = CustomTaskTab.normalizedName(rawName)
        guard !name.isEmpty else { throw CustomTaskTabError.emptyName }
        guard name.count <= CustomTaskTab.maximumNameLength else {
            throw CustomTaskTabError.nameTooLong
        }

        let nameKey = CustomTaskTab.comparisonKey(for: name)
        guard !customTabs.contains(where: {
            $0.id != excludedID && CustomTaskTab.comparisonKey(for: $0.name) == nameKey
        }) else {
            throw CustomTaskTabError.duplicateName
        }
        return name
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

            guard latestDay < today,
                  !latest.isCompleted,
                  latest.preventsAutomaticCarryover != true else { continue }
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
                id: .plannerCarryover(series: seriesID, day: today, calendar: calendar),
                drawingData: latest.drawingData,
                isCompleted: false,
                isImportant: latest.isImportant,
                startDate: start,
                endDate: end,
                height: latest.height,
                recognizedText: latest.recognizedText,
                carryoverGroupID: seriesID,
                carriedFromDate: latestDay,
                customTabID: latest.customTabID,
                notificationLeadMinutes: latest.notificationLeadMinutes
            ))
        }

        guard !carriedTasks.isEmpty else { return }
        withAnimation {
            tasks.append(contentsOf: carriedTasks)
        }
        saveState()
    }
    
    private var docDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    
    func saveState(drawingUpdate: Bool = false) {
        do {
            let state = PlannerState(tabs: customTabs, tasks: tasks)
            try syncService?.saveLocal(state, drawingUpdate: drawingUpdate)
            try writeState(state)
        } catch {
            presentError(
                title: "予定を保存できませんでした",
                message: "端末の空き容量とストレージへのアクセス状態を確認してください。直前の変更が次回起動時に失われる可能性があります。",
                underlyingError: error
            )
        }
    }
    
    func loadState() {
        let stateURL = docDir.appendingPathComponent(stateFileName)
        do {
            if FileManager.default.fileExists(atPath: stateURL.path) {
                let data = try Data(contentsOf: stateURL)
                let state = try JSONDecoder().decode(PlannerState.self, from: data)
                try state.validate()
                let migratedState = state.migratedToCurrentVersion
                customTabs = migratedState.tabs
                tasks = migratedState.tasks
                if state.version != PlannerState.supportedVersion {
                    try writeState(migratedState)
                }
                return
            }

            let legacyURL = docDir.appendingPathComponent(legacyTaskFileName)
            guard FileManager.default.fileExists(atPath: legacyURL.path) else { return }

            let legacyData = try Data(contentsOf: legacyURL)
            let legacyTasks = try JSONDecoder().decode([TaskItem].self, from: legacyData)
            let migratedState = PlannerState(tabs: [], tasks: legacyTasks)
            try migratedState.validate()
            try writeState(migratedState)
            tasks = legacyTasks
        } catch {
            presentError(
                title: "保存した予定を読み込めませんでした",
                message: "保存データは変更せずに残しています。アプリを再起動しても解決しない場合は、データが破損している可能性があります。",
                underlyingError: error
            )
        }
    }

    private func writeState(_ state: PlannerState) throws {
        try state.validate()
        let data = try JSONEncoder().encode(state)
        try data.write(
            to: docDir.appendingPathComponent(stateFileName),
            options: .atomic
        )
    }

    func refreshForActiveState() {
        performDailyRollover()
        reconcileNotifications()
        Task { await syncService?.refreshIfNeeded() }
    }

    private func reconcileNotifications(requestAuthorization: Bool = false) {
        notificationSyncTask?.cancel()
        let taskSnapshot = tasks
        let manager = notificationManager
        notificationSyncTask = Task { [weak self] in
            do {
                let outcome = try await manager.reconcile(
                    tasks: taskSnapshot,
                    requestAuthorization: requestAuthorization
                )
                guard requestAuthorization, outcome == .permissionDenied else { return }
                self?.presentError(
                    title: "通知が許可されていません",
                    message: "設定アプリの「通知」から、このアプリの通知を許可してください。通知設定は予定に保存されています。",
                    showsSettingsButton: true
                )
            } catch is CancellationError {
                return
            } catch {
                self?.presentError(
                    title: "通知を予約できませんでした",
                    message: "予定と通知設定は保存されています。アプリを開き直すと再予約を試みます。",
                    underlyingError: error
                )
            }
        }
    }

    nonisolated private func presentError(
        title: String,
        message: String,
        underlyingError: Error? = nil,
        showsSettingsButton: Bool = false
    ) {
        let detail = underlyingError.map { "\n\n詳細: \($0.localizedDescription)" } ?? ""
        let alert = AppAlertMessage(
            title: title,
            message: message + detail,
            showsSettingsButton: showsSettingsButton
        )

        DispatchQueue.main.async { [weak self] in
            self?.activeAlert = alert
        }
    }
}

// ==========================================
// Canvas（PencilKit標準ツールパレット対応）
// ==========================================

private final class WeakCanvasReference {
    weak var canvas: PKCanvasView?

    init(_ canvas: PKCanvasView) {
        self.canvas = canvas
    }
}

/// Prepare the selected tool before PencilKit's drawing recognizer receives a touch.
class ToolPickerCanvasView: PKCanvasView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        PencilToolPickerRegistry.shared.prepare(self)
    }

    override func becomeFirstResponder() -> Bool {
        if !isFirstResponder {
            PencilToolPickerRegistry.shared.prepare(self)
        }
        return super.becomeFirstResponder()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if isUserInteractionEnabled && !isFirstResponder {
            _ = becomeFirstResponder()
        }
        super.touchesBegan(touches, with: event)
    }
}

private final class TaskCanvasView: ToolPickerCanvasView {
    private let taskUndoManager = UndoManager()
    var inputFocusDidChange: ((TaskCanvasView, Bool) -> Void)?

    override var undoManager: UndoManager? {
        taskUndoManager
    }

    override func becomeFirstResponder() -> Bool {
        let didBecomeFirstResponder = super.becomeFirstResponder()
        if didBecomeFirstResponder {
            inputFocusDidChange?(self, true)
        }
        return didBecomeFirstResponder
    }

    override func resignFirstResponder() -> Bool {
        let wasFirstResponder = isFirstResponder
        let didResignFirstResponder = super.resignFirstResponder()
        if wasFirstResponder && didResignFirstResponder {
            inputFocusDidChange?(self, false)
        }
        return didResignFirstResponder
    }

}

private final class WindowToolPickerEntry: NSObject, PKToolPickerObserver, UIGestureRecognizerDelegate {
    weak var window: UIWindow?
    weak var activeCanvas: PKCanvasView?
    let toolPicker = PKToolPicker()
    let canvases = NSHashTable<PKCanvasView>.weakObjects()

    init(window: UIWindow) {
        self.window = window
        super.init()
        toolPicker.addObserver(self)
        let outsideTap = UITapGestureRecognizer(target: self, action: #selector(dismissPalette))
        outsideTap.cancelsTouchesInView = false
        outsideTap.delaysTouchesBegan = false
        outsideTap.delaysTouchesEnded = false
        outsideTap.delegate = self
        window.addGestureRecognizer(outsideTap)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let window, let activeCanvas else { return false }
        // A canvas switch must keep its first touch, and palette controls must stay interactive.
        let point = touch.location(in: window)
        for canvas in canvases.allObjects where canvas.window === window && !canvas.isHidden {
            if canvas.bounds.contains(canvas.convert(point, from: window)) { return false }
        }
        if toolPicker.frameObscured(in: window).contains(point) { return false }
        return activeCanvas.isFirstResponder
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    @objc private func dismissPalette(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, let canvas = activeCanvas else { return }
        _ = canvas.resignFirstResponder()
        PencilToolPickerRegistry.shared.hide(for: canvas)
    }

    func toolPickerSelectedToolItemDidChange(_ toolPicker: PKToolPicker) {
        // Inactive canvases need the current tool before their first stroke,
        // but should not receive palette visibility or ruler notifications.
        for canvas in canvases.allObjects where canvas !== activeCanvas {
            canvas.toolPickerSelectedToolItemDidChange(toolPicker)
        }
    }
}

/// Shares one system PencilKit palette per window while keeping canvas references weak.
final class PencilToolPickerRegistry {
    static let shared = PencilToolPickerRegistry()

    private var entries: [ObjectIdentifier: WindowToolPickerEntry] = [:]

    /// Keep mounted canvases in sync even when another canvas owns the palette.
    /// Registering only after focus changes is too late for the first stroke.
    func prepare(_ canvas: PKCanvasView) {
        removeReleasedWindows()

        for entry in entries.values where entry.window !== canvas.window {
            detach(canvas, from: entry)
        }
        guard let window = canvas.window else { return }

        let windowID = ObjectIdentifier(window)
        let entry: WindowToolPickerEntry
        if let existingEntry = entries[windowID] {
            entry = existingEntry
        } else {
            entry = WindowToolPickerEntry(window: window)
            entries[windowID] = entry
        }

        if !entry.canvases.contains(canvas) {
            entry.canvases.add(canvas)
            canvas.toolPickerSelectedToolItemDidChange(entry.toolPicker)
        }
    }

    func show(for canvas: PKCanvasView) {
        prepare(canvas)
        guard let window = canvas.window,
              let entry = entries[ObjectIdentifier(window)] else { return }

        if let previousCanvas = entry.activeCanvas, previousCanvas !== canvas {
            entry.toolPicker.setVisible(false, forFirstResponder: previousCanvas)
            entry.toolPicker.removeObserver(previousCanvas)
            previousCanvas.isRulerActive = false
        }
        if entry.activeCanvas !== canvas {
            entry.toolPicker.addObserver(canvas)
        }
        entry.activeCanvas = canvas
        entry.toolPicker.setVisible(true, forFirstResponder: canvas)
    }

    func hide(for canvas: PKCanvasView) {
        for entry in entries.values where entry.activeCanvas === canvas {
            entry.toolPicker.setVisible(false, forFirstResponder: canvas)
            entry.toolPicker.removeObserver(canvas)
            canvas.isRulerActive = false
            entry.activeCanvas = nil
        }
        removeReleasedWindows()
    }

    func detach(_ canvas: PKCanvasView) {
        for entry in entries.values {
            detach(canvas, from: entry)
        }
        removeReleasedWindows()
    }

    private func detach(_ canvas: PKCanvasView, from entry: WindowToolPickerEntry) {
        guard entry.canvases.contains(canvas) else { return }
        if entry.activeCanvas === canvas {
            entry.toolPicker.setVisible(false, forFirstResponder: canvas)
            entry.activeCanvas = nil
        }
        canvas.isRulerActive = false
        entry.toolPicker.removeObserver(canvas)
        entry.canvases.remove(canvas)
    }

    private func removeReleasedWindows() {
        entries = entries.filter { $0.value.window != nil }
    }
}

final class CanvasSessionController: ObservableObject {
    @Published private(set) var activeTaskID: UUID?

    private var canvases: [UUID: WeakCanvasReference] = [:]

    func register(_ canvas: PKCanvasView, for taskID: UUID) {
        canvases[taskID] = WeakCanvasReference(canvas)
    }

    func unregister(_ canvas: PKCanvasView, for taskID: UUID) {
        guard canvases[taskID]?.canvas === canvas else { return }
        canvases.removeValue(forKey: taskID)
        if activeTaskID == taskID {
            activeTaskID = nil
        }
    }

    func activate(_ canvas: PKCanvasView, for taskID: UUID) {
        register(canvas, for: taskID)
        activeTaskID = taskID
    }

    func deactivate(_ canvas: PKCanvasView, for taskID: UUID) {
        guard activeTaskID == taskID, canvases[taskID]?.canvas === canvas else { return }
        activeTaskID = nil
    }

    func releaseInputFocus() {
        activeCanvas?.resignFirstResponder()
    }

    private var activeCanvas: PKCanvasView? {
        guard let activeTaskID else { return nil }
        return canvases[activeTaskID]?.canvas
    }
}

struct CanvasView: UIViewRepresentable {
    let taskID: UUID
    @Binding var data: Data
    var isCompleted: Bool
    var sessionController: CanvasSessionController?
    var onUpdate: (Data) -> Void
    
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    
    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = TaskCanvasView()
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.delegate = context.coordinator
        canvas.inputFocusDidChange = { [weak coordinator = context.coordinator] canvas, isFocused in
            coordinator?.inputFocusDidChange(for: canvas, isFocused: isFocused)
        }
        sessionController?.register(canvas, for: taskID)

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
            }
            context.coordinator.lastData = data
        }
        
        canvas.isUserInteractionEnabled = !isCompleted
        if isCompleted && canvas.isFirstResponder {
            canvas.resignFirstResponder()
        }
    }

    static func dismantleUIView(_ canvas: PKCanvasView, coordinator: Coordinator) {
        PencilToolPickerRegistry.shared.detach(canvas)
        coordinator.parent.sessionController?.unregister(canvas, for: coordinator.parent.taskID)
    }
    
    class Coordinator: NSObject, PKCanvasViewDelegate {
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
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            parent.sessionController?.activate(canvasView, for: parent.taskID)
        }

        func inputFocusDidChange(for canvas: PKCanvasView, isFocused: Bool) {
            if isFocused {
                parent.sessionController?.activate(canvas, for: parent.taskID)
                PencilToolPickerRegistry.shared.show(for: canvas)
            } else {
                PencilToolPickerRegistry.shared.hide(for: canvas)
                parent.sessionController?.deactivate(canvas, for: parent.taskID)
            }
        }
    }
}

// ==========================================
// Views
// ==========================================

enum SidebarDestination: Hashable {
    case today
    case customTab(UUID)
    case history(Date)
    case settings
}

private enum TabEditorMode: Identifiable {
    case create
    case rename(CustomTaskTab)

    var id: String {
        switch self {
        case .create:
            return "create"
        case .rename(let tab):
            return "rename-\(tab.id.uuidString)"
        }
    }
}

private enum SidebarDropTarget: Hashable {
    case today
    case customTab(UUID)
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject var store = TaskManager.shared
    @StateObject var storeManager = StoreManager()
    @State private var columnVisibility: NavigationSplitViewVisibility = .detailOnly
    @State private var preferredCompactColumn: NavigationSplitViewColumn = .detail
    @State private var selectedDestination: SidebarDestination = .today
    @State private var tabEditorMode: TabEditorMode?
    @State private var pendingTabDeletion: CustomTaskTab?
    @State private var targetedDropTarget: SidebarDropTarget?
    @AppStorage("planner.guide.v1.dismissed") private var guideDismissed = false
    @AppStorage("planner.guide.v1.taskID") private var guideTaskID = ""
    @AppStorage("planner.guide.v1.notificationSetupCompleted") private var guideNotificationSetupCompleted = false
    @State private var isGuideActive = false

    private var guidedTask: TaskItem? {
        let candidates = store.tasks.filter {
            $0.id.uuidString == guideTaskID || $0.seriesID.uuidString == guideTaskID
        }
        // Follow the current carryover instead of pointing at an uneditable past day.
        return candidates.first { Calendar.current.isDateInToday($0.startDate) }
            ?? candidates.first { $0.isCompleted }
    }

    private var guideStep: PlannerGuideStep? {
        guard isGuideActive else { return nil }
        guard let task = guidedTask else { return .add }
        if task.isCompleted { return guideNotificationSetupCompleted ? .finished : .notifications }
        return task.hasHandwriting ? .complete : .write
    }
    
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
        NavigationSplitView(
            columnVisibility: $columnVisibility,
            preferredCompactColumn: $preferredCompactColumn
        ) {
            List {
                Section("メイン") {
                    Button { navigate(to: .today) } label: {
                        Label("今日", systemImage: "calendar")
                    }
                    .dropDestination(for: TaskDragPayload.self) { payloads, _ in
                        handleTaskDrop(payloads, to: nil)
                    } isTargeted: { isTargeted in
                        if isTargeted {
                            targetedDropTarget = .today
                        } else if targetedDropTarget == .today {
                            targetedDropTarget = nil
                        }
                    }
                    .listRowBackground(
                        targetedDropTarget == .today ? Color.blue.opacity(0.18) : Color.clear
                    )
                }
                Section {
                    ForEach(store.customTabs) { tab in
                        Button {
                            navigate(to: .customTab(tab.id))
                        } label: {
                            HStack {
                                Label(tab.name, systemImage: "folder")
                                Spacer()
                                Text("\(store.todayTaskCount(in: tab.id))")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .contextMenu {
                            Button {
                                tabEditorMode = .rename(tab)
                            } label: {
                                Label("名前を変更", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                pendingTabDeletion = tab
                            } label: {
                                Label("タブを削除", systemImage: "trash")
                            }
                        }
                        .dropDestination(for: TaskDragPayload.self) { payloads, _ in
                            handleTaskDrop(payloads, to: tab.id)
                        } isTargeted: { isTargeted in
                            let target = SidebarDropTarget.customTab(tab.id)
                            if isTargeted {
                                targetedDropTarget = target
                            } else if targetedDropTarget == target {
                                targetedDropTarget = nil
                            }
                        }
                        .listRowBackground(
                            targetedDropTarget == .customTab(tab.id)
                                ? Color.blue.opacity(0.18)
                                : Color.clear
                        )
                    }
                } header: {
                    HStack {
                        Text("タブ")
                        Spacer()
                        Button {
                            tabEditorMode = .create
                        } label: {
                            Image(systemName: "plus.circle.fill")
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("タブを追加")
                    }
                }
                if !store.pastDates.isEmpty {
                    Section("履歴") {
                        ForEach(store.pastDates, id: \.self) { date in
                            Button {
                                navigate(to: .history(date))
                            } label: {
                                Label(
                                    date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(Locale(identifier: "ja_JP"))),
                                    systemImage: "clock.arrow.circlepath"
                                )
                            }
                        }
                    }
                }
                Section {
                    Button { navigate(to: .settings) } label: {
                        Label("設定", systemImage: "gear")
                    }
                }
            }
            .navigationTitle("メニュー")
        } detail: {
            PlannerWorkspaceGate(service: store.syncService) {
            NavigationStack {
                switch selectedDestination {
                case .today:
                    TodayView(
                        store: store,
                        guideStep: guideStep,
                        guideTaskID: guidedTask?.id,
                        onGuideTaskAdded: { guideTaskID = $0.uuidString },
                        onDismissGuide: dismissGuide,
                        onNotificationSetupCompleted: { guideNotificationSetupCompleted = true }
                    )
                case .customTab(let id):
                    if let tab = store.tab(for: id) {
                        TodayView(
                            store: store,
                            scope: .customTab(tab.id),
                            title: tab.name
                        )
                    } else {
                        ContentUnavailableView("タブが見つかりません", systemImage: "folder.badge.questionmark")
                    }
                case .history(let date):
                    HistoryView(store: store, date: date)
                case .settings:
                    SettingsView(store: store, storeManager: storeManager, onRestartGuide: restartGuide)
                }
            }
            .id(selectedDestination)
            }
        }
        .alert(item: activeErrorAlert) { makeAlert(for: $0) }
        .onAppear {
            guard !guideDismissed else { return }
            if store.tasks.isEmpty || !guideTaskID.isEmpty {
                isGuideActive = true
            } else {
                // Existing planners retain their normal start screen after updating.
                guideDismissed = true
            }
        }
        .sheet(item: $tabEditorMode) { mode in
            TabEditorView(store: store, mode: mode) { tab in
                navigate(to: .customTab(tab.id))
            }
        }
        .confirmationDialog(
            "タブを削除しますか？",
            isPresented: Binding(
                get: { pendingTabDeletion != nil },
                set: { if !$0 { pendingTabDeletion = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingTabDeletion
        ) { tab in
            Button("\"\(tab.name)\"を削除", role: .destructive) {
                if selectedDestination == .customTab(tab.id) {
                    selectedDestination = .today
                }
                store.deleteTab(id: tab.id)
                pendingTabDeletion = nil
            }
            Button("キャンセル", role: .cancel) {
                pendingTabDeletion = nil
            }
        } message: { _ in
            Text("予定は削除せず、このタブから外します。")
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                store.refreshForActiveState()
            } else {
                store.syncService.flushDraft()
            }
        }
        .onChange(of: store.customTabs) { _, tabs in
            if case .customTab(let id) = selectedDestination,
               !tabs.contains(where: { $0.id == id }) {
                selectedDestination = .today
            }
        }
    }

    private func dismissGuide() {
        isGuideActive = false
        guideDismissed = true
        guideTaskID = ""
    }

    private func navigate(to destination: SidebarDestination) {
        selectedDestination = destination
        preferredCompactColumn = .detail
    }

    private func restartGuide() {
        guideNotificationSetupCompleted = false
        guideTaskID = ""
        guideDismissed = false
        isGuideActive = true
        navigate(to: .today)
        columnVisibility = .detailOnly
    }

    private func handleTaskDrop(_ payloads: [TaskDragPayload], to tabID: UUID?) -> Bool {
        guard let payload = payloads.first else { return false }
        do {
            try store.assignTask(id: payload.taskID, to: tabID)
            targetedDropTarget = nil
            return true
        } catch {
            targetedDropTarget = nil
            store.reportTabError(error)
            return false
        }
    }

    private func makeAlert(for alert: AppAlertMessage) -> Alert {
        if alert.showsSettingsButton {
            return Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                primaryButton: .default(Text("設定を開く")) {
                    guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(settingsURL)
                },
                secondaryButton: .cancel(Text("後で"))
            )
        }
        return Alert(
            title: Text(alert.title),
            message: Text(alert.message),
            dismissButton: .default(Text("OK"))
        )
    }
}

private struct TabEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: TaskManager
    let mode: TabEditorMode
    let onSaved: (CustomTaskTab) -> Void
    @State private var name: String
    @State private var errorMessage: String?
    @FocusState private var isNameFocused: Bool

    init(
        store: TaskManager,
        mode: TabEditorMode,
        onSaved: @escaping (CustomTaskTab) -> Void
    ) {
        self.store = store
        self.mode = mode
        self.onSaved = onSaved
        switch mode {
        case .create:
            self._name = State(initialValue: "")
        case .rename(let tab):
            self._name = State(initialValue: tab.name)
        }
    }

    private var title: String {
        switch mode {
        case .create: return "タブを追加"
        case .rename: return "タブ名を変更"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("タブ名") {
                    TextField("例：仕事、買い物", text: $name)
                        .focused($isNameFocused)
                        .submitLabel(.done)
                        .onSubmit { save() }
                    Text("\(CustomTaskTab.normalizedName(name).count)/\(CustomTaskTab.maximumNameLength)文字")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil,
                from: nil,
                for: nil
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                isNameFocused = true
            }
        }
        .onChange(of: name) {
            errorMessage = nil
        }
        .onDisappear {
            isNameFocused = false
        }
    }

    private func save() {
        do {
            let savedTab: CustomTaskTab
            switch mode {
            case .create:
                savedTab = try store.createTab(named: name)
            case .rename(let tab):
                try store.renameTab(id: tab.id, to: name)
                guard let renamedTab = store.tab(for: tab.id) else {
                    throw CustomTaskTabError.tabNotFound
                }
                savedTab = renamedTab
            }
            onSaved(savedTab)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
