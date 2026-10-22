import SwiftUI
import PencilKit
import Vision

struct TimeOfDay: Equatable {
    let hour: Int
    let minute: Int

    var formatted: String {
        String(format: "%02d:%02d", hour, minute)
    }

    func date(on baseDate: Date, calendar: Calendar = .current) -> Date? {
        calendar.date(
            bySettingHour: hour,
            minute: minute,
            second: 0,
            of: baseDate
        )
    }
}

enum HandwrittenTimeParser {
    private enum Meridiem {
        case morning
        case afternoon
    }

    static func parse(_ rawValue: String) -> TimeOfDay? {
        var value = rawValue.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? rawValue
        value = String(value.filter { !$0.isWhitespace })
        value = value.replacingOccurrences(of: "：", with: ":")

        let meridiem: Meridiem?
        if value.hasPrefix("午前") {
            meridiem = .morning
            value.removeFirst(2)
        } else if value.hasPrefix("午後") {
            meridiem = .afternoon
            value.removeFirst(2)
        } else {
            meridiem = nil
        }

        value = value.replacingOccurrences(of: "時", with: ":")
        if value.hasSuffix("分") {
            value.removeLast()
        }

        guard value.allSatisfy({ $0.isNumber || $0 == ":" }) else { return nil }
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let rawHour = Int(parts[0]),
              let minute = Int(parts[1]),
              (0...59).contains(minute) else {
            return nil
        }

        let hour: Int
        switch meridiem {
        case .some(.morning):
            guard (1...12).contains(rawHour) else { return nil }
            hour = rawHour == 12 ? 0 : rawHour
        case .some(.afternoon):
            guard (1...12).contains(rawHour) else { return nil }
            hour = rawHour == 12 ? 12 : rawHour + 12
        case .none:
            guard (0...23).contains(rawHour) else { return nil }
            hour = rawHour
        }

        return TimeOfDay(hour: hour, minute: minute)
    }
}

private enum HandwrittenTimeRecognitionError: LocalizedError {
    case emptyDrawing
    case imageCreationFailed
    case noTextFound

    var errorDescription: String? {
        switch self {
        case .emptyDrawing:
            return "時刻を手書きしてください。"
        case .imageCreationFailed:
            return "手書き画像を作成できませんでした。"
        case .noTextFound:
            return "時刻を読み取れませんでした。"
        }
    }
}

private enum HandwrittenTimeRecognizer {
    static func recognize(
        drawing: PKDrawing,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard !drawing.strokes.isEmpty else {
                complete(.failure(HandwrittenTimeRecognitionError.emptyDrawing), using: completion)
                return
            }

            let bounds = drawing.bounds.insetBy(dx: -16, dy: -16)
            let sourceImage = drawing.image(from: bounds, scale: 2)
            let renderer = UIGraphicsImageRenderer(size: sourceImage.size)
            let image = renderer.image { context in
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: sourceImage.size))
                sourceImage.draw(at: .zero)
            }

            guard let cgImage = image.cgImage else {
                complete(.failure(HandwrittenTimeRecognitionError.imageCreationFailed), using: completion)
                return
            }

            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    complete(.failure(error), using: completion)
                    return
                }

                guard let observations = request.results as? [VNRecognizedTextObservation],
                      !observations.isEmpty else {
                    complete(.failure(HandwrittenTimeRecognitionError.noTextFound), using: completion)
                    return
                }

                var candidates: [String] = []
                let combined = observations
                    .compactMap { $0.topCandidates(1).first?.string }
                    .joined()
                if !combined.isEmpty {
                    candidates.append(combined)
                }
                for observation in observations {
                    candidates.append(contentsOf: observation.topCandidates(3).map(\.string))
                }

                let uniqueCandidates = candidates.reduce(into: [String]()) { result, candidate in
                    if !result.contains(candidate) {
                        result.append(candidate)
                    }
                }
                complete(.success(uniqueCandidates), using: completion)
            }
            request.recognitionLanguages = ["en-US", "ja-JP"]
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false

            do {
                try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
            } catch {
                complete(.failure(error), using: completion)
            }
        }
    }

    private static func complete(
        _ result: Result<[String], Error>,
        using completion: @escaping (Result<[String], Error>) -> Void
    ) {
        DispatchQueue.main.async {
            completion(result)
        }
    }
}

private protocol HandwrittenTimeCanvasFocusDelegate: AnyObject {
    func canvasDidBecomeFirstResponder(_ canvas: PKCanvasView)
    func canvasDidResignFirstResponder(_ canvas: PKCanvasView)
}

