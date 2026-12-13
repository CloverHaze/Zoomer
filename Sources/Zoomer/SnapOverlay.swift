import AppKit

@MainActor
final class SnapOverlay {
    private var panels: [NSPanel] = []
    private var lastTargets: [SnapDropTarget] = []
    private var lastSelection: Int?
    private var lastOutline = false

    func show(_ targets: [SnapDropTarget], selected: Int?, outlined: Bool) {
        guard targets != lastTargets || selected != lastSelection || outlined != lastOutline else { return }
        hide()
        guard let primaryTop = NSScreen.screens.first?.frame.maxY else { return }
        lastTargets = targets
        lastSelection = selected
        lastOutline = outlined
        for (index, target) in targets.enumerated() {
            let frame = WindowGeometry.flip(target.frame, primaryTop: primaryTop)
            guard frame.width > 0, frame.height > 0 else { continue }
            let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            panel.hidesOnDeactivate = false
            panel.ignoresMouseEvents = true
            panel.isOpaque = false
            panel.hasShadow = false
            panel.backgroundColor = .clear
            panel.contentView = Outline(frame: NSRect(origin: .zero, size: frame.size),
                                        selected: selected == index, dashed: outlined)
            panel.orderFrontRegardless()
            panels.append(panel)
        }
    }

    func hide() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
        lastTargets = []
        lastSelection = nil
        lastOutline = false
    }

    private final class Outline: NSView {
        private let selected: Bool
        private let dashed: Bool

        init(frame: CGRect, selected: Bool, dashed: Bool) {
            self.selected = selected
            self.dashed = dashed
            super.init(frame: frame)
        }

        required init?(coder: NSCoder) { nil }

        override func draw(_ dirtyRect: CGRect) {
            let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 8, yRadius: 8)
            let accent = NSColor.controlAccentColor
            if selected {
                accent.withAlphaComponent(dashed ? 0.22 : 0.26).setFill()
                shape.fill()
            } else {
                NSColor.black.withAlphaComponent(0.10).setFill()
                shape.fill()
            }
            if dashed {
                shape.setLineDash([5, 4], count: 2, phase: 0)
                shape.lineWidth = 2
                (selected ? NSColor.white : NSColor.white.withAlphaComponent(0.8)).setStroke()
            } else {
                shape.lineWidth = 2
                accent.withAlphaComponent(0.9).setStroke()
            }
            shape.stroke()
        }
    }
}
