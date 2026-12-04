import Cocoa

final class ToolbarWindow: NSWindow {
    static let toolbarWidth: CGFloat = 72.0
    static let collapsedHeight: CGFloat = 636.0
    static let expandedExtraHeight: CGFloat = 204.0

    let toolbarView: ToolbarContainerView
    private let state: AppState
    var onScreenChanged: ((NSScreen?) -> Void)?

    init(state: AppState, screen: NSScreen) {
        self.state = state
        let initialHeight = ToolbarWindow.collapsedHeight
        let x = screen.visibleFrame.maxX - ToolbarWindow.toolbarWidth - 36.0
        let y = max(screen.visibleFrame.minY + 40.0, screen.visibleFrame.maxY - initialHeight - 80.0)
        let frame = NSRect(x: x, y: y, width: ToolbarWindow.toolbarWidth, height: initialHeight)

        self.toolbarView = ToolbarContainerView(state: state, frame: NSRect(origin: .zero, size: frame.size))

        super.init(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isMovableByWindowBackground = false
        self.contentView = toolbarView

        self.toolbarView.onDragStart = { [weak self] screenPoint in
            self?.beginDrag(at: screenPoint)
        }
        self.toolbarView.onDragMove = { [weak self] screenPoint in
            self?.updateDrag(to: screenPoint)
        }
        self.toolbarView.onDragEnd = { [weak self] in
            self?.endDrag()
        }
    }

    private var dragGrabOffset: NSPoint?

    override var canBecomeKey: Bool { return true }
    override var canBecomeMain: Bool { return true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        return frameRect
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            state.activeTool = .cursor
            return
        }
        if state.isSpotlightActive {
            if event.keyCode == 126 || event.charactersIgnoringModifiers == "+" || event.charactersIgnoringModifiers == "=" {
                state.adjustSpotlightRadius(by: 20.0)
                return
            }
            if event.keyCode == 125 || event.charactersIgnoringModifiers == "-" {
                state.adjustSpotlightRadius(by: -20.0)
                return
            }
        }
        super.keyDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        if state.isSpotlightActive {
            let rawDelta: CGFloat
            if event.hasPreciseScrollingDeltas {
                rawDelta = event.scrollingDeltaY * 1.5
            } else {
                let step = (event.scrollingDeltaY != 0) ? event.scrollingDeltaY : event.deltaY
                rawDelta = step * 14.0
            }
            if rawDelta != 0 {
                state.adjustSpotlightRadius(by: rawDelta)
                return
            }
        }
        super.scrollWheel(with: event)
    }

    func syncWithState(_ state: AppState) {
        let desiredHeight = ToolbarWindow.collapsedHeight + (state.isColorTrayExpanded ? ToolbarWindow.expandedExtraHeight : 0.0)
        if abs(self.frame.height - desiredHeight) > 0.5 {
            // Keep top edge anchored when expanding/collapsing color tray
            let topY = self.frame.maxY
            var newOriginY = topY - desiredHeight
            if let screenFrame = (self.screen ?? NSScreen.main)?.visibleFrame {
                newOriginY = max(screenFrame.minY + 8.0, min(newOriginY, screenFrame.maxY - desiredHeight))
            }
            let newFrame = NSRect(x: self.frame.origin.x, y: newOriginY, width: ToolbarWindow.toolbarWidth, height: desiredHeight)
            self.setFrame(newFrame, display: true, animate: false)
            self.toolbarView.frame = NSRect(origin: .zero, size: newFrame.size)
        }
        self.toolbarView.refreshFromState()
    }

    private func beginDrag(at screenPoint: NSPoint) {
        dragGrabOffset = NSPoint(
            x: screenPoint.x - frame.origin.x,
            y: screenPoint.y - frame.origin.y
        )
    }

