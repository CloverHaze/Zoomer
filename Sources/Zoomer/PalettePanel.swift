import AppKit

@MainActor
final class PalettePanel: NSPanel {
    struct Entry {
        let column: Int
        let row: Int
        let title: String
        let image: NSImage
        let enabled: Bool
        let select: (NSButton) -> Void
    }

    private final class EntryButton: NSButton {
        var select: ((NSButton) -> Void)?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        @objc func invoke() { select?(self) }
    }

    private let material = NSVisualEffectView()
    private var entries: [Entry] = []
    private var scale: CGFloat = 1
    private var grid: GridSize?
    private var gridWidth: CGFloat = 0
    var onRegion: ((CGRect) -> Void)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isFloatingPanel = true
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        material.material = .hudWindow
        material.blendingMode = .behindWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = 10
        material.layer?.masksToBounds = true
        contentView = material
        setAccessibilityLabel("Zoomer Palette")
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func configure(entries: [Entry], scale: CGFloat, grid: GridSize?, compact: Bool) {
        self.entries = entries
        self.scale = scale
        self.grid = grid
        gridWidth = (compact ? 140 : 216) * scale
        rebuild()
    }

    func setGrid(_ grid: GridSize) {
        self.grid = grid
        rebuild()
    }

    private func rebuild() {
        material.subviews.forEach { $0.removeFromSuperview() }
        let step = (29 * scale).rounded()
        let inset: CGFloat = 7
        let columns = (entries.map(\.column).max() ?? 0) + 1
        let rows = (entries.map(\.row).max() ?? -1) + 1
        let gridHeight = grid == nil ? 0 : gridWidth * 0.56
        let gap: CGFloat = rows > 0 && grid != nil ? 5 : 0
        let size = NSSize(width: max(step * CGFloat(columns), grid == nil ? 0 : gridWidth) + inset * 2,
                          height: step * CGFloat(rows) + inset * 2 + gridHeight + gap)
        setContentSize(size)
        for entry in entries {
            let button = EntryButton(frame: NSRect(x: inset + CGFloat(entry.column) * step,
                                                   y: size.height - inset - CGFloat(entry.row + 1) * step,
                                                   width: step, height: step))
            button.image = entry.image
            button.isBordered = false
            button.imageScaling = .scaleProportionallyUpOrDown
            button.contentTintColor = .labelColor
            button.toolTip = entry.title
            button.setAccessibilityLabel(entry.title)
            button.isEnabled = entry.enabled
            button.select = entry.select
            button.target = button
            button.action = #selector(EntryButton.invoke)
            material.addSubview(button)
        }
        if let grid {
            let view = PaletteGrid(frame: NSRect(x: (size.width - gridWidth) / 2, y: inset,
                                                  width: gridWidth, height: gridHeight),
                                   grid: grid, select: { [weak self] in self?.onRegion?($0) })
            material.addSubview(view)
        }
        invalidateShadow()
    }
}

@MainActor
private final class PaletteGrid: NSView {
    private let grid: GridSize
    private let select: (CGRect) -> Void
    private var start: (column: Int, row: Int)?
    private var selection: CGRect?

    init(frame: CGRect, grid: GridSize, select: @escaping (CGRect) -> Void) {
        self.grid = GridSize(columns: min(max(1, grid.columns), 64), rows: min(max(1, grid.rows), 64))
        self.select = select
        super.init(frame: frame)
        setAccessibilityLabel("Window placement grid")
    }

    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let clip = NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5)
        clip.addClip()
        NSColor.labelColor.withAlphaComponent(0.08).setFill()
        bounds.fill()
        if let selection {
            NSColor.controlAccentColor.withAlphaComponent(0.54).setFill()
            WindowGeometry.resolve(selection, in: bounds).fill()
        }
        let lines = NSBezierPath()
        for column in 0...grid.columns {
            let x = bounds.width * CGFloat(column) / CGFloat(grid.columns)
            lines.move(to: CGPoint(x: x, y: 0))
            lines.line(to: CGPoint(x: x, y: bounds.height))
        }
        for row in 0...grid.rows {
            let y = bounds.height * CGFloat(row) / CGFloat(grid.rows)
            lines.move(to: CGPoint(x: 0, y: y))
            lines.line(to: CGPoint(x: bounds.width, y: y))
        }
        lines.lineWidth = 0.65
        NSColor.labelColor.withAlphaComponent(0.28).setStroke()
        lines.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        start = cell(event)
        update(event)
    }

    override func mouseDragged(with event: NSEvent) { update(event) }

    override func mouseUp(with event: NSEvent) {
        update(event)
        if let selection { select(selection) }
        start = nil
        selection = nil
        needsDisplay = true
    }

    private func cell(_ event: NSEvent) -> (column: Int, row: Int) {
        let point = convert(event.locationInWindow, from: nil)
        let x = Int((point.x / bounds.width * CGFloat(grid.columns)).rounded(.down))
        let y = Int((point.y / bounds.height * CGFloat(grid.rows)).rounded(.down))
        return (min(max(x, 0), grid.columns - 1), min(max(y, 0), grid.rows - 1))
    }

    private func update(_ event: NSEvent) {
        guard let start else { return }
        let end = cell(event)
        selection = CGRect(x: CGFloat(min(start.column, end.column)) / CGFloat(grid.columns),
                           y: CGFloat(min(start.row, end.row)) / CGFloat(grid.rows),
                           width: CGFloat(abs(start.column - end.column) + 1) / CGFloat(grid.columns),
                           height: CGFloat(abs(start.row - end.row) + 1) / CGFloat(grid.rows))
        needsDisplay = true
    }
}
