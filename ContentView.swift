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

struct CustomTaskTab: Identifiable, Codable, Hashable {
    static let maximumNameLength = 30

    var id = UUID()
    var name: String
    var createdAt = Date()

    static func normalizedName(_ value: String) -> String {
        value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func comparisonKey(for value: String) -> String {
        normalizedName(value).folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: .current
        )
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

struct PlannerState: Codable {
    static let supportedVersion = 3

    let version: Int
    var tabs: [CustomTaskTab]
    var tasks: [TaskItem]

    init(version: Int = supportedVersion, tabs: [CustomTaskTab], tasks: [TaskItem]) {
        self.version = version
        self.tabs = tabs
        self.tasks = tasks
    }

    func validate() throws {
        guard (1...Self.supportedVersion).contains(version) else {
            throw PlannerStateError.unsupportedVersion(version)
        }

        var tabIDs = Set<UUID>()
        var tabNames = Set<String>()
        for tab in tabs {
            let normalizedName = CustomTaskTab.normalizedName(tab.name)
            guard !normalizedName.isEmpty,
                  normalizedName.count <= CustomTaskTab.maximumNameLength,
                  normalizedName == tab.name else {
                throw PlannerStateError.invalidTabName
            }
            guard tabIDs.insert(tab.id).inserted else {
                throw PlannerStateError.duplicateTabID
            }
            guard tabNames.insert(CustomTaskTab.comparisonKey(for: tab.name)).inserted else {
                throw PlannerStateError.duplicateTabName
            }
        }

        var taskIDs = Set<UUID>()
        for task in tasks {
            guard taskIDs.insert(task.id).inserted else {
                throw PlannerStateError.duplicateTaskID
            }
            if let customTabID = task.customTabID, !tabIDs.contains(customTabID) {
                throw PlannerStateError.unknownTabReference
            }
            if let leadMinutes = task.notificationLeadMinutes,
               !(0...1440).contains(leadMinutes) {
                throw PlannerStateError.invalidNotificationLead
            }
        }
    }

    var migratedToCurrentVersion: PlannerState {
        PlannerState(tabs: tabs, tasks: tasks)
    }
}

enum PlannerStateError: LocalizedError {
    case unsupportedVersion(Int)
    case invalidTabName
    case duplicateTabID
    case duplicateTabName
    case duplicateTaskID
    case unknownTabReference
    case invalidNotificationLead

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version):
            return "保存データのバージョン \(version) には対応していません。"
        case .invalidTabName:
            return "保存されたタブ名が正しくありません。"
        case .duplicateTabID:
            return "同じIDのタブが重複しています。"
        case .duplicateTabName:
            return "同じ名前のタブが重複しています。"
        case .duplicateTaskID:
            return "同じIDの予定が重複しています。"
        case .unknownTabReference:
            return "存在しないタブを参照している予定があります。"
        case .invalidNotificationLead:
            return "通知タイミングは開始時刻から24時間以内で設定してください。"
        }
    }
}

struct PlannerBackup: Codable {
    static let currentVersion = 4

    let version: Int
    let createdAt: Date
    let tabs: [CustomTaskTab]
    let tasks: [TaskItem]

    init(
        version: Int = currentVersion,
        createdAt: Date = Date(),
        tabs: [CustomTaskTab],
        tasks: [TaskItem]
    ) {
        self.version = version
        self.createdAt = createdAt
        self.tabs = tabs
        self.tasks = tasks
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case createdAt
        case tabs
        case tasks
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        tabs = try container.decodeIfPresent([CustomTaskTab].self, forKey: .tabs) ?? []
        tasks = try container.decode([TaskItem].self, forKey: .tasks)
    }

    func validate() throws {
        guard (1...Self.currentVersion).contains(version) else {
            throw PlannerBackupError.unsupportedVersion(version)
        }

        do {
            try PlannerState(tabs: tabs, tasks: tasks).validate()
        } catch {
            throw PlannerBackupError.invalidTabs(error.localizedDescription)
        }

        var taskIDs = Set<UUID>()
        for (index, task) in tasks.enumerated() {
            guard taskIDs.insert(task.id).inserted else {
                throw PlannerBackupError.invalidTask(
                    index: index + 1,
                    reason: "同じIDの予定が重複しています。"
                )
            }
            guard task.height.isFinite, task.height > 0 else {
                throw PlannerBackupError.invalidTask(
                    index: index + 1,
                    reason: "手書き欄の高さが正しくありません。"
                )
            }
            guard task.endDate >= task.startDate else {
                throw PlannerBackupError.invalidTask(
                    index: index + 1,
                    reason: "終了時刻が開始時刻より前です。"
                )
            }

            if !task.drawingData.isEmpty {
                do {
                    _ = try PKDrawing(data: task.drawingData)
                } catch {
                    throw PlannerBackupError.invalidTask(
                        index: index + 1,
                        reason: "手書きデータを読み取れません。"
                    )
                }
            }
        }
    }
}