    private func updateDrag(to screenPoint: NSPoint) {
        guard let offset = dragGrabOffset else { return }
        let previousScreen = self.screen
        var newOrigin = NSPoint(
            x: screenPoint.x - offset.x,
            y: screenPoint.y - offset.y
        )

        // Clamp within union of all screens so toolbar stays accessible even on multi-monitor setups
        let allScreensRect = NSScreen.screens.reduce(NSRect.null) { $0.union($1.frame) }
        if !allScreensRect.isNull {
            newOrigin.x = max(allScreensRect.minX, min(newOrigin.x, allScreensRect.maxX - frame.width))
            newOrigin.y = max(allScreensRect.minY, min(newOrigin.y, allScreensRect.maxY - frame.height))
        }

        self.setFrameOrigin(newOrigin)
        if self.screen != previousScreen {
            onScreenChanged?(self.screen)
        }
    }

    private func endDrag() {
        dragGrabOffset = nil
    }
}

// MARK: - Custom CoreGraphics Icon Kinds

enum ToolbarIconKind {
    case symbol(String)
    case dashedLine
    case eraser
    case spotlight
    case brushDot
    case dragHandle
}

// MARK: - Container View

final class ToolbarContainerView: NSView {
    private let state: AppState
    var onDragStart: ((NSPoint) -> Void)?
    var onDragMove: ((NSPoint) -> Void)?
    var onDragEnd: (() -> Void)?

    private var dragHandle: DragHandleView!
    private var visibilityButton: ToolbarIconButton!
    private var cursorButton: ToolbarIconButton!
    private var penButton: ToolbarIconButton!
    private var lineButton: ToolbarIconButton!
    private var rectButton: ToolbarIconButton!
    private var circleButton: ToolbarIconButton!
    private var dashedButton: ToolbarIconButton!
    private var eraserButton: ToolbarIconButton!
    private var spotlightButton: ToolbarIconButton!
    private var brushSizeButton: ToolbarIconButton!
    private var paletteButton: ToolbarIconButton!
    private var colorTrayView: ColorTrayView!
    private var clearButton: ToolbarIconButton!
    private var exitButton: ExitCapButton!

    private var dividers: [DividerView] = []

