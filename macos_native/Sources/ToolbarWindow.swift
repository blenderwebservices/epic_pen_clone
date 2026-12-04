import Cocoa

final class ToolbarWindow: NSWindow {
    static let toolbarWidth: CGFloat = 108.0
    static let collapsedHeight: CGFloat = 556.0
    static let expandedExtraHeight: CGFloat = 76.0

    let toolbarView: ToolbarContainerView
    private let state: AppState
    private var dragGrabOffset: NSPoint?

    var onScreenChanged: ((NSScreen?) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onCaptureScreenshot: (() -> Void)?
    var onMinimizePanel: (() -> Void)?

    init(state: AppState, screen: NSScreen) {
        self.state = state
        let initialHeight = ToolbarWindow.collapsedHeight

        var origin: NSPoint
        if let saved = AppPreferences.shared.savedToolbarOrigin {
            let allScreens = NSScreen.screens.reduce(NSRect.null) { $0.union($1.frame) }
            if !allScreens.isNull {
                origin = NSPoint(
                    x: max(allScreens.minX, min(saved.x, allScreens.maxX - ToolbarWindow.toolbarWidth)),
                    y: max(allScreens.minY, min(saved.y, allScreens.maxY - initialHeight))
                )
            } else {
                origin = saved
            }
        } else {
            let x = screen.visibleFrame.maxX - ToolbarWindow.toolbarWidth - 32.0
            let y = max(screen.visibleFrame.minY + 32.0, screen.visibleFrame.maxY - initialHeight - 72.0)
            origin = NSPoint(x: x, y: y)
        }

        let frame = NSRect(origin: origin, size: NSSize(width: ToolbarWindow.toolbarWidth, height: initialHeight))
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
        self.toolbarView.onOpenSettings = { [weak self] in
            self?.onOpenSettings?()
        }
        self.toolbarView.onCaptureScreenshot = { [weak self] in
            self?.onCaptureScreenshot?()
        }
        self.toolbarView.onMinimizePanel = { [weak self] in
            self?.onMinimizePanel?()
        }
    }

    override var canBecomeKey: Bool { return true }
    override var canBecomeMain: Bool { return true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        return frameRect
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            state.isSpotlightPinned = false
            state.activeTool = .cursor
            return
        }
        if state.isSpotlightVisible {
            if event.keyCode == 126 || event.charactersIgnoringModifiers == "+" || event.charactersIgnoringModifiers == "=" {
                state.adjustSpotlightRadius(by: 20.0)
                return
            }
            if event.keyCode == 125 || event.charactersIgnoringModifiers == "-" {
                state.adjustSpotlightRadius(by: -20.0)
                return
            }
            if event.charactersIgnoringModifiers?.lowercased() == "r" {
                state.spotlightShape = state.spotlightShape.toggled
                return
            }
        }
        super.keyDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        if state.isSpotlightVisible {
            let rawDelta: CGFloat
            if event.hasPreciseScrollingDeltas {
                rawDelta = event.scrollingDeltaY * 1.5
            } else {
                let step = (event.scrollingDeltaY != 0) ? event.scrollingDeltaY : event.deltaY
                rawDelta = step * 14.0
            }
            if rawDelta != 0 {
                if event.modifierFlags.contains(.option) {
                    state.adjustSpotlightDim(by: rawDelta * 0.0025)
                } else {
                    state.adjustSpotlightRadius(by: rawDelta)
                }
                return
            }
        }
        super.scrollWheel(with: event)
    }

    func syncWithState(_ state: AppState) {
        let desiredHeight = ToolbarWindow.collapsedHeight + (state.isColorTrayExpanded ? ToolbarWindow.expandedExtraHeight : 0.0)
        if abs(self.frame.height - desiredHeight) > 0.5 {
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
        if AppPreferences.shared.rememberToolbarPosition {
            AppPreferences.shared.savedToolbarOrigin = frame.origin
        }
    }
}

// MARK: - Custom CoreGraphics Icon Kinds

enum ToolbarIconKind {
    case symbol(String)
    case dashedLine
    case eraser
    case spotlight
    case arrow
    case highlighter
    case laser
    case stepStamp
    case whiteboard
    case brushDot
}

// MARK: - 2-Column Floating Toolbar Container

final class ToolbarContainerView: NSView {
    private let state: AppState
    var onDragStart: ((NSPoint) -> Void)?
    var onDragMove: ((NSPoint) -> Void)?
    var onDragEnd: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onCaptureScreenshot: (() -> Void)?
    var onMinimizePanel: (() -> Void)?