enum PlannerBackupError: LocalizedError {
    case invalidFormat
    case unsupportedVersion(Int)
    case invalidTabs(String)
    case invalidTask(index: Int, reason: String)

    var errorDescription: String? {
        switch self {
        case .invalidFormat:
            return "手書き一日計画のバックアップ形式ではありません。"
        case .unsupportedVersion(let version):
            return "バックアップのバージョン \(version) には対応していません。"
        case .invalidTabs(let reason):
            return "タブ情報が不正です。\(reason)"
        case .invalidTask(let index, let reason):
            return "\(index)件目の予定が不正です。\(reason)"
        }
    }
}

struct PlannerBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    let backup: PlannerBackup

    init(backup: PlannerBackup) {
        self.backup = backup
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw PlannerBackupError.invalidFormat
        }
        backup = try Self.decode(data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try backup.validate()
        return FileWrapper(regularFileWithContents: try Self.encode(backup))
    }

    static func decode(_ data: Data) throws -> PlannerBackup {
        let backup: PlannerBackup
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            backup = try decoder.decode(PlannerBackup.self, from: data)
        } catch {
            throw PlannerBackupError.invalidFormat
        }

        try backup.validate()
        return backup
    }

    private static func encode(_ backup: PlannerBackup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(backup)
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

enum CustomTaskTabError: LocalizedError {
    case emptyName
    case nameTooLong
    case duplicateName
    case tabNotFound
    case taskNotFound

    var errorDescription: String? {
        switch self {
        case .emptyName:
            return "タブ名を入力してください。"
        case .nameTooLong:
            return "タブ名は\(CustomTaskTab.maximumNameLength)文字以内で入力してください。"
        case .duplicateName:
            return "同じ名前のタブがすでにあります。"
        case .tabNotFound:
            return "選択したタブが見つかりません。"
        case .taskNotFound:
            return "選択した予定が見つかりません。"
        }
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

struct PlannerBackground: View {
    var body: some View {
        Color(UIColor.systemGroupedBackground)
            .ignoresSafeArea()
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

private enum SettingsAlert: Identifiable {
    case thankYou
    case deleteHistory
    case confirmRestore
    case exportSucceeded
    case restoreSucceeded(taskCount: Int, tabCount: Int)

    var id: String {
        switch self {
        case .thankYou: return "thankYou"
        case .deleteHistory: return "deleteHistory"
        case .confirmRestore: return "confirmRestore"
        case .exportSucceeded: return "exportSucceeded"
        case .restoreSucceeded(let taskCount, let tabCount):
            return "restoreSucceeded-\(taskCount)-\(tabCount)"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var store: TaskManager
    @ObservedObject var storeManager: StoreManager
    var onRestartGuide: () -> Void = {}
    @State private var activeAlert: SettingsAlert?
    @State private var isPurchasing = false
    @State private var isExportingBackup = false
    @State private var isImportingBackup = false
    @State private var backupDocument: PlannerBackupDocument?
    @State private var pendingRestore: PlannerBackup?

    private static let backupDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private var backupFileName: String {
        "handwritten-daily-planner-\(Self.backupDateFormatter.string(from: Date()))"
    }
    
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

            Section {
                Button(action: onRestartGuide) {
                    Label("はじめての使い方", systemImage: "questionmark.circle")
                }
                .accessibilityIdentifier("settings.restartGuide")
            } header: {
                Text("使い方")
            } footer: {
                Text("予定を追加して、手書きし、完了にするまでを試せます。今ある予定はそのまま残ります。")
            }
            
            // 購入可能なチップがある場合だけ支援項目を表示する。
            if let product = storeManager.products.first {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("このアプリを気に入っていただけたら、開発者への支援をお願いします。")
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        Button {
                            isPurchasing = true
                            Task {
                                let success = await storeManager.purchase(product)
                                if success {
                                    activeAlert = .thankYou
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
                    }
                    .padding(.vertical, 8)
                } header: {
                    Text("開発者を支援")
                } footer: {
                    Text("チップは任意です。アプリの改善に役立てます。")
                }
            }
            
            PlannerSyncSettingsSection(service: store.syncService)

            // データ管理
            Section {
                Button {
                    backupDocument = PlannerBackupDocument(backup: store.makeBackup())
                    isExportingBackup = true
                } label: {
                    Label("バックアップを書き出す", systemImage: "square.and.arrow.up")
                }

                Button {
                    isImportingBackup = true
                } label: {
                    Label("バックアップから復元", systemImage: "square.and.arrow.down")
                }

                Button(role: .destructive) {
                    activeAlert = .deleteHistory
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
                Text("バックアップには現在の予定とタブを書き出します。復元すると現在のデータを退避し、別の予定として追加します。削除した予定は「削除した予定・変更履歴」から復元できます。")
            }
            
            // クレジット
            Section {
                Text("Made with ❤️ in Japan")
                    .frame(maxWidth: .infinity, alignment: .center)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("設定")
        .fileExporter(
            isPresented: $isExportingBackup,
            document: backupDocument,
            contentType: .json,
            defaultFilename: backupFileName
        ) { result in
            backupDocument = nil
            switch result {
            case .success:
                activeAlert = .exportSucceeded
            case .failure(let error):
                if !isUserCancellation(error) {
                    store.reportBackupError(error)
                }
            }
        }
        .fileImporter(
            isPresented: $isImportingBackup,
            allowedContentTypes: [.json]
        ) { result in
            switch result {
            case .success(let url):
                do {
                    let hasSecurityAccess = url.startAccessingSecurityScopedResource()
                    defer {
                        if hasSecurityAccess {
                            url.stopAccessingSecurityScopedResource()
                        }
                    }

                    let data = try Data(contentsOf: url)
                    pendingRestore = try PlannerBackupDocument.decode(data)
                    activeAlert = .confirmRestore
                } catch {
                    pendingRestore = nil
                    store.reportBackupError(error)
                }
            case .failure(let error):
                if !isUserCancellation(error) {
                    store.reportBackupError(error)
                }
            }
        }
        .alert(item: $activeAlert) { alert in
            switch alert {
            case .thankYou:
                return Alert(
                    title: Text("ありがとうございます！"),
                    message: Text("開発者へのご支援、ありがとうございます！"),
                    dismissButton: .default(Text("OK"))
                )
            case .deleteHistory:
                return Alert(
                    title: Text("履歴を削除しますか？"),
                    message: Text("\(store.deletableTaskCount)件の予定が削除されます。iCloud同期中は他の端末にも反映されます。削除後も設定から復元できます。"),
                    primaryButton: .destructive(Text("削除")) {
                        store.deleteOldTasks()
                    },
                    secondaryButton: .cancel(Text("キャンセル"))
                )
            case .confirmRestore:
                return Alert(
                    title: Text("バックアップを復元しますか？"),
                    message: Text("バックアップ内の\(pendingRestore?.tasks.count ?? 0)件の予定と\(pendingRestore?.tabs.count ?? 0)個のタブを追加します。現在の予定は削除しません。復元前のデータも端末に退避します。iCloud同期中は追加した予定が他の端末にも反映されます。"),
                    primaryButton: .default(Text("追加して復元")) {
                        guard let backup = pendingRestore else { return }
                        do {
                            try store.restoreTasks(from: backup)
                            pendingRestore = nil
                            activeAlert = .restoreSucceeded(
                                taskCount: backup.tasks.count,
                                tabCount: backup.tabs.count
                            )
                        } catch {
                            pendingRestore = nil
                            store.reportBackupError(error)
                        }
                    },
                    secondaryButton: .cancel(Text("キャンセル")) {
                        pendingRestore = nil
                    }
                )
            case .exportSucceeded:
                return Alert(
                    title: Text("バックアップを書き出しました"),
                    message: Text("選択した保存先にJSONファイルを保存しました。"),
                    dismissButton: .default(Text("OK"))
                )
            case .restoreSucceeded(let taskCount, _):
                return Alert(
                    title: Text("バックアップを復元しました"),
                    message: Text("\(taskCount)件の予定を別の予定として追加しました。同じ名前のタブは既存のタブを使用します。"),
                    dismissButton: .default(Text("OK"))
                )
            }
        }
    }

    private func isUserCancellation(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError
    }
}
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