    init(state: AppState, frame: NSRect) {
        self.state = state
        super.init(frame: frame)
        buildControls()
        refreshFromState()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { return true }
    override var isOpaque: Bool { return false }

    private func buildControls() {
        dragHandle = DragHandleView(frame: .zero)
        dragHandle.toolTip = "Drag Toolbar"
        dragHandle.onDragStart = { [weak self] point in
            self?.onDragStart?(point)
        }
        dragHandle.onDragMove = { [weak self] point in
            self?.onDragMove?(point)
        }
        dragHandle.onDragEnd = { [weak self] in
            self?.onDragEnd?()
        }
        addSubview(dragHandle)

        visibilityButton = makeButton(icon: .symbol("eye"), tooltip: "Toggle Visibility") { [weak self] in
            self?.state.toggleVisibility()
        }
        cursorButton = makeButton(icon: .symbol("cursorarrow"), tooltip: "Cursor (Interact)") { [weak self] in
            self?.state.activeTool = .cursor
        }
        penButton = makeButton(icon: .symbol("pencil"), tooltip: "Pen Tool") { [weak self] in
            self?.state.activeTool = .pen
        }
        lineButton = makeButton(icon: .symbol("line.diagonal"), tooltip: "Line Tool") { [weak self] in
            self?.state.activeTool = .line
        }
        rectButton = makeButton(icon: .symbol("rectangle"), tooltip: "Rectangle Tool") { [weak self] in
            self?.state.activeTool = .rect
        }
        circleButton = makeButton(icon: .symbol("circle"), tooltip: "Circle Tool") { [weak self] in
            self?.state.activeTool = .circle
        }
        dashedButton = makeButton(icon: .dashedLine, tooltip: "Solid Line Active") { [weak self] in
            self?.state.toggleDashed()
        }
        eraserButton = makeButton(icon: .eraser, tooltip: "Eraser") { [weak self] in
            self?.state.activeTool = .eraser
        }
        spotlightButton = makeButton(icon: .spotlight, tooltip: "Punto de enfoque (Scroll: tamaño)") { [weak self] in
            guard let self = self else { return }
            self.state.activeTool = (self.state.activeTool == .spotlight) ? .cursor : .spotlight
        }
        brushSizeButton = makeButton(icon: .brushDot, tooltip: "Brush Size: 5px") { [weak self] in
            self?.state.cycleBrushSize()
        }
        paletteButton = makeButton(icon: .symbol("paintpalette"), tooltip: "Color Palette") { [weak self] in
            self?.state.isColorTrayExpanded.toggle()
        }

        colorTrayView = ColorTrayView(colors: AppTheme.palette) { [weak self] color in
            self?.state.activeColor = color
            self?.state.isColorTrayExpanded = false
        }
        addSubview(colorTrayView)

        clearButton = makeButton(icon: .symbol("trash"), tooltip: "Clear Screen") { [weak self] in
            self?.state.clearCanvas()
        }

        exitButton = ExitCapButton(frame: .zero)
        exitButton.toolTip = "Quit Epic Pen Clone"
        exitButton.onClick = {
            NSApp.terminate(nil)
        }
        addSubview(exitButton)

        for _ in 0..<3 {
            let d = DividerView(frame: .zero)
            dividers.append(d)
            addSubview(d)
        }
    }

    private func makeButton(icon: ToolbarIconKind, tooltip: String, action: @escaping () -> Void) -> ToolbarIconButton {
        let btn = ToolbarIconButton(iconKind: icon, onClick: action)
        btn.toolTip = tooltip
        addSubview(btn)
        return btn
    }

    func refreshFromState() {
        visibilityButton.iconKind = .symbol(state.isCanvasVisible ? "eye" : "eye.slash")
        visibilityButton.tintColor = state.isCanvasVisible ? AppTheme.accent : NSColor.gray
        visibilityButton.isActive = false

        cursorButton.isActive = (state.activeTool == .cursor)
        cursorButton.tintColor = cursorButton.isActive ? AppTheme.accent : AppTheme.iconInactive

        penButton.isActive = (state.activeTool == .pen)
        penButton.tintColor = penButton.isActive ? AppTheme.accent : AppTheme.iconInactive

        lineButton.isActive = (state.activeTool == .line)
        lineButton.tintColor = lineButton.isActive ? AppTheme.accent : AppTheme.iconInactive

        rectButton.isActive = (state.activeTool == .rect)
        rectButton.tintColor = rectButton.isActive ? AppTheme.accent : AppTheme.iconInactive

        circleButton.isActive = (state.activeTool == .circle)
        circleButton.tintColor = circleButton.isActive ? AppTheme.accent : AppTheme.iconInactive

        dashedButton.isActive = state.isDashed
        dashedButton.tintColor = state.isDashed ? AppTheme.accent : AppTheme.iconInactive
        dashedButton.toolTip = state.isDashed ? "Dashed Line Active" : "Solid Line Active"

        eraserButton.isActive = (state.activeTool == .eraser)
        eraserButton.tintColor = eraserButton.isActive ? AppTheme.accent : AppTheme.iconInactive

        spotlightButton.isActive = (state.activeTool == .spotlight)
        spotlightButton.tintColor = spotlightButton.isActive ? AppTheme.accent : AppTheme.iconInactive

        brushSizeButton.brushDotSize = state.brushSize
        brushSizeButton.tintColor = state.activeColor
        brushSizeButton.toolTip = "Brush Size: \(Int(state.brushSize))px"

        paletteButton.tintColor = state.activeColor
        paletteButton.isActive = state.isColorTrayExpanded

        colorTrayView.selectedColor = state.activeColor
        colorTrayView.isHidden = !state.isColorTrayExpanded

        clearButton.tintColor = AppTheme.redAccent
        clearButton.isActive = false

        layoutSubviews()
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        layoutSubviews()
    }

    private func layoutSubviews() {
        let w = bounds.width
        let btnSize: CGFloat = 42.0
        let btnX = (w - btnSize) * 0.5
        let spacing: CGFloat = 2.0

        var y: CGFloat = 0.0

        // Top drag handle
        dragHandle.frame = NSRect(x: 0, y: y, width: w, height: 34)
        y += 38

        // Eye
        visibilityButton.frame = NSRect(x: btnX, y: y, width: btnSize, height: btnSize)
        y += btnSize + 4

        dividers[0].frame = NSRect(x: 14, y: y, width: w - 28, height: 1)
        y += 6

        // Drawing tools + Spotlight
        let tools: [ToolbarIconButton] = [
            cursorButton, penButton, lineButton, rectButton, circleButton, dashedButton, eraserButton, spotlightButton
        ]
        for btn in tools {
            btn.frame = NSRect(x: btnX, y: y, width: btnSize, height: btnSize)
            y += btnSize + spacing
        }
        y += 3

        dividers[1].frame = NSRect(x: 14, y: y, width: w - 28, height: 1)
        y += 6

        // Brush size & Palette
        brushSizeButton.frame = NSRect(x: btnX, y: y, width: btnSize, height: btnSize)
        y += btnSize + spacing

        paletteButton.frame = NSRect(x: btnX, y: y, width: btnSize, height: 38)
        y += 40

        if state.isColorTrayExpanded {
            let trayHeight = ToolbarWindow.expandedExtraHeight - 6.0
            colorTrayView.frame = NSRect(x: 14, y: y, width: w - 28, height: trayHeight)
            y += trayHeight + 6
        } else {
            colorTrayView.frame = .zero
        }

        dividers[2].frame = NSRect(x: 14, y: y, width: w - 28, height: 1)
        y += 6

        // Trash
        clearButton.frame = NSRect(x: btnX, y: y, width: btnSize, height: btnSize)

        // Bottom exit button
        exitButton.frame = NSRect(x: 0, y: bounds.height - 36, width: w, height: 36)
    }

    override func draw(_ dirtyRect: NSRect) {
        let insetRect = bounds.insetBy(dx: 1.0, dy: 1.0)
        let path = NSBezierPath(roundedRect: insetRect, xRadius: 22, yRadius: 22)

        AppTheme.toolbarBg.setFill()
        path.fill()

        let borderColor: NSColor
        if state.isSpotlightActive {
            borderColor = AppTheme.accent.withAlphaComponent(0.45)
        } else if state.activeTool != .cursor {
            borderColor = state.activeColor.withAlphaComponent(0.35)
        } else {
            borderColor = AppTheme.toolbarBorder
        }
        borderColor.setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }
}

// MARK: - Subviews

final class DragHandleView: NSView {
    var onDragStart: ((NSPoint) -> Void)?
    var onDragMove: ((NSPoint) -> Void)?
    var onDragEnd: (() -> Void)?