    private var dragHandle: DragHandleView!

    // Basic tools
    private var visibilityButton: ToolbarIconButton!
    private var cursorButton: ToolbarIconButton!
    private var penButton: ToolbarIconButton!
    private var lineButton: ToolbarIconButton!
    private var rectButton: ToolbarIconButton!
    private var circleButton: ToolbarIconButton!
    private var dashedButton: ToolbarIconButton!
    private var eraserButton: ToolbarIconButton!
    private var spotlightButton: ToolbarIconButton!
    private var undoButton: ToolbarIconButton!

    // PRO tools (with PRO badge)
    private var arrowButton: ToolbarIconButton!
    private var highlighterButton: ToolbarIconButton!
    private var laserButton: ToolbarIconButton!
    private var stepStampButton: ToolbarIconButton!
    private var whiteboardButton: ToolbarIconButton!
    private var screenshotButton: ToolbarIconButton!

    // Style & Actions
    private var brushSizeButton: ToolbarIconButton!
    private var paletteButton: ToolbarIconButton!
    private var colorTrayView: ColorTrayView!
    private var clearButton: ToolbarIconButton!
    private var settingsButton: ToolbarIconButton!
    private var exitButton: ExitCapButton!

    private var proHeaderView: ProSectionHeaderView!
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
        dragHandle.toolTip = "Arrastrar barra (botón − para ocultar panel)"
        dragHandle.onDragStart = { [weak self] pt in self?.onDragStart?(pt) }
        dragHandle.onDragMove = { [weak self] pt in self?.onDragMove?(pt) }
        dragHandle.onDragEnd = { [weak self] in self?.onDragEnd?() }
        dragHandle.onMinimize = { [weak self] in self?.onMinimizePanel?() }
        addSubview(dragHandle)

        // Basic controls
        visibilityButton = makeButton(icon: .symbol("eye"), tooltip: "Mostrar / Ocultar (⌃⌥V)") { [weak self] in
            self?.state.toggleVisibility()
        }
        cursorButton = makeButton(icon: .symbol("cursorarrow"), tooltip: "Cursor / Interactuar (⌃⌥1)") { [weak self] in
            self?.state.selectTool(.cursor)
        }
        penButton = makeButton(icon: .symbol("pencil"), tooltip: "Lápiz (⌃⌥2)") { [weak self] in
            self?.state.selectTool(.pen)
        }
        lineButton = makeButton(icon: .symbol("line.diagonal"), tooltip: "Línea (⌃⌥3 · Shift: 45°)") { [weak self] in
            self?.state.selectTool(.line)
        }
        rectButton = makeButton(icon: .symbol("rectangle"), tooltip: "Rectángulo (⌃⌥4 · Shift: cuadrado)") { [weak self] in
            self?.state.selectTool(.rect)
        }
        circleButton = makeButton(icon: .symbol("circle"), tooltip: "Círculo (⌃⌥5)") { [weak self] in
            self?.state.selectTool(.circle)
        }
        dashedButton = makeButton(icon: .dashedLine, tooltip: "Sólida / Punteada (⌃⌥D)") { [weak self] in
            self?.state.toggleDashed()
        }
        eraserButton = makeButton(icon: .eraser, tooltip: "Borrador (⌃⌥6)") { [weak self] in
            self?.state.selectTool(.eraser)
        }
        spotlightButton = makeButton(icon: .spotlight, tooltip: "Punto de enfoque (⌃⌥7 · Scroll: tamaño · Clic: fijar)") { [weak self] in
            self?.state.toggleSpotlight()
        }
        undoButton = makeButton(icon: .symbol("arrow.uturn.backward"), tooltip: "Deshacer (⌃⌥Z)") { [weak self] in
            self?.state.undo()
        }

        // PRO section header + buttons
        proHeaderView = ProSectionHeaderView(frame: .zero)
        addSubview(proHeaderView)