private final class HandwrittenTimeCanvasView: ToolPickerCanvasView {
    weak var focusDelegate: HandwrittenTimeCanvasFocusDelegate?

    override func becomeFirstResponder() -> Bool {
        let becameFirstResponder = super.becomeFirstResponder()
        if becameFirstResponder {
            focusDelegate?.canvasDidBecomeFirstResponder(self)
        }
        return becameFirstResponder
    }

    override func resignFirstResponder() -> Bool {
        let resignedFirstResponder = super.resignFirstResponder()
        if resignedFirstResponder {
            focusDelegate?.canvasDidResignFirstResponder(self)
        }
        return resignedFirstResponder
    }
}

private struct HandwrittenTimeCanvas: UIViewRepresentable {
    @Binding var drawing: PKDrawing
    let onDrawingChanged: (PKDrawing) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> HandwrittenTimeCanvasView {
        let canvas = HandwrittenTimeCanvasView()
        canvas.delegate = context.coordinator
        canvas.focusDelegate = context.coordinator
        canvas.drawingPolicy = .pencilOnly
        canvas.tool = PKInkingTool(.pen, color: .label, width: 5)
        canvas.backgroundColor = .secondarySystemGroupedBackground
        canvas.isOpaque = true
        canvas.isScrollEnabled = false
        canvas.layer.cornerRadius = 12
        canvas.clipsToBounds = true

        let tapRecognizer = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.activateCanvas(_:))
        )
        tapRecognizer.cancelsTouchesInView = false
        tapRecognizer.delegate = context.coordinator
        canvas.addGestureRecognizer(tapRecognizer)

        return canvas
    }

    func updateUIView(_ canvas: HandwrittenTimeCanvasView, context: Context) {
        context.coordinator.parent = self
        guard canvas.drawing.dataRepresentation() != drawing.dataRepresentation() else { return }
        context.coordinator.isApplyingExternalDrawing = true
        canvas.drawing = drawing
        context.coordinator.isApplyingExternalDrawing = false
    }

    static func dismantleUIView(
        _ canvas: HandwrittenTimeCanvasView,
        coordinator: Coordinator
    ) {
        PencilToolPickerRegistry.shared.detach(canvas)
        canvas.focusDelegate = nil
    }

    final class Coordinator: NSObject,
        PKCanvasViewDelegate,
        HandwrittenTimeCanvasFocusDelegate,
        UIGestureRecognizerDelegate {
        var parent: HandwrittenTimeCanvas
        var isApplyingExternalDrawing = false
        init(parent: HandwrittenTimeCanvas) {
            self.parent = parent
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard !isApplyingExternalDrawing else { return }
            parent.drawing = canvasView.drawing
            parent.onDrawingChanged(canvasView.drawing)
        }

        @objc func activateCanvas(_ recognizer: UITapGestureRecognizer) {
            guard let canvas = recognizer.view as? PKCanvasView else { return }
            showToolPicker(for: canvas)
            canvas.becomeFirstResponder()
        }

        func canvasDidBecomeFirstResponder(_ canvas: PKCanvasView) {
            showToolPicker(for: canvas)
        }

        func canvasDidResignFirstResponder(_ canvas: PKCanvasView) {
            PencilToolPickerRegistry.shared.hide(for: canvas)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        private func showToolPicker(for canvas: PKCanvasView) {
            PencilToolPickerRegistry.shared.show(for: canvas)
        }
    }
}

private extension View {
    func scheduleContentSurface(cornerRadius: CGFloat = 20) -> some View {
        background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color(uiColor: .separator).opacity(0.45), lineWidth: 0.5)
        }
    }
}

private enum ScheduleInputMode: String, CaseIterable, Identifiable {
    case handwriting = "手書き"
    case wheel = "ホイール"

    var id: String { rawValue }
}

private enum WheelTimeStep {
    case start
    case end
}

private enum ReminderChoice: Hashable {
    case none
    case atStart
    case minutes(Int)
    case custom
}