    override var isFlipped: Bool { return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        let downPoint = window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
        onDragStart?(downPoint)
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        onDragMove?(NSEvent.mouseLocation)
    }

    override func mouseUp(with event: NSEvent) {
        onDragEnd?()
        NSCursor.pop()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()

        // Top rounded cap highlight
        let clipPath = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.5, width: bounds.width - 3, height: bounds.height + 22), xRadius: 20.5, yRadius: 20.5)
        clipPath.addClip()
        NSColor.white.withAlphaComponent(0.05).setFill()
        bounds.fill()

        // Two horizontal grip lines
        NSColor.white.withAlphaComponent(0.45).setFill()
        let barW: CGFloat = 20
        let barH: CGFloat = 2
        let x = (bounds.width - barW) * 0.5
        NSBezierPath(roundedRect: NSRect(x: x, y: 13, width: barW, height: barH), xRadius: 1, yRadius: 1).fill()
        NSBezierPath(roundedRect: NSRect(x: x, y: 19, width: barW, height: barH), xRadius: 1, yRadius: 1).fill()

        ctx.restoreGState()
    }
}

final class DividerView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        AppTheme.divider.setFill()
        bounds.fill()
    }
}

final class ToolbarIconButton: NSView {
    var iconKind: ToolbarIconKind {
        didSet { needsDisplay = true }
    }
    var tintColor: NSColor = AppTheme.iconInactive {
        didSet { needsDisplay = true }
    }
    var isActive: Bool = false {
        didSet { needsDisplay = true }
    }
    var brushDotSize: CGFloat = 5.0 {
        didSet { needsDisplay = true }
    }

    private let onClick: () -> Void
    private var isHovered: Bool = false
    private var trackingArea: NSTrackingArea?

