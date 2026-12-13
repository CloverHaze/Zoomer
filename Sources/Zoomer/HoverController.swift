import AppKit
import ApplicationServices

extension HoverModifier {
    var flag: NSEvent.ModifierFlags {
        switch self {
        case .globe: return .function
        case .control: return .control
        case .option: return .option
        case .shift: return .shift
        case .command: return .command
        }
    }
}

extension ShortcutModifier {
    var flag: NSEvent.ModifierFlags {
        switch self {
        case .control: return .control
        case .option: return .option
        case .shift: return .shift
        case .command: return .command
        }
    }
}

@MainActor
final class HoverController: NSObject {
    private struct Gesture {
        let operation: HoverSettings.Operation
        let window: AXUIElement
        let initialPointer: CGPoint
        let initialFrame: CGRect
        var handle: CGPoint?
        var lastPointer: CGPoint
        var changed = false
    }

    private let engine: WindowEngine
    private let store: ActionStore
    private var timer: Timer?
    private var gesture: Gesture?
    private var missedPointer: CGPoint?
    private var missedOperation: HoverSettings.Operation?
    var isPaused: (() -> Bool)?

    init(engine: WindowEngine, store: ActionStore) {
        self.engine = engine
        self.store = store
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 35, target: self, selector: #selector(update), userInfo: nil, repeats: true)
        timer.tolerance = 0.005
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(reset), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        reset()
    }

    @objc func reset() {
        finish()
        missedPointer = nil
        missedOperation = nil
    }

    private func finish() {
        if let gesture, gesture.changed { engine.recordGesture(from: gesture.initialFrame, for: gesture.window) }
        gesture = nil
    }

    @objc private func update() {
        let preferences = store.input.hover
        guard preferences.enabled, NSEvent.pressedMouseButtons == 0, isPaused?() != true, AXIsProcessTrusted() else {
            if gesture != nil || missedOperation != nil { reset() }
            return
        }
        let flags = NSEvent.modifierFlags
        let keys = Set(HoverModifier.allCases.filter { flags.contains($0.flag) })
        guard let operation = preferences.operation(for: keys),
              let pointer = CGEvent(source: nil)?.location else { reset(); return }
        if gesture?.operation != operation {
            finish()
            guard pointer != missedPointer || operation != missedOperation else { return }
            guard let window = try? engine.windowForMoveGesture(at: pointer),
                  let frame = try? engine.frame(of: window) else {
                missedPointer = pointer
                missedOperation = operation
                return
            }
            let nearest = preferences.corner == .nearest ? HoverGeometry.handle(near: pointer, in: frame) : nil
            gesture = Gesture(operation: operation, window: window, initialPointer: pointer,
                              initialFrame: frame, handle: nearest, lastPointer: pointer)
        }
        guard var state = gesture, state.lastPointer != pointer else { return }
        let offset = CGPoint(x: pointer.x - state.initialPointer.x, y: pointer.y - state.initialPointer.y)
        state.lastPointer = pointer
        do {
            switch state.operation {
            case .move:
                try engine.setFrame(state.initialFrame.offsetBy(dx: offset.x, dy: offset.y), for: state.window,
                                    recordHistory: false)
            case .resize:
                let fallback = HoverGeometry.handle(near: state.initialPointer, in: state.initialFrame)
                let handle = state.handle ?? HoverGeometry.handle(moving: offset, fallback: fallback)
                state.handle = handle
                let target = HoverGeometry.resize(state.initialFrame, by: offset, from: handle)
                try engine.setHoverFrame(target, for: state.window, fixedCorner: CGPoint(x: 1 - handle.x, y: 1 - handle.y))
            }
            state.changed = true
        } catch {
            // An app can clamp a gesture at its minimum size while the user continues moving the mouse.
        }
        gesture = state
    }
}