        arrowButton = makeButton(icon: .arrow, tooltip: "Flecha [PRO] (Shift: 45°)", isPro: true) { [weak self] in
            self?.state.selectTool(.arrow)
        }
        highlighterButton = makeButton(icon: .highlighter, tooltip: "Resaltador translúcido [PRO]", isPro: true) { [weak self] in
            self?.state.selectTool(.highlighter)
        }
        laserButton = makeButton(icon: .laser, tooltip: "Puntero láser efímero [PRO]", isPro: true) { [weak self] in
            self?.state.selectTool(.laser)
        }
        stepStampButton = makeButton(icon: .stepStamp, tooltip: "Sellos numerados ① ② ③ [PRO]", isPro: true) { [weak self] in
            self?.state.selectTool(.stepStamp)
        }
        whiteboardButton = makeButton(icon: .whiteboard, tooltip: "Pizarra instantánea [PRO]", isPro: true) { [weak self] in
            self?.state.cycleBoardMode()
        }
        screenshotButton = makeButton(icon: .symbol("camera"), tooltip: "Captura rápida con anotaciones [PRO]", isPro: true) { [weak self] in
            self?.onCaptureScreenshot?()
        }

        // Style & Actions
        brushSizeButton = makeButton(icon: .brushDot, tooltip: "Grosor de pincel (⌃⌥B)") { [weak self] in
            self?.state.cycleBrushSize()
        }
        paletteButton = makeButton(icon: .symbol("paintpalette"), tooltip: "Paleta de colores") { [weak self] in
            self?.state.isColorTrayExpanded.toggle()
        }

        colorTrayView = ColorTrayView(colors: AppTheme.palette) { [weak self] color in
            self?.state.activeColor = color
            self?.state.isColorTrayExpanded = false
        }
        addSubview(colorTrayView)

        clearButton = makeButton(icon: .symbol("trash"), tooltip: "Limpiar pantalla (⌃⌥C)") { [weak self] in
            self?.state.clearCanvas()
        }
        settingsButton = makeButton(icon: .symbol("gearshape"), tooltip: "Ajustes y Licencia PRO (⌃⌥,)") { [weak self] in
            self?.onOpenSettings?()
        }

        exitButton = ExitCapButton(frame: .zero)
        exitButton.toolTip = "Salir de penScreen (⌘Q)"
        exitButton.onClick = {
            NSApp.terminate(nil)
        }
        addSubview(exitButton)

        for _ in 0..<2 {
            let d = DividerView(frame: .zero)
            dividers.append(d)
            addSubview(d)
        }
    }