    init(iconKind: ToolbarIconKind, onClick: @escaping () -> Void) {
        self.iconKind = iconKind
        self.onClick = onClick
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onClick()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()

        let circleRect = bounds.insetBy(dx: 2, dy: 2)
        let circlePath = NSBezierPath(ovalIn: circleRect)

        if isActive {
            NSColor.white.withAlphaComponent(0.10).setFill()
            circlePath.fill()
            tintColor.withAlphaComponent(0.50).setStroke()
            circlePath.lineWidth = 1.5
            circlePath.stroke()
        } else if isHovered {
            NSColor.white.withAlphaComponent(0.08).setFill()
            circlePath.fill()
        }

        switch iconKind {
        case .symbol(let name):
            drawSymbol(named: name, color: tintColor)
        case .dashedLine:
            drawDashedLineIcon(in: ctx, color: tintColor)
        case .eraser:
            drawEraserIcon(in: ctx, color: tintColor)
        case .spotlight:
            drawSpotlightIcon(in: ctx, color: tintColor)
        case .brushDot:
            drawBrushDot(in: ctx, color: tintColor)
        case .dragHandle:
            break
        }

        ctx.restoreGState()
    }

    private func drawSymbol(named name: String, color: NSColor) {
        let config = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: toolTip)?.withSymbolConfiguration(config) else {
            return
        }
        let tinted = NSImage(size: base.size, flipped: false) { rect in
            base.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        let drawSize = tinted.size
        let dest = NSRect(
            x: (bounds.width - drawSize.width) * 0.5,
            y: (bounds.height - drawSize.height) * 0.5,
            width: drawSize.width,
            height: drawSize.height
        )
        tinted.draw(in: dest)
    }

    private func drawDashedLineIcon(in ctx: CGContext, color: NSColor) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(2.4)
        ctx.setLineCap(.round)
        ctx.setLineDash(phase: 0, lengths: [4.5, 4.5])
        let midY = bounds.midY
        ctx.move(to: CGPoint(x: bounds.minX + 11, y: midY))
        ctx.addLine(to: CGPoint(x: bounds.maxX - 11, y: midY))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawEraserIcon(in ctx: CGContext, color: NSColor) {
        // Custom vector eraser icon (works reliably on macOS 12+ regardless of SF Symbols version)
        ctx.saveGState()
        ctx.translateBy(x: bounds.midX, y: bounds.midY)
        ctx.rotate(by: -.pi / 4.0)

        let body = CGRect(x: -9, y: -5.5, width: 18, height: 11)
        let path = NSBezierPath(roundedRect: body, xRadius: 2.5, yRadius: 2.5)
        color.setStroke()
        path.lineWidth = 1.7
        path.stroke()

        // Eraser tip division
        let tip = CGRect(x: -9, y: -5.5, width: 7.5, height: 11)
        color.withAlphaComponent(0.32).setFill()
        NSBezierPath(roundedRect: tip, xRadius: 2.0, yRadius: 2.0).fill()

        ctx.beginPath()
        ctx.move(to: CGPoint(x: -1.5, y: -5.5))
        ctx.addLine(to: CGPoint(x: -1.5, y: 5.5))
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokePath()

        ctx.restoreGState()
    }

    private func drawSpotlightIcon(in ctx: CGContext, color: NSColor) {
        // Crisp CoreGraphics focus/spotlight icon: outer focus ring + 4 cardinal ticks + glowing center lens
        ctx.saveGState()
        let cx = bounds.midX
        let cy = bounds.midY

        let outerR: CGFloat = 7.5
        let outerRect = CGRect(x: cx - outerR, y: cy - outerR, width: outerR * 2, height: outerR * 2)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(1.7)
        ctx.strokeEllipse(in: outerRect)

        // Subtle inner bright lens
        let innerR: CGFloat = 3.2
        let innerRect = CGRect(x: cx - innerR, y: cy - innerR, width: innerR * 2, height: innerR * 2)
        ctx.setFillColor(color.withAlphaComponent(0.85).cgColor)
        ctx.fillEllipse(in: innerRect)

        // 4 short focus ticks outside the ring
        ctx.setLineCap(.round)
        ctx.setLineWidth(1.6)
        let tickStart: CGFloat = 9.5
        let tickEnd: CGFloat = 11.5
        let dirs: [(CGFloat, CGFloat)] = [(0, -1), (0, 1), (-1, 0), (1, 0)]
        for (dx, dy) in dirs {
            ctx.beginPath()
            ctx.move(to: CGPoint(x: cx + dx * tickStart, y: cy + dy * tickStart))
            ctx.addLine(to: CGPoint(x: cx + dx * tickEnd, y: cy + dy * tickEnd))
            ctx.strokePath()
        }

        ctx.restoreGState()
    }

