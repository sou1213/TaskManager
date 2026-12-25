import SwiftUI
import PencilKit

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