    private func makeButton(icon: ToolbarIconKind, tooltip: String, isPro: Bool = false, action: @escaping () -> Void) -> ToolbarIconButton {
        let btn = ToolbarIconButton(iconKind: icon, isProBadge: isPro, onClick: action)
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
        dashedButton.toolTip = state.isDashed ? "Línea punteada activa (⌃⌥D)" : "Línea sólida activa (⌃⌥D)"

        eraserButton.isActive = (state.activeTool == .eraser)
        eraserButton.tintColor = eraserButton.isActive ? AppTheme.accent : AppTheme.iconInactive

        spotlightButton.isActive = state.isSpotlightVisible
        spotlightButton.tintColor = state.isSpotlightPinned ? AppTheme.proGold : (spotlightButton.isActive ? AppTheme.accent : AppTheme.iconInactive)

        undoButton.isActive = false
        undoButton.tintColor = state.drawingElements.isEmpty ? NSColor.white.withAlphaComponent(0.32) : AppTheme.iconInactive

        // PRO buttons
        arrowButton.isActive = (state.activeTool == .arrow)
        arrowButton.tintColor = arrowButton.isActive ? AppTheme.proGold : AppTheme.iconInactive

        highlighterButton.isActive = (state.activeTool == .highlighter)
        highlighterButton.tintColor = highlighterButton.isActive ? AppTheme.proGold : AppTheme.iconInactive

        laserButton.isActive = (state.activeTool == .laser)
        laserButton.tintColor = laserButton.isActive ? AppTheme.proGold : AppTheme.iconInactive

        stepStampButton.isActive = (state.activeTool == .stepStamp)
        stepStampButton.tintColor = stepStampButton.isActive ? AppTheme.proGold : AppTheme.iconInactive

        whiteboardButton.isActive = (state.boardMode != .transparent)
        whiteboardButton.tintColor = whiteboardButton.isActive ? AppTheme.proGold : AppTheme.iconInactive
        whiteboardButton.toolTip = "Pizarra: \(state.boardMode.displayName) [PRO]"

        screenshotButton.isActive = false
        screenshotButton.tintColor = AppTheme.iconInactive

        // Style & Actions
        brushSizeButton.brushDotSize = state.brushSize
        brushSizeButton.tintColor = state.activeColor
        brushSizeButton.toolTip = "Grosor: \(Int(state.brushSize)) px (⌃⌥B)"

        paletteButton.tintColor = state.activeColor
        paletteButton.isActive = state.isColorTrayExpanded

        colorTrayView.selectedColor = state.activeColor
        colorTrayView.isHidden = !state.isColorTrayExpanded

        clearButton.tintColor = AppTheme.redAccent
        clearButton.isActive = false

        settingsButton.tintColor = LicenseManager.shared.isLicensed ? AppTheme.proGold : AppTheme.iconInactive
        settingsButton.isActive = false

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
        let colGap: CGFloat = 6.0
        let leftX = (w - (btnSize * 2 + colGap)) * 0.5
        let rightX = leftX + btnSize + colGap
        let rowStep: CGFloat = 44.0

        var y: CGFloat = 0.0

        // Top drag handle
        dragHandle.frame = NSRect(x: 0, y: y, width: w, height: 30)
        y += 35

        // Row 1: Visibility | Cursor
        visibilityButton.frame = NSRect(x: leftX, y: y, width: btnSize, height: btnSize)
        cursorButton.frame = NSRect(x: rightX, y: y, width: btnSize, height: btnSize)
        y += rowStep + 2

        dividers[0].frame = NSRect(x: 14, y: y, width: w - 28, height: 1)
        y += 6

        // Basic rows (4 rows of 2)
        let basicPairs: [(ToolbarIconButton, ToolbarIconButton)] = [
            (penButton, lineButton),
            (rectButton, circleButton),
            (dashedButton, eraserButton),
            (spotlightButton, undoButton),
        ]
        for (l, r) in basicPairs {
            l.frame = NSRect(x: leftX, y: y, width: btnSize, height: btnSize)
            r.frame = NSRect(x: rightX, y: y, width: btnSize, height: btnSize)
            y += rowStep
        }

        // PRO header divider
        y += 2
        proHeaderView.frame = NSRect(x: 10, y: y, width: w - 20, height: 18)
        y += 22

        // PRO rows (3 rows of 2)
        let proPairs: [(ToolbarIconButton, ToolbarIconButton)] = [
            (arrowButton, highlighterButton),
            (laserButton, stepStampButton),
            (whiteboardButton, screenshotButton),
        ]
        for (l, r) in proPairs {
            l.frame = NSRect(x: leftX, y: y, width: btnSize, height: btnSize)
            r.frame = NSRect(x: rightX, y: y, width: btnSize, height: btnSize)
            y += rowStep
        }

        y += 2
        dividers[1].frame = NSRect(x: 14, y: y, width: w - 28, height: 1)
        y += 6

        // Style row: Brush Size | Palette
        brushSizeButton.frame = NSRect(x: leftX, y: y, width: btnSize, height: btnSize)
        paletteButton.frame = NSRect(x: rightX, y: y, width: btnSize, height: btnSize)
        y += rowStep

        if state.isColorTrayExpanded {
            let trayH = ToolbarWindow.expandedExtraHeight - 8.0
            colorTrayView.frame = NSRect(x: 10, y: y, width: w - 20, height: trayH)
            y += trayH + 8
        } else {
            colorTrayView.frame = .zero
        }

        // Actions row: Clear | Settings
        clearButton.frame = NSRect(x: leftX, y: y, width: btnSize, height: btnSize)
        settingsButton.frame = NSRect(x: rightX, y: y, width: btnSize, height: btnSize)

        // Bottom Exit cap
        exitButton.frame = NSRect(x: 0, y: bounds.height - 34, width: w, height: 34)
    }