    private func drawBrushDot(in ctx: CGContext, color: NSColor) {
        let d = max(5.0, min(24.0, brushDotSize))
        let dotRect = NSRect(
            x: (bounds.width - d) * 0.5,
            y: (bounds.height - d) * 0.5,
            width: d,
            height: d
        )
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 5.0, color: color.withAlphaComponent(0.55).cgColor)
        color.setFill()
        NSBezierPath(ovalIn: dotRect).fill()
        ctx.restoreGState()
    }
}

final class ColorTrayView: NSView {
    private let colors: [NSColor]
    private let onSelect: (NSColor) -> Void
    var selectedColor: NSColor = AppTheme.palette[0] {
        didSet { needsDisplay = true }
    }

    init(colors: [NSColor], onSelect: @escaping (NSColor) -> Void) {
        self.colors = colors
        self.onSelect = onSelect
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    private func swatchRect(at index: Int) -> NSRect {
        let size: CGFloat = 22.0
        let step: CGFloat = 27.0
        let x = (bounds.width - size) * 0.5
        let y = 7.0 + CGFloat(index) * step
        return NSRect(x: x, y: y, width: size, height: size)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        for (i, color) in colors.enumerated() {
            if swatchRect(at: i).insetBy(dx: -4, dy: -2).contains(point) {
                onSelect(color)
                return
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let bgPath = NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10)
        NSColor.black.withAlphaComponent(0.28).setFill()
        bgPath.fill()

        for (i, color) in colors.enumerated() {
            let rect = swatchRect(at: i)
            let oval = NSBezierPath(ovalIn: rect)
            color.setFill()
            oval.fill()

            let isSelected = colorsMatch(color, selectedColor)
            if isSelected {
                NSColor.white.setStroke()
                oval.lineWidth = 2.0
                oval.stroke()
            } else {
                NSColor.white.withAlphaComponent(0.20).setStroke()
                oval.lineWidth = 0.75
                oval.stroke()
            }
        }
    }

    private func colorsMatch(_ a: NSColor, _ b: NSColor) -> Bool {
        guard let ca = a.usingColorSpace(.sRGB), let cb = b.usingColorSpace(.sRGB) else { return false }
        return abs(ca.redComponent - cb.redComponent) < 0.01 &&
               abs(ca.greenComponent - cb.greenComponent) < 0.01 &&
               abs(ca.blueComponent - cb.blueComponent) < 0.01
    }
}

final class ExitCapButton: NSView {
    var onClick: (() -> Void)?
    private var isHovered: Bool = false
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()

        let clipRect = NSRect(x: 1.5, y: -22, width: bounds.width - 3, height: bounds.height + 20.5)
        NSBezierPath(roundedRect: clipRect, xRadius: 20.5, yRadius: 20.5).addClip()

        let bgAlpha: CGFloat = isHovered ? 0.24 : 0.10
        NSColor.systemRed.withAlphaComponent(bgAlpha).setFill()
        bounds.fill()

        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        if let base = NSImage(systemSymbolName: "power", accessibilityDescription: "Quit")?.withSymbolConfiguration(config) {
            let tint = AppTheme.redAccent.withAlphaComponent(isHovered ? 1.0 : 0.80)
            let tinted = NSImage(size: base.size, flipped: false) { rect in
                base.draw(in: rect)
                tint.set()
                rect.fill(using: .sourceAtop)
                return true
            }
            let dest = NSRect(
                x: (bounds.width - tinted.size.width) * 0.5,
                y: (bounds.height - tinted.size.height) * 0.5,
                width: tinted.size.width,
                height: tinted.size.height
            )
            tinted.draw(in: dest)
        }

        ctx.restoreGState()
    }
}