struct ScheduleEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var store: TaskManager
    let task: TaskItem

    @State private var inputMode: ScheduleInputMode = .handwriting
    @State private var wheelTimeStep: WheelTimeStep = .start
    @State private var tempStart: Date
    @State private var tempEnd: Date
    @State private var reminderChoice: ReminderChoice
    @State private var customHours: Int
    @State private var customMinutes: Int

    @State private var startDrawing = PKDrawing()
    @State private var endDrawing = PKDrawing()
    @State private var recognizedStart: TimeOfDay?
    @State private var recognizedEnd: TimeOfDay?
    @State private var startError: String?
    @State private var endError: String?
    @State private var isRecognizingStart = false
    @State private var isRecognizingEnd = false
    @State private var startRecognitionToken = UUID()
    @State private var endRecognitionToken = UUID()
    @State private var startRecognitionWorkItem: DispatchWorkItem?
    @State private var endRecognitionWorkItem: DispatchWorkItem?

    init(task: TaskItem, store: TaskManager) {
        self.task = task
        self.store = store

        let start = Self.roundedToMinute(task.startDate)
        let rawEnd = Self.roundedToMinute(task.endDate)
        let endOfDay = Calendar.current.date(
            bySettingHour: 23,
            minute: 59,
            second: 0,
            of: start
        ) ?? start
        let proposedEnd = min(start.addingTimeInterval(3600), endOfDay)
        let end = Calendar.current.isDate(start, inSameDayAs: rawEnd) && rawEnd > start
            ? rawEnd
            : proposedEnd
        _tempStart = State(initialValue: start)
        _tempEnd = State(initialValue: end)

        switch task.notificationLeadMinutes {
        case nil:
            _reminderChoice = State(initialValue: .none)
            _customHours = State(initialValue: 0)
            _customMinutes = State(initialValue: 15)
        case .some(0):
            _reminderChoice = State(initialValue: .atStart)
            _customHours = State(initialValue: 0)
            _customMinutes = State(initialValue: 15)
        case .some(let lead) where [5, 10, 30, 60].contains(lead):
            _reminderChoice = State(initialValue: .minutes(lead))
            _customHours = State(initialValue: 0)
            _customMinutes = State(initialValue: 15)
        case .some(let lead):
            _reminderChoice = State(initialValue: .custom)
            _customHours = State(initialValue: lead / 60)
            _customMinutes = State(initialValue: lead % 60)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PlannerBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("現在  \(Self.timeString(task.startDate))〜\(Self.timeString(task.endDate))")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .scheduleContentSurface(cornerRadius: 12)

                        Picker("入力方法", selection: $inputMode) {
                            ForEach(ScheduleInputMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        if inputMode == .handwriting {
                            handwritingEditor
                        } else {
                            wheelEditor
                        }

                        reminderEditor
                    }
                    .padding()
                    .containerRelativeFrame(.horizontal)
                }
            }
            .navigationTitle("時間と通知を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .font(.headline)
                        .disabled(!canSave)
                }
            }
        }
        .presentationDetents([.large])
        .onDisappear {
            startRecognitionWorkItem?.cancel()
            endRecognitionWorkItem?.cancel()
        }
    }

    private var handwritingEditor: some View {
        VStack(alignment: .leading, spacing: 16) {
            handwritingCard(
                title: "開始時刻を書いてください",
                example: "例：9:30（午前9時30分）",
                drawing: $startDrawing,
                recognizedTime: recognizedStart,
                isRecognizing: isRecognizingStart,
                errorMessage: startError,
                onChanged: scheduleStartRecognition,
                onClear: clearStart
            )

            if recognizedStart != nil {
                handwritingCard(
                    title: "終了時刻はどうしますか？",
                    example: "例：10:30",
                    drawing: $endDrawing,
                    recognizedTime: recognizedEnd,
                    isRecognizing: isRecognizingEnd,
                    errorMessage: endError,
                    onChanged: scheduleEndRecognition,
                    onClear: clearEnd
                )
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if let range = selectedRange, inputMode == .handwriting {
                Label(
                    "\(Self.timeString(range.start))〜\(Self.timeString(range.end))",
                    systemImage: "checkmark.circle.fill"
                )
                .font(.title3.bold())
                .foregroundColor(.green)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 8)
            }

            Text("Apple Pencil専用の入力欄です。うまく読み取れないときは「ホイール」に切り替えてみてください。")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .animation(.easeInOut(duration: 0.2), value: recognizedStart != nil)
    }

    private func handwritingCard(
        title: String,
        example: String,
        drawing: Binding<PKDrawing>,
        recognizedTime: TimeOfDay?,
        isRecognizing: Bool,
        errorMessage: String?,
        onChanged: @escaping (PKDrawing) -> Void,
        onClear: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(example).font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button("書き直す", action: onClear)
                    .font(.caption)
            }

            HandwrittenTimeCanvas(drawing: drawing, onDrawingChanged: onChanged)
                .frame(height: 120)
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color(uiColor: .separator), lineWidth: 0.5)
                }

            if isRecognizing {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("時刻を読み取っています…")
                }
                .font(.caption)
                .foregroundColor(.secondary)
            } else if let recognizedTime {
                Label("\(recognizedTime.formatted) と認識しました", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.bold())
                    .foregroundColor(.green)
            } else if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
        .padding()
        .scheduleContentSurface()
    }

    private var wheelEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(wheelTimeStep == .start ? "開始時刻を設定" : "終了時刻を設定")
                    .font(.headline)
                Spacer()
                Text(wheelTimeStep == .start ? "1 / 2" : "2 / 2")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            DatePicker(
                wheelTimeStep == .start ? "開始時刻" : "終了時刻",
                selection: wheelTimeStep == .start ? $tempStart : $tempEnd,
                in: wheelTimeStep == .start ? dayStart...dayEnd : tempStart...dayEnd,
                displayedComponents: .hourAndMinute
            )
            .datePickerStyle(.wheel)
            .labelsHidden()
            .id(wheelTimeStep)
            .frame(maxWidth: .infinity)

            if wheelTimeStep == .start {
                wheelStepButton("終了時刻へ", systemImage: "arrow.right") {
                    wheelTimeStep = .end
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            } else {
                HStack {
                    Text("開始  \(Self.timeString(tempStart))")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    wheelStepButton("変更", systemImage: "arrow.uturn.backward") {
                        wheelTimeStep = .start
                    }
                    .accessibilityLabel("開始時刻を変更")
                }
            }

            if wheelTimeStep == .end && tempEnd <= tempStart {
                Label("終了時刻は開始時刻より後にしてください。", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
        .padding()
        .scheduleContentSurface()
        .onChange(of: tempStart) { _, newStart in
            guard tempEnd <= newStart else { return }
            tempEnd = min(newStart.addingTimeInterval(3600), dayEnd)
        }
    }

    @ViewBuilder
    private func wheelStepButton(
        _ title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        if #available(iOS 26.0, *) {
            Button(title, systemImage: systemImage, action: action)
                .buttonStyle(.glass)
                .controlSize(.regular)
        } else {
            Button(title, systemImage: systemImage, action: action)
                .buttonStyle(.bordered)
                .controlSize(.regular)
        }
    }

    private var reminderEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("通知", systemImage: "bell.fill")
                .font(.headline)

            Picker("通知タイミング", selection: $reminderChoice) {
                Text("通知なし").tag(ReminderChoice.none)
                Text("開始時刻").tag(ReminderChoice.atStart)
                Text("5分前").tag(ReminderChoice.minutes(5))
                Text("10分前").tag(ReminderChoice.minutes(10))
                Text("30分前").tag(ReminderChoice.minutes(30))
                Text("60分前").tag(ReminderChoice.minutes(60))
                Text("カスタム").tag(ReminderChoice.custom)
            }
            .pickerStyle(.menu)

            if reminderChoice == .custom {
                HStack(spacing: 12) {
                    Picker("時間", selection: $customHours) {
                        ForEach(0...24, id: \.self) { hour in
                            Text("\(hour)時間").tag(hour)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(maxWidth: .infinity, maxHeight: 110)

                    Picker("分", selection: $customMinutes) {
                        ForEach(0...(customHours == 24 ? 0 : 59), id: \.self) { minute in
                            Text("\(minute)分").tag(minute)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(maxWidth: .infinity, maxHeight: 110)
                }
                .onChange(of: customHours) { _, hours in
                    if hours == 24 {
                        customMinutes = 0
                    }
                }

                if customLeadMinutes == nil {
                    Label("カスタム通知は開始時刻の1分以上前に設定してください。", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }

            if let notificationDate, notificationDate <= Date() {
                Label(
                    "通知予定時刻を過ぎています。設定は保存されますが、今回は通知されません。",
                    systemImage: "bell.slash.fill"
                )
                .font(.caption)
                .foregroundColor(.orange)
            }
        }
        .padding()
        .scheduleContentSurface()
    }

    private var selectedRange: (start: Date, end: Date)? {
        switch inputMode {
        case .handwriting:
            guard let recognizedStart,
                  let recognizedEnd,
                  let start = recognizedStart.date(on: task.startDate),
                  let end = recognizedEnd.date(on: task.startDate),
                  end > start else {
                return nil
            }
            return (start, end)
        case .wheel:
            guard wheelTimeStep == .end,
                  Calendar.current.isDate(tempStart, inSameDayAs: tempEnd),
                  tempEnd > tempStart else {
                return nil
            }
            return (Self.roundedToMinute(tempStart), Self.roundedToMinute(tempEnd))
        }
    }

    private var customLeadMinutes: Int? {
        let total = customHours * 60 + customMinutes
        return (1...1440).contains(total) ? total : nil
    }

    private var selectedLeadMinutes: Int? {
        switch reminderChoice {
        case .none:
            return nil
        case .atStart:
            return 0
        case .minutes(let minutes):
            return minutes
        case .custom:
            return customLeadMinutes
        }
    }

    private var notificationDate: Date? {
        guard reminderChoice != .none,
              let range = selectedRange,
              let leadMinutes = selectedLeadMinutes else {
            return nil
        }
        return range.start.addingTimeInterval(-Double(leadMinutes) * 60)
    }

    private var canSave: Bool {
        guard selectedRange != nil else { return false }
        if reminderChoice == .custom {
            return customLeadMinutes != nil
        }
        return true
    }

    private var dayStart: Date {
        Calendar.current.startOfDay(for: task.startDate)
    }

    private var dayEnd: Date {
        Calendar.current.date(
            bySettingHour: 23,
            minute: 59,
            second: 0,
            of: task.startDate
        ) ?? task.startDate
    }

    private func scheduleStartRecognition(_ drawing: PKDrawing) {
        startRecognitionWorkItem?.cancel()
        startRecognitionToken = UUID()
        let token = startRecognitionToken
        recognizedStart = nil
        startError = nil
        isRecognizingStart = !drawing.strokes.isEmpty
        clearEnd()
        guard !drawing.strokes.isEmpty else { return }

        let workItem = DispatchWorkItem {
            HandwrittenTimeRecognizer.recognize(drawing: drawing) { result in
                guard token == startRecognitionToken else { return }
                isRecognizingStart = false
                handleStartRecognition(result)
            }
        }
        startRecognitionWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: workItem)
    }

    private func scheduleEndRecognition(_ drawing: PKDrawing) {
        endRecognitionWorkItem?.cancel()
        endRecognitionToken = UUID()
        let token = endRecognitionToken
        recognizedEnd = nil
        endError = nil
        isRecognizingEnd = !drawing.strokes.isEmpty
        guard !drawing.strokes.isEmpty else { return }

        let workItem = DispatchWorkItem {
            HandwrittenTimeRecognizer.recognize(drawing: drawing) { result in
                guard token == endRecognitionToken else { return }
                isRecognizingEnd = false
                handleEndRecognition(result)
            }
        }
        endRecognitionWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: workItem)
    }

    private func handleStartRecognition(_ result: Result<[String], Error>) {
        switch result {
        case .success(let candidates):
            guard let parsed = candidates.compactMap(HandwrittenTimeParser.parse).first else {
                startError = recognitionFailureMessage(candidates: candidates)
                return
            }
            withAnimation {
                recognizedStart = parsed
            }
        case .failure(let error):
            startError = error.localizedDescription
        }
    }

    private func handleEndRecognition(_ result: Result<[String], Error>) {
        switch result {
        case .success(let candidates):
            guard let parsed = candidates.compactMap(HandwrittenTimeParser.parse).first else {
                endError = recognitionFailureMessage(candidates: candidates)
                return
            }
            guard let start = recognizedStart?.date(on: task.startDate),
                  let end = parsed.date(on: task.startDate),
                  end > start else {
                endError = "終了時刻は同じ日内で開始時刻より後にしてください。"
                return
            }
            recognizedEnd = parsed
        case .failure(let error):
            endError = error.localizedDescription
        }
    }

    private func recognitionFailureMessage(candidates: [String]) -> String {
        if let candidate = candidates.first, !candidate.isEmpty {
            return "「\(candidate)」と読み取りました。9:30のように書き直してください。"
        }
        return "時刻を読み取れませんでした。9:30のように書き直してください。"
    }

    private func clearStart() {
        startRecognitionWorkItem?.cancel()
        startRecognitionToken = UUID()
        startDrawing = PKDrawing()
        recognizedStart = nil
        startError = nil
        isRecognizingStart = false
        clearEnd()
    }

    private func clearEnd() {
        endRecognitionWorkItem?.cancel()
        endRecognitionToken = UUID()
        endDrawing = PKDrawing()
        recognizedEnd = nil
        endError = nil
        isRecognizingEnd = false
    }

    private func save() {
        guard let range = selectedRange else { return }
        if store.updateSchedule(
            id: task.id,
            start: range.start,
            end: range.end,
            notificationLeadMinutes: selectedLeadMinutes
        ) {
            dismiss()
        }
    }

    private static func roundedToMinute(_ date: Date) -> Date {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return calendar.date(from: components) ?? date
    }

    private static func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.calendar = Calendar.current
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}
