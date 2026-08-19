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
    
    private var ocrTimers: [UUID: Timer] = [:]
    private let fileName = "tasks_v15.json"
    
    init() { loadTasks() }
    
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
    
    func addTask() {
        let now = Date()
        let end = Calendar.current.date(byAdding: .hour, value: 1, to: now) ?? now
        let task = TaskItem(startDate: now, endDate: end)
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
    
    // 履歴削除（今日と重要タスクを含む日付は除外）
    func deleteOldTasks() {
        let today = Calendar.current.startOfDay(for: Date())
        
        // 重要タスクを含む日付を取得
        let datesWithImportantTasks = Set(tasks.filter { $0.isImportant }.map {
            Calendar.current.startOfDay(for: $0.startDate)
        })
        
        // 削除対象: 今日以外かつ重要タスクを含まない日付のタスク
        withAnimation {
            tasks.removeAll { task in
                let taskDate = Calendar.current.startOfDay(for: task.startDate)
                let isToday = taskDate == today
                let hasImportantOnSameDay = datesWithImportantTasks.contains(taskDate)
                return !isToday && !hasImportantOnSameDay
            }
        }
        saveTasks()
    }
    
    var deletableTaskCount: Int {
        let today = Calendar.current.startOfDay(for: Date())
        let datesWithImportantTasks = Set(tasks.filter { $0.isImportant }.map {
            Calendar.current.startOfDay(for: $0.startDate)
        })
        
        return tasks.filter { task in
            let taskDate = Calendar.current.startOfDay(for: task.startDate)
            let isToday = taskDate == today
            let hasImportantOnSameDay = datesWithImportantTasks.contains(taskDate)
            return !isToday && !hasImportantOnSameDay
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
    
    func tasksFor(date: Date, period: Period, search: String = "") -> [TaskItem] {
        tasks.filter { t in
            Calendar.current.isDate(t.startDate, inSameDayAs: date) &&
            getPeriod(t.startDate) == period &&
            (search.isEmpty || t.recognizedText.localizedCaseInsensitiveContains(search))
        }.sorted { $0.startDate < $1.startDate }
    }
    
    var importantTasks: [TaskItem] {
        tasks.filter { $0.isImportant }.sorted { $0.startDate < $1.startDate }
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

struct CanvasView: UIViewRepresentable {
    @Binding var data: Data
    var tool: DrawingTool
    var isCompleted: Bool
    var onUpdate: (Data) -> Void
    var onDoubleTap: () -> Void
    
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    
    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.delegate = context.coordinator
        
        // Apple Pencil ダブルタップ
        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = context.coordinator
        canvas.addInteraction(pencilInteraction)
        
        return canvas
    }
    
    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        if context.coordinator.lastData != data {
            if let d = try? PKDrawing(data: data) {
                canvas.drawing = d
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
    
    class Coordinator: NSObject, PKCanvasViewDelegate, UIPencilInteractionDelegate {
        var parent: CanvasView
        var lastData = Data()
        
        init(_ parent: CanvasView) { self.parent = parent }
        
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            let newData = canvasView.drawing.dataRepresentation()
            parent.data = newData
            lastData = newData
            parent.onUpdate(newData)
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

struct ContentView: View {
    @StateObject var store = TaskManager()
    @StateObject var storeManager = StoreManager()
    @State private var selectedTab = 0
    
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
                    Button { selectedTab = 0 } label: {
                        Label("今日", systemImage: "calendar")
                    }
                    Button { selectedTab = 1 } label: {
                        HStack {
                            Label("重要", systemImage: "star.fill")
                            Spacer()
                            if !store.importantTasks.isEmpty {
                                Text("\(store.importantTasks.count)")
                                    .font(.caption.bold())
                                    .padding(5)
                                    .background(Color.orange)
                                    .foregroundColor(.white)
                                    .clipShape(Circle())
                            }
                        }
                    }
                }
                if !store.pastDates.isEmpty {
                    Section("履歴") {
                        ForEach(store.pastDates, id: \.self) { date in
                            Text(date.formatted(date: .abbreviated, time: .omitted))
                        }
                    }
                }
                Section {
                    Button { selectedTab = 2 } label: {
                        Label("設定", systemImage: "gear")
                    }
                }
            }
            .navigationTitle("メニュー")
        } detail: {
            switch selectedTab {
            case 0:
                TodayView(store: store)
            case 1:
                ImportantView(store: store)
            case 2:
                SettingsView(store: store, storeManager: storeManager)
            default:
                TodayView(store: store)
            }
        }
        .alert(item: activeErrorAlert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text("OK"))
            )
        }
    }
}

struct TodayView: View {
    @ObservedObject var store: TaskManager
    @State private var search = ""
    
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color(UIColor.systemGroupedBackground).ignoresSafeArea()
            
            ScrollView {
                VStack(spacing: 20) {
                    ForEach(Period.allCases, id: \.self) { period in
                        PeriodSection(store: store, period: period, search: search)
                            .id("\(period.rawValue)-\(search)")
                    }
                }
                .padding(.vertical)
                .padding(.bottom, 100)
            }
            
            HStack(spacing: 12) {
                Button { store.toggleTool() } label: {
                    Image(systemName: store.currentTool == .eraser ? "pencil.tip" : "eraser.fill")
                        .font(.title2)
                        .foregroundColor(.white)
                        .frame(width: 50, height: 50)
                        .background(store.currentTool == .eraser ? Color.blue : Color.orange)
                        .clipShape(Circle())
                        .shadow(radius: 3)
                }
                
                Button { store.addTask() } label: {
                    Image(systemName: "plus")
                        .font(.title.bold())
                        .foregroundColor(.white)
                        .frame(width: 60, height: 60)
                        .background(Color.blue)
                        .clipShape(Circle())
                        .shadow(radius: 5)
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
    let period: Period
    let search: String
    
    var tasks: [TaskItem] {
        store.tasksFor(date: Date(), period: period, search: search)
    }
    
    var isCollapsed: Bool {
        store.collapsedPeriods.contains(period)
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                store.toggleCollapse(for: period)
            } label: {
                HStack {
                    Image(systemName: period.icon).foregroundColor(.orange)
                    Text(period.rawValue).font(.title3.bold())
                    Spacer()
                    Text("\(tasks.count)").font(.caption).foregroundColor(.secondary)
                    Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.caption).foregroundColor(.secondary)
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            
            if !isCollapsed {
                ForEach(tasks) { task in
                    TaskRowView(task: task, store: store)
                }
            }
        }
    }
}

struct ImportantView: View {
    @ObservedObject var store: TaskManager
    
    var body: some View {
        ZStack {
            Color(UIColor.systemGroupedBackground).ignoresSafeArea()
            
            if store.importantTasks.isEmpty {
                VStack {
                    Image(systemName: "star.slash").font(.largeTitle).foregroundColor(.gray)
                    Text("重要タスクはありません").foregroundColor(.secondary)
                }
            } else {
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(store.importantTasks) { task in
                            TaskRowView(task: task, store: store)
                        }
                    }
                    .padding()
                }
            }
        }
        .navigationTitle("重要")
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
                        Text("手書きタスクマネージャー")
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
                Text("今日のタスクと重要タスクを含む日付は削除されません")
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
    @State private var showTimePicker = false
    @State private var tempStart = Date()
    @State private var tempEnd = Date()
    @State private var localDrawingData: Data
    @State private var pulseScale: CGFloat = 1.0
    
    init(task: TaskItem, store: TaskManager) {
        self.task = task
        self.store = store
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
            }
            .frame(width: 40, height: 40)
            .padding(.top, 8)
            
            VStack(alignment: .leading, spacing: 6) {
                Button {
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
                    }
                    .font(.caption)
                    .foregroundColor(.blue)
                }
                
                ZStack(alignment: .bottomLeading) {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(UIColor.secondarySystemBackground))
                    
                    CanvasView(
                        data: $localDrawingData,
                        tool: store.currentTool,
                        isCompleted: task.isCompleted,
                        onUpdate: { newData in
                            localDrawingData = newData
                            store.updateDrawing(id: task.id, data: newData)
                        },
                        onDoubleTap: {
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
        .padding()
        .background(Color(UIColor.systemBackground))
        .cornerRadius(16)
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