    override func draw(_ dirtyRect: NSRect) {
        let insetRect = bounds.insetBy(dx: 1.0, dy: 1.0)
        let path = NSBezierPath(roundedRect: insetRect, xRadius: 22, yRadius: 22)

        AppTheme.toolbarBg.setFill()
        path.fill()

        let borderColor: NSColor
        if state.activeTool.isPro || state.boardMode != .transparent || state.isSpotlightPinned {
            borderColor = AppTheme.proGold.withAlphaComponent(0.45)
        } else if state.isSpotlightVisible {
            borderColor = AppTheme.accent.withAlphaComponent(0.45)
        } else if state.activeTool != .cursor {
            borderColor = state.activeColor.withAlphaComponent(0.38)
        } else {
            borderColor = AppTheme.toolbarBorder
        }
        borderColor.setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }
}

// MARK: - Subviews

final class ProSectionHeaderView: NSView {
    override var isFlipped: Bool { return true }

    override func draw(_ dirtyRect: NSRect) {
        let midY = bounds.midY
        let badgeW: CGFloat = 32
        let badgeH: CGFloat = 13
        let badgeX = (bounds.width - badgeW) * 0.5
        let badgeRect = NSRect(x: badgeX, y: midY - badgeH * 0.5, width: badgeW, height: badgeH)

        // Flanking hairlines
        AppTheme.proGold.withAlphaComponent(0.28).setFill()
        NSRect(x: 4, y: midY - 0.5, width: badgeX - 8, height: 1).fill()
        NSRect(x: badgeRect.maxX + 4, y: midY - 0.5, width: bounds.width - badgeRect.maxX - 8, height: 1).fill()

        // Pill background
        let pill = NSBezierPath(roundedRect: badgeRect, xRadius: badgeH * 0.5, yRadius: badgeH * 0.5)
        AppTheme.proGold.withAlphaComponent(0.20).setFill()
        pill.fill()
        AppTheme.proGold.withAlphaComponent(0.65).setStroke()
        pill.lineWidth = 0.8
        pill.stroke()

        let label = "PRO" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 8.5, weight: .bold),
            .foregroundColor: AppTheme.proGold,
        ]
        let sz = label.size(withAttributes: attrs)
        label.draw(at: NSPoint(x: badgeRect.midX - sz.width * 0.5, y: badgeRect.midY - sz.height * 0.5), withAttributes: attrs)
    }
}

final class DragHandleView: NSView {
    var onDragStart: ((NSPoint) -> Void)?
    var onDragMove: ((NSPoint) -> Void)?
    var onDragEnd: (() -> Void)?
    var onMinimize: (() -> Void)?

