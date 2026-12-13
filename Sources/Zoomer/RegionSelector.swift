import AppKit

@MainActor
final class RegionSelector {
    private var panels: [SelectionPanel] = []

    var isSelecting: Bool { !panels.isEmpty }

    func begin(preferredDisplay: CGDirectDisplayID, onSelect: @escaping (SnapDropTarget) -> Void) {
        cancel()
        let screens = NSScreen.screens
        guard let primaryTop = screens.first?.frame.maxY else { return }
        var preferredPanel: SelectionPanel?
        for screen in screens {
            let panel = SelectionPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                       backing: .buffered, defer: false)
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.isFloatingPanel = true
            panel.hidesOnDeactivate = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.acceptsMouseMovedEvents = true

            let usableFrame = screen.visibleFrame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
            let view = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size), usableFrame: usableFrame)
            view.onCancel = { [weak self] in self?.cancel() }
            view.onComplete = { [weak self] selection in
                self?.cancel()
                let selected = selection.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY)
                onSelect(SnapDropTarget(frame: WindowGeometry.flip(selected, primaryTop: primaryTop),
                                        bounds: WindowGeometry.flip(screen.visibleFrame, primaryTop: primaryTop)))
            }
            panel.contentView = view
            panel.setFrame(screen.frame, display: false)
            panel.makeFirstResponder(view)
            panels.append(panel)
            let screenID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            if screenID?.uint32Value == preferredDisplay { preferredPanel = panel }
            panel.orderFrontRegardless()
        }
        (preferredPanel ?? panels.first)?.makeKey()
    }

    func cancel() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
    }

    private final class SelectionPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
    }

    private final class SelectionView: NSView {
        let usableFrame: CGRect
        var onComplete: ((CGRect) -> Void)?
        var onCancel: (() -> Void)?
        private var start: CGPoint?
        private var selection: CGRect?

        init(frame: CGRect, usableFrame: CGRect) {
            self.usableFrame = usableFrame
            super.init(frame: frame)
            setAccessibilityLabel("Select a window region")
        }

        required init?(coder: NSCoder) { nil }

        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            super.resetCursorRects()
            addCursorRect(bounds, cursor: .crosshair)
        }

        override func draw(_ dirtyRect: CGRect) {
            let shade = NSBezierPath(rect: bounds)
            if let selection { shade.appendRect(selection) }
            shade.windingRule = .evenOdd
            NSColor.black.withAlphaComponent(0.20).setFill()
            shade.fill()
            guard let selection, selection.width > 0, selection.height > 0 else { return }
            let outline = NSBezierPath(rect: selection.insetBy(dx: 0.5, dy: 0.5))
            outline.lineWidth = 1
            NSColor.black.withAlphaComponent(0.45).setStroke()
            outline.stroke()
            outline.lineWidth = 2
            outline.setLineDash([4, 3], count: 2, phase: 0)
            NSColor.white.setStroke()
            outline.stroke()
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeKey()
            window?.makeFirstResponder(self)
            start = convert(event.locationInWindow, from: nil)
            update(event)
        }

        override func mouseDragged(with event: NSEvent) { update(event) }

        override func mouseUp(with event: NSEvent) {
            update(event)
            if let selection, selection.width >= 8, selection.height >= 8 {
                onComplete?(selection)
            } else {
                start = nil
                selection = nil
                needsDisplay = true
            }
        }

        override func rightMouseDown(with event: NSEvent) { onCancel?() }
        override func cancelOperation(_ sender: Any?) { onCancel?() }

        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 { onCancel?() } else { super.keyDown(with: event) }
        }

        private func update(_ event: NSEvent) {
            guard let start else { return }
            let endpoint = convert(event.locationInWindow, from: nil)
            selection = WindowGeometry.selection(from: start, to: endpoint, within: usableFrame)
            needsDisplay = true
        }
    }
}
