import AppKit

@MainActor
final class RegionSelector {
    private var panels: [SelectionPanel] = []
    private var onCancel: (() -> Void)?

    var isSelecting: Bool { !panels.isEmpty }

    func begin(preferredDisplay: CGDirectDisplayID, grids: (landscape: GridSize, portrait: GridSize)? = nil,
               onCancel: (() -> Void)? = nil, onSelect: @escaping (SnapDropTarget) -> Void) {
        cancel()
        let screens = NSScreen.screens
        guard let primaryTop = screens.first?.frame.maxY else { onCancel?(); return }
        self.onCancel = onCancel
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
            let grid = grids.map { GridGeometry.normalized(usableFrame.height > usableFrame.width ? $0.portrait : $0.landscape) }
            let view = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size), usableFrame: usableFrame,
                                     grid: grid)
            view.onCancel = { [weak self] in self?.cancel() }
            view.onComplete = { [weak self] selection in
                self?.dismiss()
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
        let callback = onCancel
        dismiss()
        callback?()
    }

    private func dismiss() {
        onCancel = nil
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
    }

    private final class SelectionPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
    }

    private final class SelectionView: NSView {
        let usableFrame: CGRect
        let grid: GridSize?
        var onComplete: ((CGRect) -> Void)?
        var onCancel: (() -> Void)?
        private var start: CGPoint?
        private var selection: CGRect?

        init(frame: CGRect, usableFrame: CGRect, grid: GridSize?) {
            self.usableFrame = usableFrame
            self.grid = grid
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
            if let grid { drawGrid(grid) }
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

        private func drawGrid(_ grid: GridSize) {
            let lines = NSBezierPath()
            for column in 0...grid.columns {
                let x = usableFrame.minX + usableFrame.width * CGFloat(column) / CGFloat(grid.columns)
                lines.move(to: CGPoint(x: x, y: usableFrame.minY))
                lines.line(to: CGPoint(x: x, y: usableFrame.maxY))
            }
            for row in 0...grid.rows {
                let y = usableFrame.minY + usableFrame.height * CGFloat(row) / CGFloat(grid.rows)
                lines.move(to: CGPoint(x: usableFrame.minX, y: y))
                lines.line(to: CGPoint(x: usableFrame.maxX, y: y))
            }
            NSColor.white.withAlphaComponent(0.50).setStroke()
            lines.lineWidth = 0.7
            lines.stroke()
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
            if let selection, (grid != nil || (selection.width >= 8 && selection.height >= 8)) {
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
            if let grid {
                selection = GridGeometry.selection(from: start, to: endpoint, in: usableFrame, grid: grid)
            } else {
                selection = WindowGeometry.selection(from: start, to: endpoint, within: usableFrame)
            }
            needsDisplay = true
        }
    }
}