    private var isDragging = false
    private var isMinimizeHovered = false
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    private var minimizeButtonRect: NSRect {
        NSRect(x: bounds.width - 25.0, y: 6.0, width: 18.0, height: 18.0)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        let dragZone = NSRect(x: 0, y: 0, width: bounds.width - 26.0, height: bounds.height)
        addCursorRect(dragZone, cursor: .openHand)
        addCursorRect(minimizeButtonRect, cursor: .arrow)
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let hovered = minimizeButtonRect.insetBy(dx: -2, dy: -2).contains(pt)
        if hovered != isMinimizeHovered {
            isMinimizeHovered = hovered
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        if isMinimizeHovered {
            isMinimizeHovered = false
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let localPt = convert(event.locationInWindow, from: nil)
        if minimizeButtonRect.insetBy(dx: -2, dy: -2).contains(localPt) {
            isDragging = false
            onMinimize?()
            return
        }
        isDragging = true
        let downPoint = window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
        onDragStart?(downPoint)
        NSCursor.closedHand.push()
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging else { return }
        onDragMove?(NSEvent.mouseLocation)
    }

    override func mouseUp(with event: NSEvent) {
        guard isDragging else { return }
        isDragging = false
        onDragEnd?()
        NSCursor.pop()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()

        let clipPath = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.5, width: bounds.width - 3, height: bounds.height + 22), xRadius: 20.5, yRadius: 20.5)
        clipPath.addClip()
        NSColor.white.withAlphaComponent(0.05).setFill()
        bounds.fill()

        // Grip lines slightly shifted left to visually balance with the right minimize button
        NSColor.white.withAlphaComponent(0.45).setFill()
        let barW: CGFloat = 24
        let barH: CGFloat = 2
        let x = (bounds.width - 20.0 - barW) * 0.5 + 4.0
        NSBezierPath(roundedRect: NSRect(x: x, y: 11, width: barW, height: barH), xRadius: 1, yRadius: 1).fill()
        NSBezierPath(roundedRect: NSRect(x: x, y: 17, width: barW, height: barH), xRadius: 1, yRadius: 1).fill()

        // Subtle minimize button ("–") on the right side of the handle
        let minRect = minimizeButtonRect
        let minCircle = NSBezierPath(ovalIn: minRect)
        let bgAlpha: CGFloat = isMinimizeHovered ? 0.24 : 0.10
        NSColor.white.withAlphaComponent(bgAlpha).setFill()
        minCircle.fill()

        let dashW: CGFloat = 8.0
        let dashH: CGFloat = 1.8
        let dashRect = NSRect(
            x: minRect.midX - dashW * 0.5,
            y: minRect.midY - dashH * 0.5,
            width: dashW,
            height: dashH
        )
        NSColor.white.withAlphaComponent(isMinimizeHovered ? 0.95 : 0.72).setFill()
        NSBezierPath(roundedRect: dashRect, xRadius: 0.9, yRadius: 0.9).fill()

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
    let isProBadge: Bool

    private let onClick: () -> Void
    private var isHovered: Bool = false
    private var trackingArea: NSTrackingArea?

    init(iconKind: ToolbarIconKind, isProBadge: Bool = false, onClick: @escaping () -> Void) {
        self.iconKind = iconKind
        self.isProBadge = isProBadge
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

        let bgRect = bounds.insetBy(dx: 2, dy: 2)
        let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 12, yRadius: 12)

        if isActive {
            let activeTint = isProBadge ? AppTheme.proGold : tintColor
            activeTint.withAlphaComponent(0.14).setFill()
            bgPath.fill()
            activeTint.withAlphaComponent(0.55).setStroke()
            bgPath.lineWidth = 1.4
            bgPath.stroke()
        } else if isHovered {
            NSColor.white.withAlphaComponent(0.09).setFill()
            bgPath.fill()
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
        case .arrow:
            drawArrowIcon(in: ctx, color: tintColor)
        case .highlighter:
            drawHighlighterIcon(in: ctx, color: tintColor)
        case .laser:
            drawLaserIcon(in: ctx, color: tintColor)
        case .stepStamp:
            drawStepStampIcon(in: ctx, color: tintColor)
        case .whiteboard:
            drawWhiteboardIcon(in: ctx, color: tintColor)
        case .brushDot:
            drawBrushDot(in: ctx, color: tintColor)
        }

        if isProBadge {
            drawProMicroBadge(in: ctx)
        }

        ctx.restoreGState()
    }

    private func drawProMicroBadge(in ctx: CGContext) {
        let badgeW: CGFloat = 20.0
        let badgeH: CGFloat = 9.5
        let rect = NSRect(x: bounds.maxX - badgeW - 1.5, y: 1.5, width: badgeW, height: badgeH)

        let pill = NSBezierPath(roundedRect: rect, xRadius: 4.5, yRadius: 4.5)
        AppTheme.proGold.setFill()
        pill.fill()

        let text = "PRO" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 6.5, weight: .heavy),
            .foregroundColor: AppTheme.proGoldDark,
        ]
        let sz = text.size(withAttributes: attrs)
        text.draw(at: NSPoint(x: rect.midX - sz.width * 0.5, y: rect.midY - sz.height * 0.5), withAttributes: attrs)
    }

    private func drawSymbol(named name: String, color: NSColor) {
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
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
            y: (bounds.height - drawSize.height) * 0.5 + (isProBadge ? 2.0 : 0.0),
            width: drawSize.width,
            height: drawSize.height
        )
        tinted.draw(in: dest)
    }

    private func drawDashedLineIcon(in ctx: CGContext, color: NSColor) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(2.3)
        ctx.setLineCap(.round)
        ctx.setLineDash(phase: 0, lengths: [4.2, 4.2])
        let midY = bounds.midY
        ctx.move(to: CGPoint(x: bounds.minX + 10, y: midY))
        ctx.addLine(to: CGPoint(x: bounds.maxX - 10, y: midY))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawEraserIcon(in ctx: CGContext, color: NSColor) {
        ctx.saveGState()
        ctx.translateBy(x: bounds.midX, y: bounds.midY)
        ctx.rotate(by: -.pi / 4.0)

        let body = CGRect(x: -8.5, y: -5.0, width: 17, height: 10)
        let path = NSBezierPath(roundedRect: body, xRadius: 2.3, yRadius: 2.3)
        color.setStroke()
        path.lineWidth = 1.6
        path.stroke()

        let tip = CGRect(x: -8.5, y: -5.0, width: 7.0, height: 10)
        color.withAlphaComponent(0.32).setFill()
        NSBezierPath(roundedRect: tip, xRadius: 1.8, yRadius: 1.8).fill()

        ctx.beginPath()
        ctx.move(to: CGPoint(x: -1.5, y: -5.0))
        ctx.addLine(to: CGPoint(x: -1.5, y: 5.0))
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(1.4)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawSpotlightIcon(in ctx: CGContext, color: NSColor) {
        ctx.saveGState()
        let cx = bounds.midX
        let cy = bounds.midY

        let outerR: CGFloat = 7.2
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(1.6)
        ctx.strokeEllipse(in: CGRect(x: cx - outerR, y: cy - outerR, width: outerR * 2, height: outerR * 2))

        let innerR: CGFloat = 3.0
        ctx.setFillColor(color.withAlphaComponent(0.85).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - innerR, y: cy - innerR, width: innerR * 2, height: innerR * 2))

        ctx.setLineCap(.round)
        ctx.setLineWidth(1.5)
        for (dx, dy) in [(0.0, -1.0), (0.0, 1.0), (-1.0, 0.0), (1.0, 0.0)] {
            ctx.beginPath()
            ctx.move(to: CGPoint(x: cx + dx * 9.2, y: cy + dy * 9.2))
            ctx.addLine(to: CGPoint(x: cx + dx * 11.2, y: cy + dy * 11.2))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func drawArrowIcon(in ctx: CGContext, color: NSColor) {
        ctx.saveGState()
        let cx = bounds.midX
        let cy = bounds.midY + 2.0
        let p1 = CGPoint(x: cx - 7.5, y: cy + 6.5)
        let p2 = CGPoint(x: cx + 7.0, y: cy - 7.0)

        ctx.setStrokeColor(color.cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.setLineWidth(1.9)
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: p1)
        ctx.addLine(to: CGPoint(x: p2.x - 2.0, y: p2.y + 2.0))
        ctx.strokePath()

        ctx.beginPath()
        ctx.move(to: p2)
        ctx.addLine(to: CGPoint(x: p2.x - 7.2, y: p2.y + 1.0))
        ctx.addLine(to: CGPoint(x: p2.x - 1.0, y: p2.y + 7.2))
        ctx.closePath()
        ctx.fillPath()
        ctx.restoreGState()
    }

    private func drawHighlighterIcon(in ctx: CGContext, color: NSColor) {
        ctx.saveGState()
        let cx = bounds.midX
        let cy = bounds.midY + 2.0

        // Translucent highlight band underneath
        color.withAlphaComponent(0.32).setFill()
        NSBezierPath(roundedRect: NSRect(x: cx - 9, y: cy + 4.5, width: 18, height: 4.0), xRadius: 2.0, yRadius: 2.0).fill()

        // Angled chisel marker nib
        ctx.translateBy(x: cx, y: cy - 1.0)
        ctx.rotate(by: -.pi / 4.0)
        let body = CGRect(x: -5.5, y: -3.5, width: 12, height: 7)
        color.setStroke()
        let path = NSBezierPath(roundedRect: body, xRadius: 1.5, yRadius: 1.5)
        path.lineWidth = 1.6
        path.stroke()

        // Chisel tip
        ctx.beginPath()
        ctx.move(to: CGPoint(x: -5.5, y: -2.5))
        ctx.addLine(to: CGPoint(x: -9.0, y: -0.5))
        ctx.addLine(to: CGPoint(x: -9.0, y: 2.5))
        ctx.addLine(to: CGPoint(x: -5.5, y: 2.5))
        ctx.closePath()
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }

    private func drawLaserIcon(in ctx: CGContext, color: NSColor) {
        ctx.saveGState()
        let cx = bounds.midX
        let cy = bounds.midY + 2.0

        // Glowing center dot + burst rays
        ctx.setShadow(offset: .zero, blur: 4.0, color: color.withAlphaComponent(0.8).cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 3.5, y: cy - 3.5, width: 7, height: 7))

        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(1.4)
        ctx.setLineCap(.round)
        for i in 0..<6 {
            let a = CGFloat(i) * (.pi / 3.0)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: cx + cos(a) * 5.8, y: cy + sin(a) * 5.8))
            ctx.addLine(to: CGPoint(x: cx + cos(a) * 9.5, y: cy + sin(a) * 9.5))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func drawStepStampIcon(in ctx: CGContext, color: NSColor) {
        ctx.saveGState()
        let cx = bounds.midX
        let cy = bounds.midY + 2.0
        let r: CGFloat = 8.5

        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(1.6)
        ctx.strokeEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))

        let str = "1" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11, weight: .bold),
            .foregroundColor: color,
        ]
        let sz = str.size(withAttributes: attrs)
        str.draw(at: NSPoint(x: cx - sz.width * 0.5, y: cy - sz.height * 0.5), withAttributes: attrs)
        ctx.restoreGState()
    }

    private func drawWhiteboardIcon(in ctx: CGContext, color: NSColor) {
        ctx.saveGState()
        let cx = bounds.midX
        let cy = bounds.midY + 2.0
        let board = NSRect(x: cx - 8.5, y: cy - 6.5, width: 17, height: 11.5)
        let path = NSBezierPath(roundedRect: board, xRadius: 2.0, yRadius: 2.0)
        color.setStroke()
        path.lineWidth = 1.6
        path.stroke()

        // Easel legs
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx - 3.5, y: board.maxY))
        ctx.addLine(to: CGPoint(x: cx - 6.0, y: board.maxY + 4.0))
        ctx.move(to: CGPoint(x: cx + 3.5, y: board.maxY))
        ctx.addLine(to: CGPoint(x: cx + 6.0, y: board.maxY + 4.0))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawBrushDot(in ctx: CGContext, color: NSColor) {
        let d = max(5.0, min(22.0, brushDotSize))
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
        // Compact 2-row grid: 4 on row 0, 3 centered on row 1
        let size: CGFloat = 18.0
        let gap: CGFloat = 4.0
        let row = index / 4
        let col = index % 4
        let countInRow = (row == 0) ? min(4, colors.count) : max(1, colors.count - 4)
        let rowW = CGFloat(countInRow) * size + CGFloat(countInRow - 1) * gap
        let startX = (bounds.width - rowW) * 0.5
        let x = startX + CGFloat(col) * (size + gap)
        let y = 10.0 + CGFloat(row) * (size + 10.0)
        return NSRect(x: x, y: y, width: size, height: size)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        for (i, color) in colors.enumerated() {
            if swatchRect(at: i).insetBy(dx: -3, dy: -3).contains(point) {
                onSelect(color)
                return
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let bgPath = NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10)
        NSColor.black.withAlphaComponent(0.32).setFill()
        bgPath.fill()

        for (i, color) in colors.enumerated() {
            let rect = swatchRect(at: i)
            let oval = NSBezierPath(ovalIn: rect)
            color.setFill()
            oval.fill()

            if colorsMatch(color, selectedColor) {
                NSColor.white.setStroke()
                oval.lineWidth = 2.0
                oval.stroke()
            } else {
                NSColor.white.withAlphaComponent(0.22).setStroke()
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

        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        if let base = NSImage(systemSymbolName: "power", accessibilityDescription: "Quit")?.withSymbolConfiguration(config) {
            let tint = AppTheme.redAccent.withAlphaComponent(isHovered ? 1.0 : 0.82)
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
