import Cocoa

enum ExpandableSection: CaseIterable {
    case pro
    case plusTop5
    case plusPresent
    case plusAnnotate
    case plusProductive

    var label: String {
        switch self {
        case .pro: return "PRO"
        case .plusTop5: return "Top 5"
        case .plusPresent: return "Pres."
        case .plusAnnotate: return "Anot."
        case .plusProductive: return "Prod."
        }
    }

    var tooltip: String {
        switch self {
        case .pro: return "Desplegar herramientas PRO"
        case .plusTop5: return "Desplegar Top 5 destacadas [PLUS]"
        case .plusPresent: return "Desplegar Bloque 1: Presentación [PLUS]"
        case .plusAnnotate: return "Desplegar Bloque 2: Anotación [PLUS]"
        case .plusProductive: return "Desplegar Bloque 3: Productividad [PLUS]"
        }
    }

    var badgeText: String {
        self == .pro ? "PRO" : "PLUS"
    }

    var isPlus: Bool {
        self != .pro
    }
}

final class ToolbarWindow: NSWindow {
    static let toolbarWidth: CGFloat = 114.0

    let toolbarView: ToolbarContainerView
    private let state: AppState
    private var dragGrabOffset: NSPoint?
    private var currentSpaceDisplayID: CGDirectDisplayID?

    var onScreenChanged: ((NSScreen?) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onCaptureScreenshot: (() -> Void)?
    var onMinimizePanel: (() -> Void)?
    var onToggleMultiMonitor: (() -> Void)?

    init(state: AppState, screen: NSScreen) {
        self.state = state
        self.toolbarView = ToolbarContainerView(state: state, frame: NSRect(x: 0, y: 0, width: ToolbarWindow.toolbarWidth, height: 500))
        let initialHeight = toolbarView.requiredHeight()

        var origin: NSPoint
        var initialScreen: NSScreen = screen
        if let saved = AppPreferences.shared.savedToolbarOrigin {
            let savedCenter = NSPoint(x: saved.x + ToolbarWindow.toolbarWidth * 0.5, y: saved.y + initialHeight * 0.5)
            if NSScreen.screensHaveSeparateSpaces {
                let target = ToolbarWindow.screen(containingOrNearestTo: savedCenter) ?? screen
                initialScreen = target
                origin = ToolbarWindow.clampOrigin(saved, size: NSSize(width: ToolbarWindow.toolbarWidth, height: initialHeight), inside: target.frame)
            } else {
                let allScreens = NSScreen.screens.reduce(NSRect.null) { $0.union($1.frame) }
                if !allScreens.isNull {
                    origin = NSPoint(
                        x: max(allScreens.minX, min(saved.x, allScreens.maxX - ToolbarWindow.toolbarWidth)),
                        y: max(allScreens.minY, min(saved.y, allScreens.maxY - initialHeight))
                    )
                } else {
                    origin = saved
                }
                if let matched = ToolbarWindow.screen(containingOrNearestTo: savedCenter) {
                    initialScreen = matched
                }
            }
        } else {
            let x = screen.visibleFrame.maxX - ToolbarWindow.toolbarWidth - 28.0
            let y = max(screen.visibleFrame.minY + 32.0, screen.visibleFrame.maxY - initialHeight - 64.0)
            origin = NSPoint(x: x, y: y)
        }

        let frame = NSRect(origin: origin, size: NSSize(width: ToolbarWindow.toolbarWidth, height: initialHeight))
        self.toolbarView.frame = NSRect(origin: .zero, size: frame.size)

        super.init(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        self.currentSpaceDisplayID = initialScreen.displayID

        self.isReleasedWhenClosed = false
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        // Always 1 level above CanvasOverlayWindow so the toolbar remains clickable over every overlay
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 1)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isMovableByWindowBackground = false
        self.contentView = toolbarView

        self.toolbarView.onDragStart = { [weak self] pt in self?.beginDrag(at: pt) }
        self.toolbarView.onDragMove = { [weak self] pt in self?.updateDrag(to: pt) }
        self.toolbarView.onDragEnd = { [weak self] in self?.endDrag() }
        self.toolbarView.onOpenSettings = { [weak self] in self?.onOpenSettings?() }
        self.toolbarView.onCaptureScreenshot = { [weak self] in self?.onCaptureScreenshot?() }
        self.toolbarView.onMinimizePanel = { [weak self] in self?.onMinimizePanel?() }
        self.toolbarView.onToggleMultiMonitor = { [weak self] in self?.onToggleMultiMonitor?() }
        self.toolbarView.onLayoutHeightChanged = { [weak self] in
            guard let self = self else { return }
            self.resizeToFitContent()
        }
    }

    override var canBecomeKey: Bool { return true }
    override var canBecomeMain: Bool { return true }

    override func orderOut(_ sender: Any?) {
        FloatingTooltipController.shared.hide()
        super.orderOut(sender)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        return frameRect
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            if state.isBreakTimerActive { state.stopBreakTimer(); return }
            state.isSpotlightPinned = false
            state.isMagnifierPinned = false
            state.activeTool = .cursor
            return
        }
        if state.isMagnifierVisible {
            if event.keyCode == 126 || event.charactersIgnoringModifiers == "+" || event.charactersIgnoringModifiers == "=" {
                state.stepMagnifierZoom(direction: 1.0); return
            }
            if event.keyCode == 125 || event.charactersIgnoringModifiers == "-" {
                state.stepMagnifierZoom(direction: -1.0); return
            }
        }
        if state.isSpotlightVisible {
            if event.keyCode == 126 || event.charactersIgnoringModifiers == "+" || event.charactersIgnoringModifiers == "=" {
                state.adjustSpotlightRadius(by: 20.0); return
            }
            if event.keyCode == 125 || event.charactersIgnoringModifiers == "-" {
                state.adjustSpotlightRadius(by: -20.0); return
            }
            if event.charactersIgnoringModifiers?.lowercased() == "r" {
                state.spotlightShape = state.spotlightShape.toggled; return
            }
        }
        super.keyDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        if state.isMagnifierVisible {
            state.handleMagnifierScroll(event: event)
            return
        }
        let rawDelta: CGFloat
        if event.hasPreciseScrollingDeltas {
            rawDelta = event.scrollingDeltaY * 1.5
        } else {
            let step = (event.scrollingDeltaY != 0) ? event.scrollingDeltaY : event.deltaY
            rawDelta = step * 14.0
        }
        if rawDelta != 0 {
            if state.isBreakTimerActive {
                state.adjustBreakTimer(minutesDelta: rawDelta > 0 ? 1 : -1)
                return
            }
            if state.isSpotlightVisible {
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
        resizeToFitContent()
        toolbarView.refreshFromState()
    }

    func toggleSection(_ section: ExpandableSection) {
        toolbarView.toggleSection(section)
    }

    private static func screen(containingOrNearestTo point: NSPoint) -> NSScreen? {
        if let exact = NSScreen.screens.first(where: { $0.frame.contains(point) }) {
            return exact
        }
        return NSScreen.screens.min(by: { a, b in
            let dxA = max(a.frame.minX - point.x, 0, point.x - a.frame.maxX)
            let dyA = max(a.frame.minY - point.y, 0, point.y - a.frame.maxY)
            let dxB = max(b.frame.minX - point.x, 0, point.x - b.frame.maxX)
            let dyB = max(b.frame.minY - point.y, 0, point.y - b.frame.maxY)
            return (dxA * dxA + dyA * dyA) < (dxB * dxB + dyB * dyB)
        })
    }

    private static func clampOrigin(_ origin: NSPoint, size: NSSize, inside rect: NSRect) -> NSPoint {
        let maxX = max(rect.minX, rect.maxX - size.width)
        let maxY = max(rect.minY, rect.maxY - size.height)
        return NSPoint(
            x: max(rect.minX, min(origin.x, maxX)),
            y: max(rect.minY, min(origin.y, maxY))
        )
    }

    private func resizeToFitContent() {
        let desiredHeight = toolbarView.requiredHeight()
        if abs(self.frame.height - desiredHeight) > 0.5 {
            let topY = self.frame.maxY
            var newOriginX = self.frame.origin.x
            var newOriginY = topY - desiredHeight
            let activeScreen = self.screen ?? ToolbarWindow.screen(containingOrNearestTo: NSPoint(x: self.frame.midX, y: self.frame.midY)) ?? NSScreen.main
            if let screen = activeScreen {
                let vis = screen.visibleFrame
                newOriginY = max(vis.minY + 8.0, min(newOriginY, vis.maxY - desiredHeight))
                if NSScreen.screensHaveSeparateSpaces {
                    newOriginX = max(screen.frame.minX, min(newOriginX, screen.frame.maxX - ToolbarWindow.toolbarWidth))
                }
            }
            let newFrame = NSRect(x: newOriginX, y: newOriginY, width: ToolbarWindow.toolbarWidth, height: desiredHeight)
            self.setFrame(newFrame, display: true, animate: false)
            self.toolbarView.frame = NSRect(origin: .zero, size: newFrame.size)
        }
        self.toolbarView.layoutSubviewsNow()
    }

    private func beginDrag(at screenPoint: NSPoint) {
        FloatingTooltipController.shared.hide()
        dragGrabOffset = NSPoint(x: screenPoint.x - frame.origin.x, y: screenPoint.y - frame.origin.y)
        if currentSpaceDisplayID == nil {
            currentSpaceDisplayID = (self.screen ?? ToolbarWindow.screen(containingOrNearestTo: screenPoint))?.displayID
        }
    }

    private func updateDrag(to screenPoint: NSPoint) {
        guard let offset = dragGrabOffset else { return }
        var newOrigin = NSPoint(x: screenPoint.x - offset.x, y: screenPoint.y - offset.y)

        if NSScreen.screensHaveSeparateSpaces, let targetScreen = ToolbarWindow.screen(containingOrNearestTo: screenPoint) {
            // Keep the entire toolbar inside the active display's Space so macOS never clips it across a monitor seam
            newOrigin = ToolbarWindow.clampOrigin(newOrigin, size: frame.size, inside: targetScreen.frame)
            let targetID = targetScreen.displayID
            if currentSpaceDisplayID != targetID {
                // Re-home the borderless window into the destination display's Space so it renders visibly immediately
                let wasVisible = self.isVisible
                if wasVisible {
                    super.orderOut(nil)
                }
                self.setFrameOrigin(newOrigin)
                if wasVisible {
                    self.orderFrontRegardless()
                }
                currentSpaceDisplayID = targetID
                onScreenChanged?(targetScreen)
            } else {
                self.setFrameOrigin(newOrigin)
            }
            return
        }

        let previousScreen = self.screen
        let allScreensRect = NSScreen.screens.reduce(NSRect.null) { $0.union($1.frame) }
        if !allScreensRect.isNull {
            newOrigin.x = max(allScreensRect.minX, min(newOrigin.x, allScreensRect.maxX - frame.width))
            newOrigin.y = max(allScreensRect.minY, min(newOrigin.y, allScreensRect.maxY - frame.height))
        }
        self.setFrameOrigin(newOrigin)
        if self.screen != previousScreen {
            currentSpaceDisplayID = self.screen?.displayID
            onScreenChanged?(self.screen)
        }
    }

    private func endDrag() {
        dragGrabOffset = nil
        if NSScreen.screensHaveSeparateSpaces {
            let center = NSPoint(x: frame.midX, y: frame.midY)
            if let targetScreen = ToolbarWindow.screen(containingOrNearestTo: center) {
                let clamped = ToolbarWindow.clampOrigin(frame.origin, size: frame.size, inside: targetScreen.frame)
                if currentSpaceDisplayID != targetScreen.displayID {
                    let wasVisible = self.isVisible
                    if wasVisible { super.orderOut(nil) }
                    self.setFrameOrigin(clamped)
                    if wasVisible { self.orderFrontRegardless() }
                    currentSpaceDisplayID = targetScreen.displayID
                    onScreenChanged?(targetScreen)
                } else if abs(clamped.x - frame.origin.x) > 0.5 || abs(clamped.y - frame.origin.y) > 0.5 {
                    self.setFrameOrigin(clamped)
                }
            }
        }
        if AppPreferences.shared.rememberToolbarPosition {
            AppPreferences.shared.savedToolbarOrigin = frame.origin
        }
    }
}

// MARK: - Icon & Badge Types

enum BadgeStyle {
    case none
    case pro
    case plus
}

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
    case textTool
    case pixelate
    case selectMove
    case curvedArrow
    case shapeFill
    case freeze
    case magnifier
    case presenterHUD
    case breakTimer
    case regionCapture
    case multiMonitor
    case pixelRuler
    case eyedropper
    case brushDot
    case colorSwatch
}

// MARK: - Collapsible 2-Column Floating Toolbar Container

final class ToolbarContainerView: NSView {
    private let state: AppState
    var onDragStart: ((NSPoint) -> Void)?
    var onDragMove: ((NSPoint) -> Void)?
    var onDragEnd: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onCaptureScreenshot: (() -> Void)?
    var onMinimizePanel: (() -> Void)?
    var onToggleMultiMonitor: (() -> Void)?
    var onLayoutHeightChanged: (() -> Void)?

    private var expandedSection: ExpandableSection? = nil

    private var dragHandle: DragHandleView!

    // Basic controls (always visible)
    private var visibilityButton: ToolbarIconButton!
    private var cursorButton: ToolbarIconButton!
    private var penButton: ToolbarIconButton!
    private var lineButton: ToolbarIconButton!
    private var rectButton: ToolbarIconButton!
    private var circleButton: ToolbarIconButton!
    private var dashedButton: ToolbarIconButton!
    private var eraserButton: ToolbarIconButton!
    private var spotlightButton: ToolbarIconButton!
    private var selectMoveButton: ToolbarIconButton!
    private var undoButton: ToolbarIconButton!

    // Accordion section headers
    private var sectionHeaders: [ExpandableSection: CollapsibleSectionHeaderView] = [:]

    // PRO section buttons
    private var arrowButton: ToolbarIconButton!
    private var highlighterButton: ToolbarIconButton!
    private var laserButton: ToolbarIconButton!
    private var stepStampButton: ToolbarIconButton!
    private var whiteboardButton: ToolbarIconButton!
    private var screenshotButton: ToolbarIconButton!

    // PLUS — Top 5 section buttons
    private var top5TextButton: ToolbarIconButton!
    private var top5PixelateButton: ToolbarIconButton!
    private var top5FreezeButton: ToolbarIconButton!
    private var top5MagnifierButton: ToolbarIconButton!
    private var top5RegionButton: ToolbarIconButton!
    private var top5PresenterButton: ToolbarIconButton!

    // PLUS — Block 1: Presentation
    private var presFreezeButton: ToolbarIconButton!
    private var presMagnifierButton: ToolbarIconButton!
    private var presHUDButton: ToolbarIconButton!
    private var presTimerButton: ToolbarIconButton!

    // PLUS — Block 2: Annotation
    private var annotTextButton: ToolbarIconButton!
    private var annotPixelateButton: ToolbarIconButton!
    private var annotCurvedArrowButton: ToolbarIconButton!
    private var annotFillButton: ToolbarIconButton!

    // PLUS — Block 3: Productivity
    private var prodRegionButton: ToolbarIconButton!
    private var prodMultiMonButton: ToolbarIconButton!
    private var prodRulerButton: ToolbarIconButton!
    private var prodEyedropperButton: ToolbarIconButton!

    // Style & Actions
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

    func toggleSection(_ section: ExpandableSection) {
        FloatingTooltipController.shared.hide()
        expandedSection = (expandedSection == section) ? nil : section
        refreshFromState()
        onLayoutHeightChanged?()
    }

    private func buttons(for section: ExpandableSection) -> [ToolbarIconButton] {
        switch section {
        case .pro:
            return [arrowButton, highlighterButton, laserButton, stepStampButton, whiteboardButton, screenshotButton]
        case .plusTop5:
            return [top5TextButton, top5PixelateButton, top5FreezeButton, top5MagnifierButton, top5RegionButton, top5PresenterButton]
        case .plusPresent:
            return [presFreezeButton, presMagnifierButton, presHUDButton, presTimerButton]
        case .plusAnnotate:
            return [annotTextButton, annotPixelateButton, annotCurvedArrowButton, annotFillButton]
        case .plusProductive:
            return [prodRegionButton, prodMultiMonButton, prodRulerButton, prodEyedropperButton]
        }
    }

    func requiredHeight() -> CGFloat {
        let rowStep: CGFloat = 40.0
        var h: CGFloat = 30.0 + 4.0      // Drag handle
        h += rowStep + 2.0               // Visibility | Cursor
        h += 7.0                         // Divider 0
        h += 4.0 * rowStep               // Basic 4 rows
        h += 4.0

        // 5 collapsible section headers + expanded section rows
        for section in ExpandableSection.allCases {
            h += 24.0
            if expandedSection == section {
                let count = buttons(for: section).count
                let rows = ceil(CGFloat(count) / 2.0)
                h += rows * rowStep + 4.0
            }
        }

        h += 7.0                         // Divider 1
        h += rowStep                     // Brush | Palette
        if state.isColorTrayExpanded {
            h += 72.0
        }
        h += rowStep + 4.0               // Clear | Settings
        h += 34.0                        // Exit cap
        return h
    }

    private func buildControls() {
        dragHandle = DragHandleView(frame: .zero)
        dragHandle.onDragStart = { [weak self] pt in self?.onDragStart?(pt) }
        dragHandle.onDragMove = { [weak self] pt in self?.onDragMove?(pt) }
        dragHandle.onDragEnd = { [weak self] in self?.onDragEnd?() }
        dragHandle.onOpenSettings = { [weak self] in self?.onOpenSettings?() }
        dragHandle.onMinimize = { [weak self] in self?.onMinimizePanel?() }
        addSubview(dragHandle)

        // Basic
        visibilityButton = makeButton(icon: .symbol("eye"), tooltip: "Mostrar / Ocultar (⌃⌥V)") { [weak self] in self?.state.toggleVisibility() }
        cursorButton = makeButton(icon: .symbol("cursorarrow"), tooltip: "Cursor / Interactuar (⌃⌥1)") { [weak self] in self?.state.selectTool(.cursor) }
        penButton = makeButton(icon: .symbol("pencil"), tooltip: "Lápiz (⌃⌥2)") { [weak self] in self?.state.selectTool(.pen) }
        lineButton = makeButton(icon: .symbol("line.diagonal"), tooltip: "Línea (⌃⌥3 · Shift: 45°)") { [weak self] in self?.state.selectTool(.line) }
        rectButton = makeButton(icon: .symbol("rectangle"), tooltip: "Rectángulo (⌃⌥4 · Shift: cuadrado)") { [weak self] in self?.state.selectTool(.rect) }
        circleButton = makeButton(icon: .symbol("circle"), tooltip: "Círculo (⌃⌥5)") { [weak self] in self?.state.selectTool(.circle) }
        dashedButton = makeButton(icon: .dashedLine, tooltip: "Sólida / Punteada (⌃⌥D)") { [weak self] in self?.state.toggleDashed() }
        eraserButton = makeButton(icon: .eraser, tooltip: "Borrador (⌃⌥6)") { [weak self] in self?.state.selectTool(.eraser) }
        spotlightButton = makeButton(icon: .spotlight, tooltip: "Punto de enfoque (⌃⌥7 · Scroll: tamaño · Clic: fijar)") { [weak self] in self?.state.toggleSpotlight() }
        selectMoveButton = makeButton(icon: .selectMove, tooltip: "Seleccionar y mover objetos (⌘M · ⌫ borra)") { [weak self] in self?.state.selectTool(.selectMove) }
        undoButton = makeButton(icon: .symbol("arrow.uturn.backward"), tooltip: "Deshacer (⌃⌥Z)") { [weak self] in self?.state.undo() }

        // Collapsible Headers
        for section in ExpandableSection.allCases {
            let hdr = CollapsibleSectionHeaderView(section: section) { [weak self] in
                self?.toggleSection(section)
            }
            sectionHeaders[section] = hdr
            addSubview(hdr)
        }

        // PRO section
        arrowButton = makeButton(icon: .arrow, tooltip: "Flecha [PRO] (Shift: 45°)", badge: .pro) { [weak self] in self?.state.selectTool(.arrow) }
        highlighterButton = makeButton(icon: .highlighter, tooltip: "Resaltador translúcido [PRO]", badge: .pro) { [weak self] in self?.state.selectTool(.highlighter) }
        laserButton = makeButton(icon: .laser, tooltip: "Puntero láser efímero [PRO]", badge: .pro) { [weak self] in self?.state.selectTool(.laser) }
        stepStampButton = makeButton(icon: .stepStamp, tooltip: "Sellos numerados ① ② ③ [PRO]", badge: .pro) { [weak self] in self?.state.selectTool(.stepStamp) }
        whiteboardButton = makeButton(icon: .whiteboard, tooltip: "Pizarra instantánea [PRO]", badge: .pro) { [weak self] in self?.state.cycleBoardMode() }
        screenshotButton = makeButton(icon: .symbol("camera"), tooltip: "Captura pantalla completa [PRO]", badge: .pro) { [weak self] in self?.onCaptureScreenshot?() }

        // PLUS — Top 5 Destacadas
        top5TextButton = makeButton(icon: .textTool, tooltip: "Texto rápido en pantalla [PLUS]", badge: .plus) { [weak self] in self?.state.selectTool(.text) }
        top5PixelateButton = makeButton(icon: .pixelate, tooltip: "Censura / Pixelado [PLUS]", badge: .plus) { [weak self] in self?.state.selectTool(.pixelate) }
        top5FreezeButton = makeButton(icon: .freeze, tooltip: "Congelar pantalla [PLUS]", badge: .plus) { [weak self] in self?.state.toggleFreezeScreen() }
        top5MagnifierButton = makeButton(icon: .magnifier, tooltip: "Lupa / Zoom en vivo [PLUS]", badge: .plus) { [weak self] in self?.state.toggleMagnifier() }
        top5RegionButton = makeButton(icon: .regionCapture, tooltip: "Captura de región seleccionada [PLUS]", badge: .plus) { [weak self] in self?.state.selectTool(.regionCapture) }
        top5PresenterButton = makeButton(icon: .presenterHUD, tooltip: "Efectos cursor / clics / teclas [PLUS]", badge: .plus) { [weak self] in self?.state.togglePresenterHUD() }

        // PLUS — Block 1: Presentation
        presFreezeButton = makeButton(icon: .freeze, tooltip: "Congelar pantalla [PLUS]", badge: .plus) { [weak self] in self?.state.toggleFreezeScreen() }
        presMagnifierButton = makeButton(icon: .magnifier, tooltip: "Lupa / Zoom (Scroll: zoom · Clic: fijar) [PLUS]", badge: .plus) { [weak self] in self?.state.toggleMagnifier() }
        presHUDButton = makeButton(icon: .presenterHUD, tooltip: "Halo de cursor, ondas de clic y teclas [PLUS]", badge: .plus) { [weak self] in self?.state.togglePresenterHUD() }
        presTimerButton = makeButton(icon: .breakTimer, tooltip: "Temporizador de pausa en pantalla [PLUS]", badge: .plus) { [weak self] in self?.state.toggleBreakTimer() }

        // PLUS — Block 2: Annotation
        annotTextButton = makeButton(icon: .textTool, tooltip: "Texto rápido en pantalla [PLUS]", badge: .plus) { [weak self] in self?.state.selectTool(.text) }
        annotPixelateButton = makeButton(icon: .pixelate, tooltip: "Censura / Pixelado rápido [PLUS]", badge: .plus) { [weak self] in self?.state.selectTool(.pixelate) }
        annotCurvedArrowButton = makeButton(icon: .curvedArrow, tooltip: "Flecha curva [PLUS] (Shift invierte curva)", badge: .plus) { [weak self] in self?.state.selectTool(.curvedArrow) }
        annotFillButton = makeButton(icon: .shapeFill, tooltip: "Relleno translúcido en figuras [PLUS]", badge: .plus) { [weak self] in self?.state.toggleShapeFilled() }

        // PLUS — Block 3: Productivity
        prodRegionButton = makeButton(icon: .regionCapture, tooltip: "Captura de región seleccionada [PLUS]", badge: .plus) { [weak self] in self?.state.selectTool(.regionCapture) }
        prodMultiMonButton = makeButton(icon: .multiMonitor, tooltip: "Multi-monitor simultáneo [PLUS]", badge: .plus) { [weak self] in self?.onToggleMultiMonitor?() }
        prodRulerButton = makeButton(icon: .pixelRuler, tooltip: "Regla / Medidor de píxeles [PLUS]", badge: .plus) { [weak self] in self?.state.selectTool(.pixelRuler) }
        prodEyedropperButton = makeButton(icon: .eyedropper, tooltip: "Cuentagotas (guarda color en paleta) [PLUS]", badge: .plus) { [weak self] in self?.state.selectTool(.eyedropper) }

        // Style & Actions
        brushSizeButton = makeButton(icon: .brushDot, tooltip: "Grosor de pincel (⌃⌥B)") { [weak self] in self?.state.cycleBrushSize() }
        paletteButton = makeButton(icon: .colorSwatch, tooltip: "Color activo (clic para cambiar)") { [weak self] in
            self?.state.isColorTrayExpanded.toggle()
        }

        colorTrayView = ColorTrayView(state: state) { [weak self] idx in
            self?.state.selectPaletteIndex(idx)
            self?.state.isColorTrayExpanded = false
        }
        addSubview(colorTrayView)

        clearButton = makeButton(icon: .symbol("trash"), tooltip: "Limpiar pantalla (⌃⌥C)") { [weak self] in self?.state.clearCanvas() }

        exitButton = ExitCapButton(frame: .zero)
        exitButton.helpText = "Salir de penScreen (⌘Q)"
        exitButton.onClick = { NSApp.terminate(nil) }
        addSubview(exitButton)

        for _ in 0..<2 {
            let d = DividerView(frame: .zero)
            dividers.append(d)
            addSubview(d)
        }
    }

    private func makeButton(icon: ToolbarIconKind, tooltip: String, badge: BadgeStyle = .none, action: @escaping () -> Void) -> ToolbarIconButton {
        let btn = ToolbarIconButton(iconKind: icon, badgeStyle: badge, onClick: action)
        btn.helpText = tooltip
        addSubview(btn)
        return btn
    }

    func refreshFromState() {
        // Basic
        visibilityButton.iconKind = .symbol(state.isCanvasVisible ? "eye" : "eye.slash")
        visibilityButton.tintColor = state.isCanvasVisible ? AppTheme.accent : NSColor.gray
        visibilityButton.isActive = false

        setBasicButton(cursorButton, active: state.activeTool == .cursor)
        setBasicButton(penButton, active: state.activeTool == .pen)
        setBasicButton(lineButton, active: state.activeTool == .line)
        setBasicButton(rectButton, active: state.activeTool == .rect)
        setBasicButton(circleButton, active: state.activeTool == .circle)
        setBasicButton(dashedButton, active: state.isDashed)
        setBasicButton(eraserButton, active: state.activeTool == .eraser)

        spotlightButton.isActive = state.isSpotlightVisible
        spotlightButton.tintColor = state.isSpotlightPinned ? AppTheme.proGold : (spotlightButton.isActive ? AppTheme.accent : AppTheme.iconInactive)

        setBasicButton(selectMoveButton, active: state.activeTool == .selectMove)

        undoButton.isActive = false
        undoButton.tintColor = state.hasAnyDrawings ? AppTheme.iconInactive : AppTheme.iconDisabled

        // Headers
        for (section, header) in sectionHeaders {
            header.isExpanded = (expandedSection == section)
            header.hasActiveToolInside = sectionHasActiveFeature(section)
        }

        // PRO
        setProButton(arrowButton, active: state.activeTool == .arrow)
        setProButton(highlighterButton, active: state.activeTool == .highlighter)
        setProButton(laserButton, active: state.activeTool == .laser)
        setProButton(stepStampButton, active: state.activeTool == .stepStamp)
        setProButton(whiteboardButton, active: state.boardMode != .transparent)
        whiteboardButton.helpText = "Pizarra: \(state.boardMode.displayName) [PRO]"
        setProButton(screenshotButton, active: false)

        // PLUS
        let textActive = (state.activeTool == .text)
        let pixActive = (state.activeTool == .pixelate)
        let freezeActive = state.isScreenFrozen
        let magActive = state.isMagnifierVisible
        let regActive = (state.activeTool == .regionCapture)
        let hudActive = state.isPresenterHUDEnabled

        setPlusButton(top5TextButton, active: textActive)
        setPlusButton(top5PixelateButton, active: pixActive)
        setPlusButton(top5FreezeButton, active: freezeActive)
        setPlusButton(top5MagnifierButton, active: magActive)
        setPlusButton(top5RegionButton, active: regActive)
        setPlusButton(top5PresenterButton, active: hudActive)

        setPlusButton(presFreezeButton, active: freezeActive)
        setPlusButton(presMagnifierButton, active: magActive)
        setPlusButton(presHUDButton, active: hudActive)
        setPlusButton(presTimerButton, active: state.isBreakTimerActive)

        setPlusButton(annotTextButton, active: textActive)
        setPlusButton(annotPixelateButton, active: pixActive)
        setPlusButton(annotCurvedArrowButton, active: state.activeTool == .curvedArrow)
        setPlusButton(annotFillButton, active: state.isShapeFilled)

        setPlusButton(prodRegionButton, active: regActive)
        setPlusButton(prodMultiMonButton, active: AppPreferences.shared.multiMonitorEnabled)
        setPlusButton(prodRulerButton, active: state.activeTool == .pixelRuler)
        setPlusButton(prodEyedropperButton, active: state.activeTool == .eyedropper)

        // Style & Actions
        brushSizeButton.brushDotSize = state.brushSize
        brushSizeButton.tintColor = AppTheme.iconInactive
        brushSizeButton.helpText = "Grosor: \(Int(state.brushSize)) px (⌃⌥B)"

        paletteButton.tintColor = state.activeColor
        paletteButton.isActive = state.isColorTrayExpanded

        colorTrayView.isHidden = !state.isColorTrayExpanded
        colorTrayView.needsDisplay = true

        clearButton.tintColor = AppTheme.redAccent
        clearButton.isActive = false

        let license = LicenseManager.shared
        if license.activePlan.includesPlus {
            dragHandle.settingsTintColor = AppTheme.plusPurple
        } else if license.activePlan.includesPro {
            dragHandle.settingsTintColor = AppTheme.proGold
        } else {
            dragHandle.settingsTintColor = AppTheme.iconInactive
        }

        dragHandle.needsDisplay = true
        for hdr in sectionHeaders.values { hdr.needsDisplay = true }
        for d in dividers { d.needsDisplay = true }
        exitButton.needsDisplay = true

        layoutSubviewsNow()
        needsDisplay = true
    }

    private func setBasicButton(_ btn: ToolbarIconButton, active: Bool) {
        btn.isActive = active
        btn.tintColor = active ? AppTheme.accent : AppTheme.iconInactive
    }

    private func setProButton(_ btn: ToolbarIconButton, active: Bool) {
        btn.isActive = active
        btn.tintColor = active ? AppTheme.proGold : AppTheme.iconInactive
    }

    private func setPlusButton(_ btn: ToolbarIconButton, active: Bool) {
        btn.isActive = active
        btn.tintColor = active ? AppTheme.plusPurple : AppTheme.iconInactive
    }

    private func sectionHasActiveFeature(_ section: ExpandableSection) -> Bool {
        switch section {
        case .pro:
            return state.activeTool.isPro || state.boardMode != .transparent
        case .plusTop5:
            return state.activeTool == .text || state.activeTool == .pixelate || state.isScreenFrozen || state.isMagnifierVisible || state.activeTool == .regionCapture || state.isPresenterHUDEnabled
        case .plusPresent:
            return state.isScreenFrozen || state.isMagnifierVisible || state.isPresenterHUDEnabled || state.isBreakTimerActive
        case .plusAnnotate:
            return state.activeTool == .text || state.activeTool == .pixelate || state.activeTool == .curvedArrow || state.isShapeFilled
        case .plusProductive:
            return state.activeTool == .regionCapture || state.activeTool == .pixelRuler || state.activeTool == .eyedropper
        }
    }

    override func layout() {
        super.layout()
        layoutSubviewsNow()
    }

    func layoutSubviewsNow() {
        let w = bounds.width
        let btnSize: CGFloat = 38.0
        let colGap: CGFloat = 8.0
        let leftX = (w - (btnSize * 2 + colGap)) * 0.5
        let rightX = leftX + btnSize + colGap
        let rowStep: CGFloat = 40.0

        var y: CGFloat = 0.0

        dragHandle.frame = NSRect(x: 0, y: y, width: w, height: 30)
        y += 34

        visibilityButton.frame = NSRect(x: leftX, y: y, width: btnSize, height: btnSize)
        cursorButton.frame = NSRect(x: rightX, y: y, width: btnSize, height: btnSize)
        y += rowStep + 2

        dividers[0].frame = NSRect(x: 14, y: y, width: w - 28, height: 1)
        y += 6

        let basicPairs: [(ToolbarIconButton, ToolbarIconButton)] = [
            (penButton, lineButton),
            (rectButton, circleButton),
            (dashedButton, eraserButton),
            (spotlightButton, selectMoveButton),
        ]
        for (l, r) in basicPairs {
            l.frame = NSRect(x: leftX, y: y, width: btnSize, height: btnSize)
            r.frame = NSRect(x: rightX, y: y, width: btnSize, height: btnSize)
            y += rowStep
        }
        y += 4

        // Collapsible PRO & PLUS accordion sections
        for section in ExpandableSection.allCases {
            if let hdr = sectionHeaders[section] {
                hdr.frame = NSRect(x: 8, y: y, width: w - 16, height: 22)
            }
            y += 24

            let sectionButtons = buttons(for: section)
            let isOpen = (expandedSection == section)
            for (idx, btn) in sectionButtons.enumerated() {
                btn.isHidden = !isOpen
                if isOpen {
                    let row = idx / 2
                    let col = idx % 2
                    let bx = (col == 0) ? leftX : rightX
                    btn.frame = NSRect(x: bx, y: y + CGFloat(row) * rowStep, width: btnSize, height: btnSize)
                } else {
                    btn.frame = .zero
                }
            }
            if isOpen {
                let rows = ceil(CGFloat(sectionButtons.count) / 2.0)
                y += rows * rowStep + 4
            }
        }

        dividers[1].frame = NSRect(x: 14, y: y, width: w - 28, height: 1)
        y += 6

        brushSizeButton.frame = NSRect(x: leftX, y: y, width: btnSize, height: btnSize)
        paletteButton.frame = NSRect(x: rightX, y: y, width: btnSize, height: btnSize)
        y += rowStep

        if state.isColorTrayExpanded {
            colorTrayView.frame = NSRect(x: 10, y: y, width: w - 20, height: 64)
            y += 72
        } else {
            colorTrayView.frame = .zero
        }

        // Actions row: Undo | Clear
        undoButton.frame = NSRect(x: leftX, y: y, width: btnSize, height: btnSize)
        clearButton.frame = NSRect(x: rightX, y: y, width: btnSize, height: btnSize)

        exitButton.frame = NSRect(x: 0, y: bounds.height - 34, width: w, height: 34)
    }

    override func draw(_ dirtyRect: NSRect) {
        let insetRect = bounds.insetBy(dx: 1.0, dy: 1.0)
        let path = NSBezierPath(roundedRect: insetRect, xRadius: 22, yRadius: 22)
        AppTheme.toolbarBg.setFill()
        path.fill()

        let borderColor: NSColor
        if state.activeTool.isPlus || state.isScreenFrozen || state.isMagnifierVisible || state.isPresenterHUDEnabled || state.isBreakTimerActive {
            borderColor = AppTheme.plusPurple.withAlphaComponent(0.55)
        } else if state.activeTool.isPro || state.boardMode != .transparent || state.isSpotlightPinned {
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

// MARK: - Collapsible Section Header Bar

final class CollapsibleSectionHeaderView: NSView {
    let section: ExpandableSection
    private let onToggle: () -> Void
    var isExpanded: Bool = false { didSet { needsDisplay = true } }
    var hasActiveToolInside: Bool = false { didSet { needsDisplay = true } }
    private var isHovered: Bool = false
    private var trackingArea: NSTrackingArea?

    init(section: ExpandableSection, onToggle: @escaping () -> Void) {
        self.section = section
        self.onToggle = onToggle
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var isFlipped: Bool { return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
        FloatingTooltipController.shared.schedule(text: section.tooltip, anchorView: self)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
        FloatingTooltipController.shared.hide(for: self)
    }

    override func mouseDown(with event: NSEvent) {
        FloatingTooltipController.shared.hide()
        onToggle()
    }

    override func draw(_ dirtyRect: NSRect) {
        let accent = section.isPlus ? AppTheme.plusPurple : AppTheme.proGold
        let pillRect = bounds.insetBy(dx: 1, dy: 1)
        let bg = NSBezierPath(roundedRect: pillRect, xRadius: 7, yRadius: 7)

        let fillAlpha: CGFloat = isExpanded ? 0.22 : (isHovered ? 0.16 : 0.08)
        accent.withAlphaComponent(fillAlpha).setFill()
        bg.fill()

        let strokeAlpha: CGFloat = (isExpanded || hasActiveToolInside) ? 0.65 : 0.25
        accent.withAlphaComponent(strokeAlpha).setStroke()
        bg.lineWidth = 0.9
        bg.stroke()

        // Chevron + Title
        let chevron = isExpanded ? "▾" : "▸"
        let titleText = (section == .pro ? "\(chevron) PRO" : "\(chevron) \(section.label)") as NSString
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .semibold),
            .foregroundColor: AppTheme.sectionTitle,
        ]
        let tSz = titleText.size(withAttributes: titleAttrs)
        titleText.draw(at: NSPoint(x: 7, y: bounds.midY - tSz.height * 0.5), withAttributes: titleAttrs)

        // Right-side badge pill (PLUS or PRO dot)
        if section.isPlus {
            let bW: CGFloat = 28
            let bH: CGFloat = 11.5
            let bRect = NSRect(x: bounds.maxX - bW - 5, y: bounds.midY - bH * 0.5, width: bW, height: bH)
            let bp = NSBezierPath(roundedRect: bRect, xRadius: 5.5, yRadius: 5.5)
            AppTheme.plusPurple.setFill()
            bp.fill()

            let bTxt = "PLUS" as NSString
            let bAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 7.0, weight: .heavy),
                .foregroundColor: AppTheme.plusPurpleText,
            ]
            let bSz = bTxt.size(withAttributes: bAttrs)
            bTxt.draw(at: NSPoint(x: bRect.midX - bSz.width * 0.5, y: bRect.midY - bSz.height * 0.5), withAttributes: bAttrs)
        } else {
            let bW: CGFloat = 24
            let bH: CGFloat = 11.5
            let bRect = NSRect(x: bounds.maxX - bW - 5, y: bounds.midY - bH * 0.5, width: bW, height: bH)
            let bp = NSBezierPath(roundedRect: bRect, xRadius: 5.5, yRadius: 5.5)
            AppTheme.proGold.setFill()
            bp.fill()

            let bTxt = "PRO" as NSString
            let bAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 7.0, weight: .heavy),
                .foregroundColor: AppTheme.proGoldDark,
            ]
            let bSz = bTxt.size(withAttributes: bAttrs)
            bTxt.draw(at: NSPoint(x: bRect.midX - bSz.width * 0.5, y: bRect.midY - bSz.height * 0.5), withAttributes: bAttrs)
        }
    }
}

// MARK: - Drag Handle with Minimize Button

final class DragHandleView: NSView {
    var onDragStart: ((NSPoint) -> Void)?
    var onDragMove: ((NSPoint) -> Void)?
    var onDragEnd: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onMinimize: (() -> Void)?

    var settingsTintColor: NSColor = NSColor.white.withAlphaComponent(0.76) {
        didSet { needsDisplay = true }
    }

    private enum HoverZone: Equatable {
        case none
        case settings
        case grip
        case minimize
    }

    private var isDragging = false
    private var isSettingsHovered = false
    private var isMinimizeHovered = false
    private var hoverZone: HoverZone = .none
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    private var settingsButtonRect: NSRect {
        NSRect(x: 7.0, y: 6.0, width: 18.0, height: 18.0)
    }

    private var minimizeButtonRect: NSRect {
        NSRect(x: bounds.width - 25.0, y: 6.0, width: 18.0, height: 18.0)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        addCursorRect(settingsButtonRect, cursor: .arrow)
        addCursorRect(NSRect(x: 26.0, y: 0, width: max(0, bounds.width - 52.0), height: bounds.height), cursor: .openHand)
        addCursorRect(minimizeButtonRect, cursor: .arrow)
    }

    private func updateHover(at pt: NSPoint) {
        let setHov = settingsButtonRect.insetBy(dx: -2, dy: -2).contains(pt)
        let minHov = minimizeButtonRect.insetBy(dx: -2, dy: -2).contains(pt)
        let newZone: HoverZone = setHov ? .settings : (minHov ? .minimize : .grip)
        if setHov != isSettingsHovered || minHov != isMinimizeHovered {
            isSettingsHovered = setHov
            isMinimizeHovered = minHov
            needsDisplay = true
        }
        if newZone != hoverZone {
            hoverZone = newZone
            switch newZone {
            case .settings:
                let hk = GlobalHotKeyAction.openSettings.shortcutDisplay
                FloatingTooltipController.shared.schedule(text: "Ajustes y Licencias (\(hk))", anchorView: self, anchorRect: settingsButtonRect)
            case .minimize:
                let hk = GlobalHotKeyAction.togglePanel.shortcutDisplay
                FloatingTooltipController.shared.schedule(text: "Ocultar panel (\(hk))", anchorView: self, anchorRect: minimizeButtonRect)
            case .grip:
                FloatingTooltipController.shared.schedule(text: "Arrastrar panel", anchorView: self, anchorRect: bounds)
            case .none:
                FloatingTooltipController.shared.hide(for: self)
            }
        }
    }

    override func mouseEntered(with event: NSEvent) {
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        hoverZone = .none
        FloatingTooltipController.shared.hide(for: self)
        if isSettingsHovered || isMinimizeHovered {
            isSettingsHovered = false
            isMinimizeHovered = false
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        FloatingTooltipController.shared.hide()
        hoverZone = .none
        let localPt = convert(event.locationInWindow, from: nil)
        if settingsButtonRect.insetBy(dx: -2, dy: -2).contains(localPt) {
            isDragging = false
            onOpenSettings?()
            return
        }
        if minimizeButtonRect.insetBy(dx: -2, dy: -2).contains(localPt) {
            isDragging = false
            onMinimize?()
            return
        }
        isDragging = true
        let downPoint = window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
        onDragStart?(downPoint)
        NSCursor.closedHand.push()

        // Use an explicit event-tracking loop so re-homing the window across macOS separate Spaces
        // via orderOut/orderFrontRegardless never interrupts the drag stream.
        while isDragging {
            guard let next = NSApp.nextEvent(
                matching: [.leftMouseDragged, .leftMouseUp],
                until: .distantFuture,
                inMode: .eventTracking,
                dequeue: true
            ) else {
                break
            }
            if next.type == .leftMouseDragged {
                onDragMove?(NSEvent.mouseLocation)
            } else if next.type == .leftMouseUp {
                onDragMove?(NSEvent.mouseLocation)
                break
            }
        }

        isDragging = false
        onDragEnd?()
        NSCursor.pop()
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
        AppTheme.handleCapFill.setFill()
        bounds.fill()

        // Left Settings gear button inside handle
        let setRect = settingsButtonRect
        (isSettingsHovered ? AppTheme.handleButtonHoverBg : AppTheme.handleButtonBg).setFill()
        NSBezierPath(ovalIn: setRect).fill()
        let gearCfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
        if let base = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Ajustes")?.withSymbolConfiguration(gearCfg) {
            let tint = isSettingsHovered ? AppTheme.sectionTitle : settingsTintColor
            let tinted = NSImage(size: base.size, flipped: false) { r in
                base.draw(in: r); tint.set(); r.fill(using: .sourceAtop); return true
            }
            tinted.draw(in: NSRect(
                x: setRect.midX - tinted.size.width * 0.5,
                y: setRect.midY - tinted.size.height * 0.5,
                width: tinted.size.width,
                height: tinted.size.height
            ))
        }

        // Centered grip lines between left Settings button and right Minimize button
        AppTheme.handleGrip.setFill()
        let barW: CGFloat = 24
        let barH: CGFloat = 2
        let x = (bounds.width - barW) * 0.5
        NSBezierPath(roundedRect: NSRect(x: x, y: 11, width: barW, height: barH), xRadius: 1, yRadius: 1).fill()
        NSBezierPath(roundedRect: NSRect(x: x, y: 17, width: barW, height: barH), xRadius: 1, yRadius: 1).fill()

        // Right Minimize ("–") button inside handle
        let minRect = minimizeButtonRect
        (isMinimizeHovered ? AppTheme.handleButtonHoverBg : AppTheme.handleButtonBg).setFill()
        NSBezierPath(ovalIn: minRect).fill()

        let dashRect = NSRect(x: minRect.midX - 4.0, y: minRect.midY - 0.9, width: 8.0, height: 1.8)
        (isMinimizeHovered ? AppTheme.sectionTitle : AppTheme.iconInactive).setFill()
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

// MARK: - Tool Button with PRO / PLUS Badges & CoreGraphics Vector Icons

final class ToolbarIconButton: NSView {
    var iconKind: ToolbarIconKind { didSet { needsDisplay = true } }
    var tintColor: NSColor = AppTheme.iconInactive { didSet { needsDisplay = true } }
    var isActive: Bool = false { didSet { needsDisplay = true } }
    var brushDotSize: CGFloat = 5.0 { didSet { needsDisplay = true } }
    var helpText: String = "" {
        didSet {
            if isHovered && helpText != oldValue {
                FloatingTooltipController.shared.updateIfShowing(for: self, text: helpText)
            }
        }
    }
    let badgeStyle: BadgeStyle

    private let onClick: () -> Void
    private var isHovered: Bool = false
    private var trackingArea: NSTrackingArea?

    init(iconKind: ToolbarIconKind, badgeStyle: BadgeStyle = .none, onClick: @escaping () -> Void) {
        self.iconKind = iconKind
        self.badgeStyle = badgeStyle
        self.onClick = onClick
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var isFlipped: Bool { return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
        if !helpText.isEmpty {
            FloatingTooltipController.shared.schedule(text: helpText, anchorView: self)
        }
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
        FloatingTooltipController.shared.hide(for: self)
    }

    override func mouseDown(with event: NSEvent) {
        FloatingTooltipController.shared.hide()
        onClick()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()

        let bgRect = bounds.insetBy(dx: 1.5, dy: 1.5)
        let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 10, yRadius: 10)

        if isActive {
            let activeTint: NSColor
            switch badgeStyle {
            case .pro: activeTint = AppTheme.proGold
            case .plus: activeTint = AppTheme.plusPurple
            case .none: activeTint = tintColor
            }
            activeTint.withAlphaComponent(0.16).setFill()
            bgPath.fill()
            activeTint.withAlphaComponent(0.58).setStroke()
            bgPath.lineWidth = 1.4
            bgPath.stroke()
        } else if isHovered {
            AppTheme.hoverFill.setFill()
            bgPath.fill()
        }

        let yOff: CGFloat = (badgeStyle == .none) ? 0.0 : 2.5

        switch iconKind {
        case .symbol(let name): drawSymbol(named: name, color: tintColor, yOffset: yOff)
        case .dashedLine: drawDashedLineIcon(in: ctx, color: tintColor)
        case .eraser: drawEraserIcon(in: ctx, color: tintColor)
        case .spotlight: drawSpotlightIcon(in: ctx, color: tintColor)
        case .arrow: drawArrowIcon(in: ctx, color: tintColor, yOffset: yOff)
        case .highlighter: drawHighlighterIcon(in: ctx, color: tintColor, yOffset: yOff)
        case .laser: drawLaserIcon(in: ctx, color: tintColor, yOffset: yOff)
        case .stepStamp: drawStepStampIcon(in: ctx, color: tintColor, yOffset: yOff)
        case .whiteboard: drawWhiteboardIcon(in: ctx, color: tintColor, yOffset: yOff)
        case .textTool: drawTextIcon(in: ctx, color: tintColor, yOffset: yOff)
        case .pixelate: drawPixelateIcon(in: ctx, color: tintColor, yOffset: yOff)
        case .selectMove: drawSymbol(named: "arrow.up.and.down.and.arrow.left.and.right", color: tintColor, yOffset: yOff)
        case .curvedArrow: drawCurvedArrowIcon(in: ctx, color: tintColor, yOffset: yOff)
        case .shapeFill: drawShapeFillIcon(in: ctx, color: tintColor, yOffset: yOff)
        case .freeze: drawSymbol(named: "snowflake", color: tintColor, yOffset: yOff)
        case .magnifier: drawSymbol(named: "magnifyingglass", color: tintColor, yOffset: yOff)
        case .presenterHUD: drawSymbol(named: "cursorarrow.click.2", color: tintColor, yOffset: yOff)
        case .breakTimer: drawSymbol(named: "timer", color: tintColor, yOffset: yOff)
        case .regionCapture: drawSymbol(named: "viewfinder", color: tintColor, yOffset: yOff)
        case .multiMonitor: drawSymbol(named: "display.2", color: tintColor, yOffset: yOff)
        case .pixelRuler: drawSymbol(named: "ruler", color: tintColor, yOffset: yOff)
        case .eyedropper: drawSymbol(named: "eyedropper", color: tintColor, yOffset: yOff)
        case .brushDot: drawBrushDot(in: ctx, color: tintColor)
        case .colorSwatch: drawColorSwatchSquare(in: ctx, color: tintColor)
        }

        if badgeStyle != .none {
            drawMicroBadge(style: badgeStyle)
        }
        ctx.restoreGState()
    }

    private func drawMicroBadge(style: BadgeStyle) {
        let isPlus = (style == .plus)
        let bW: CGFloat = isPlus ? 21.0 : 18.0
        let bH: CGFloat = 8.8
        let rect = NSRect(x: bounds.maxX - bW - 1.0, y: 1.0, width: bW, height: bH)
        let pill = NSBezierPath(roundedRect: rect, xRadius: 4.2, yRadius: 4.2)
        (isPlus ? AppTheme.plusPurple : AppTheme.proGold).setFill()
        pill.fill()

        let text = (isPlus ? "PLUS" : "PRO") as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 5.8, weight: .heavy),
            .foregroundColor: isPlus ? AppTheme.plusPurpleText : AppTheme.proGoldDark,
        ]
        let sz = text.size(withAttributes: attrs)
        text.draw(at: NSPoint(x: rect.midX - sz.width * 0.5, y: rect.midY - sz.height * 0.5), withAttributes: attrs)
    }

    private func drawSymbol(named name: String, color: NSColor, yOffset: CGFloat) {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: helpText.isEmpty ? nil : helpText)?.withSymbolConfiguration(config) else { return }
        let tinted = NSImage(size: base.size, flipped: false) { rect in
            base.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        let s = tinted.size
        tinted.draw(in: NSRect(x: (bounds.width - s.width) * 0.5, y: (bounds.height - s.height) * 0.5 + yOffset, width: s.width, height: s.height))
    }

    private func drawDashedLineIcon(in ctx: CGContext, color: NSColor) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(2.2)
        ctx.setLineCap(.round)
        ctx.setLineDash(phase: 0, lengths: [4.0, 4.0])
        ctx.move(to: CGPoint(x: bounds.minX + 9, y: bounds.midY))
        ctx.addLine(to: CGPoint(x: bounds.maxX - 9, y: bounds.midY))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawEraserIcon(in ctx: CGContext, color: NSColor) {
        ctx.saveGState()
        ctx.translateBy(x: bounds.midX, y: bounds.midY)
        ctx.rotate(by: -.pi / 4.0)
        let body = CGRect(x: -7.5, y: -4.5, width: 15, height: 9)
        color.setStroke()
        let p = NSBezierPath(roundedRect: body, xRadius: 2.0, yRadius: 2.0)
        p.lineWidth = 1.5
        p.stroke()
        color.withAlphaComponent(0.32).setFill()
        NSBezierPath(roundedRect: CGRect(x: -7.5, y: -4.5, width: 6.2, height: 9), xRadius: 1.5, yRadius: 1.5).fill()
        ctx.restoreGState()
    }

    private func drawSpotlightIcon(in ctx: CGContext, color: NSColor) {
        ctx.saveGState()
        let cx = bounds.midX, cy = bounds.midY
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokeEllipse(in: CGRect(x: cx - 6.5, y: cy - 6.5, width: 13, height: 13))
        ctx.setFillColor(color.withAlphaComponent(0.85).cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 2.6, y: cy - 2.6, width: 5.2, height: 5.2))
        ctx.setLineCap(.round)
        for (dx, dy) in [(0.0, -1.0), (0.0, 1.0), (-1.0, 0.0), (1.0, 0.0)] {
            ctx.beginPath()
            ctx.move(to: CGPoint(x: cx + dx * 8.2, y: cy + dy * 8.2))
            ctx.addLine(to: CGPoint(x: cx + dx * 10.2, y: cy + dy * 10.2))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func drawArrowIcon(in ctx: CGContext, color: NSColor, yOffset: CGFloat) {
        ctx.saveGState()
        let cx = bounds.midX, cy = bounds.midY + yOffset
        let p1 = CGPoint(x: cx - 6.5, y: cy + 5.5)
        let p2 = CGPoint(x: cx + 6.5, y: cy - 6.0)
        ctx.setStrokeColor(color.cgColor); ctx.setFillColor(color.cgColor)
        ctx.setLineWidth(1.8); ctx.setLineCap(.round)
        ctx.beginPath(); ctx.move(to: p1); ctx.addLine(to: CGPoint(x: p2.x - 2, y: p2.y + 2)); ctx.strokePath()
        ctx.beginPath(); ctx.move(to: p2); ctx.addLine(to: CGPoint(x: p2.x - 6.5, y: p2.y + 0.8)); ctx.addLine(to: CGPoint(x: p2.x - 0.8, y: p2.y + 6.5)); ctx.closePath(); ctx.fillPath()
        ctx.restoreGState()
    }

    private func drawCurvedArrowIcon(in ctx: CGContext, color: NSColor, yOffset: CGFloat) {
        ctx.saveGState()
        let cx = bounds.midX, cy = bounds.midY + yOffset
        let p1 = CGPoint(x: cx - 7, y: cy + 6)
        let ctrl = CGPoint(x: cx - 6, y: cy - 6)
        let p2 = CGPoint(x: cx + 6, y: cy - 4)
        ctx.setStrokeColor(color.cgColor); ctx.setFillColor(color.cgColor)
        ctx.setLineWidth(1.7); ctx.setLineCap(.round)
        ctx.beginPath(); ctx.move(to: p1); ctx.addQuadCurve(to: p2, control: ctrl); ctx.strokePath()
        ctx.beginPath(); ctx.move(to: p2); ctx.addLine(to: CGPoint(x: p2.x - 5.5, y: p2.y - 2.5)); ctx.addLine(to: CGPoint(x: p2.x - 3.0, y: p2.y + 4.0)); ctx.closePath(); ctx.fillPath()
        ctx.restoreGState()
    }

    private func drawHighlighterIcon(in ctx: CGContext, color: NSColor, yOffset: CGFloat) {
        ctx.saveGState()
        let cx = bounds.midX, cy = bounds.midY + yOffset
        color.withAlphaComponent(0.32).setFill()
        NSBezierPath(roundedRect: NSRect(x: cx - 8, y: cy + 4, width: 16, height: 3.5), xRadius: 1.5, yRadius: 1.5).fill()
        ctx.translateBy(x: cx, y: cy - 1)
        ctx.rotate(by: -.pi / 4.0)
        color.setStroke()
        let p = NSBezierPath(roundedRect: NSRect(x: -5, y: -3, width: 10.5, height: 6), xRadius: 1.3, yRadius: 1.3)
        p.lineWidth = 1.5; p.stroke()
        ctx.restoreGState()
    }

    private func drawLaserIcon(in ctx: CGContext, color: NSColor, yOffset: CGFloat) {
        ctx.saveGState()
        let cx = bounds.midX, cy = bounds.midY + yOffset
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: CGRect(x: cx - 3, y: cy - 3, width: 6, height: 6))
        ctx.setStrokeColor(color.cgColor); ctx.setLineWidth(1.3); ctx.setLineCap(.round)
        for i in 0..<6 {
            let a = CGFloat(i) * (.pi / 3.0)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: cx + cos(a) * 5.0, y: cy + sin(a) * 5.0))
            ctx.addLine(to: CGPoint(x: cx + cos(a) * 8.2, y: cy + sin(a) * 8.2))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func drawStepStampIcon(in ctx: CGContext, color: NSColor, yOffset: CGFloat) {
        ctx.saveGState()
        let cx = bounds.midX, cy = bounds.midY + yOffset
        ctx.setStrokeColor(color.cgColor); ctx.setLineWidth(1.5)
        ctx.strokeEllipse(in: CGRect(x: cx - 7.5, y: cy - 7.5, width: 15, height: 15))
        let str = "1" as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .bold), .foregroundColor: color]
        let sz = str.size(withAttributes: attrs)
        str.draw(at: NSPoint(x: cx - sz.width * 0.5, y: cy - sz.height * 0.5), withAttributes: attrs)
        ctx.restoreGState()
    }

    private func drawWhiteboardIcon(in ctx: CGContext, color: NSColor, yOffset: CGFloat) {
        ctx.saveGState()
        let cx = bounds.midX, cy = bounds.midY + yOffset
        let board = NSRect(x: cx - 7.5, y: cy - 5.5, width: 15, height: 10)
        color.setStroke()
        let p = NSBezierPath(roundedRect: board, xRadius: 1.8, yRadius: 1.8)
        p.lineWidth = 1.5; p.stroke()
        ctx.setStrokeColor(color.cgColor); ctx.setLineWidth(1.4); ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: cx - 3, y: board.maxY)); ctx.addLine(to: CGPoint(x: cx - 5, y: board.maxY + 3.5))
        ctx.move(to: CGPoint(x: cx + 3, y: board.maxY)); ctx.addLine(to: CGPoint(x: cx + 5, y: board.maxY + 3.5))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawTextIcon(in ctx: CGContext, color: NSColor, yOffset: CGFloat) {
        let str = "T" as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15, weight: .bold), .foregroundColor: color]
        let sz = str.size(withAttributes: attrs)
        str.draw(at: NSPoint(x: bounds.midX - sz.width * 0.5, y: bounds.midY - sz.height * 0.5 + yOffset), withAttributes: attrs)
    }

    private func drawPixelateIcon(in ctx: CGContext, color: NSColor, yOffset: CGFloat) {
        ctx.saveGState()
        let cx = bounds.midX, cy = bounds.midY + yOffset
        let cell: CGFloat = 4.2
        let startX = cx - cell * 1.5
        let startY = cy - cell * 1.5
        for r in 0..<3 {
            for c in 0..<3 {
                let alpha: CGFloat = ((r + c) % 2 == 0) ? 0.90 : 0.30
                color.withAlphaComponent(alpha).setFill()
                NSRect(x: startX + CGFloat(c) * cell, y: startY + CGFloat(r) * cell, width: cell - 0.5, height: cell - 0.5).fill()
            }
        }
        ctx.restoreGState()
    }

    private func drawShapeFillIcon(in ctx: CGContext, color: NSColor, yOffset: CGFloat) {
        ctx.saveGState()
        let cx = bounds.midX, cy = bounds.midY + yOffset
        let rect = NSRect(x: cx - 7, y: cy - 5.5, width: 14, height: 11)
        let p = NSBezierPath(roundedRect: rect, xRadius: 2.5, yRadius: 2.5)
        color.withAlphaComponent(0.35).setFill(); p.fill()
        color.setStroke(); p.lineWidth = 1.6; p.stroke()
        ctx.restoreGState()
    }

    private func drawBrushDot(in ctx: CGContext, color: NSColor) {
        let d = max(5.0, min(20.0, brushDotSize))
        let dotRect = NSRect(x: (bounds.width - d) * 0.5, y: (bounds.height - d) * 0.5, width: d, height: d)
        ctx.saveGState()
        color.setFill()
        NSBezierPath(ovalIn: dotRect).fill()
        ctx.restoreGState()
    }

    private func drawColorSwatchSquare(in ctx: CGContext, color: NSColor) {
        let side: CGFloat = 22.0
        let rect = NSRect(x: (bounds.width - side) * 0.5, y: (bounds.height - side) * 0.5, width: side, height: side)
        let path = NSBezierPath(roundedRect: rect, xRadius: 5.5, yRadius: 5.5)
        ctx.saveGState()
        color.setFill()
        path.fill()
        (isActive || isHovered ? AppTheme.swatchActiveBorder : AppTheme.swatchBorder).setStroke()
        path.lineWidth = 1.4
        path.stroke()
        ctx.restoreGState()
    }
}

final class ColorTrayView: NSView {
    private let state: AppState
    private let onSelectIndex: (Int) -> Void

    init(state: AppState, onSelectIndex: @escaping (Int) -> Void) {
        self.state = state
        self.onSelectIndex = onSelectIndex
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var isFlipped: Bool { return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    private func swatchRect(at index: Int) -> NSRect {
        let size: CGFloat = 18.0
        let gap: CGFloat = 5.0
        let row = index / 4
        let col = index % 4
        let countInRow = (row == 0) ? min(4, state.palette.count) : max(1, state.palette.count - 4)
        let rowW = CGFloat(countInRow) * size + CGFloat(countInRow - 1) * gap
        let startX = (bounds.width - rowW) * 0.5
        return NSRect(x: startX + CGFloat(col) * (size + gap), y: 10.0 + CGFloat(row) * (size + 8.0), width: size, height: size)
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        for i in 0..<state.palette.count {
            if swatchRect(at: i).insetBy(dx: -3, dy: -3).contains(pt) {
                onSelectIndex(i)
                return
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        AppTheme.colorTrayBg.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 10, yRadius: 10).fill()

        for (i, color) in state.palette.enumerated() {
            let rect = swatchRect(at: i)
            let oval = NSBezierPath(ovalIn: rect)
            color.setFill(); oval.fill()
            if i == state.activePaletteIndex {
                AppTheme.swatchActiveBorder.setStroke(); oval.lineWidth = 2.0; oval.stroke()
            } else {
                AppTheme.swatchBorder.setStroke(); oval.lineWidth = 0.8; oval.stroke()
            }
        }
    }
}

final class ExitCapButton: NSView {
    var onClick: (() -> Void)?
    var helpText: String = ""
    private var isHovered: Bool = false
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
        if !helpText.isEmpty {
            FloatingTooltipController.shared.schedule(text: helpText, anchorView: self)
        }
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
        FloatingTooltipController.shared.hide(for: self)
    }

    override func mouseDown(with event: NSEvent) {
        FloatingTooltipController.shared.hide()
        onClick?()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        let clipRect = NSRect(x: 1.5, y: -22, width: bounds.width - 3, height: bounds.height + 20.5)
        NSBezierPath(roundedRect: clipRect, xRadius: 20.5, yRadius: 20.5).addClip()
        NSColor.systemRed.withAlphaComponent(isHovered ? 0.24 : 0.10).setFill()
        bounds.fill()

        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        if let base = NSImage(systemSymbolName: "power", accessibilityDescription: "Quit")?.withSymbolConfiguration(config) {
            let tint = AppTheme.redAccent.withAlphaComponent(isHovered ? 1.0 : 0.82)
            let tinted = NSImage(size: base.size, flipped: false) { rect in
                base.draw(in: rect); tint.set(); rect.fill(using: .sourceAtop); return true
            }
            tinted.draw(in: NSRect(x: (bounds.width - tinted.size.width) * 0.5, y: (bounds.height - tinted.size.height) * 0.5, width: tinted.size.width, height: tinted.size.height))
        }
        ctx.restoreGState()
    }
}

// MARK: - Elevated Floating Tooltip (Always Above Toolbar & Overlays)

final class FloatingTooltipController {
    static let shared = FloatingTooltipController()

    private let panel: FloatingTooltipPanel
    private let tooltipView: FloatingTooltipView
    private var pendingTimer: Timer?
    private weak var activeOwner: NSView?
    private var activeAnchorRect: NSRect?
    private var activeText: String = ""
    private var lastHideTime: TimeInterval = 0
    private var currentSpaceDisplayID: CGDirectDisplayID?

    private init() {
        self.tooltipView = FloatingTooltipView(frame: NSRect(x: 0, y: 0, width: 120, height: 26))
        self.panel = FloatingTooltipPanel(contentView: tooltipView)
    }

    func schedule(text: String, anchorView: NSView, anchorRect: NSRect? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            hide(for: anchorView)
            return
        }

        pendingTimer?.invalidate()
        pendingTimer = nil

        let wasVisibleOrRecent = panel.isVisible || (CACurrentMediaTime() - lastHideTime < 0.35)
        activeOwner = anchorView
        activeAnchorRect = anchorRect
        activeText = trimmed

        let delay: TimeInterval = wasVisibleOrRecent ? 0.05 : 0.36
        pendingTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.presentCurrent()
        }
    }

    func updateIfShowing(for owner: NSView, text: String) {
        guard activeOwner === owner, panel.isVisible else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            hide(for: owner)
            return
        }
        activeText = trimmed
        presentCurrent()
    }

    func hide(for owner: NSView) {
        guard activeOwner === owner else { return }
        hide()
    }

    func hide() {
        pendingTimer?.invalidate()
        pendingTimer = nil
        activeOwner = nil
        activeAnchorRect = nil
        if panel.isVisible {
            lastHideTime = CACurrentMediaTime()
            panel.orderOut(nil)
        }
    }

    func refreshAppearance() {
        tooltipView.needsDisplay = true
        if panel.isVisible {
            panel.invalidateShadow()
        }
    }

    private func presentCurrent() {
        pendingTimer?.invalidate()
        pendingTimer = nil

        guard let owner = activeOwner,
              let anchorWindow = owner.window,
              anchorWindow.isVisible,
              !owner.isHiddenOrHasHiddenAncestor,
              !activeText.isEmpty else {
            hide()
            return
        }

        // Guard against missed mouseExited events during fast cursor exits
        let mouseLoc = NSEvent.mouseLocation
        if !anchorWindow.frame.insetBy(dx: -4, dy: -4).contains(mouseLoc) {
            hide()
            return
        }

        tooltipView.text = activeText
        let size = tooltipView.intrinsicBubbleSize()

        let localRect = activeAnchorRect ?? owner.bounds
        let rectInWindow = owner.convert(localRect, to: nil)
        let anchorScreenRect = anchorWindow.convertToScreen(rectInWindow)
        let toolbarFrame = anchorWindow.frame

        let screen = anchorWindow.screen
            ?? NSScreen.screens.first(where: { $0.frame.intersects(toolbarFrame) })
            ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)

        let gap: CGFloat = 8.0
        let edgeMargin: CGFloat = 8.0
        let leftX = toolbarFrame.minX - gap - size.width
        let rightX = toolbarFrame.maxX + gap
        let fitsLeft = leftX >= visibleFrame.minX + edgeMargin
        let fitsRight = rightX + size.width <= visibleFrame.maxX - edgeMargin
        let preferLeft = toolbarFrame.midX >= visibleFrame.midX

        var originX: CGFloat
        if preferLeft {
            if fitsLeft {
                originX = leftX
            } else if fitsRight {
                originX = rightX
            } else {
                originX = max(visibleFrame.minX + edgeMargin, min(leftX, visibleFrame.maxX - size.width - edgeMargin))
            }
        } else {
            if fitsRight {
                originX = rightX
            } else if fitsLeft {
                originX = leftX
            } else {
                originX = max(visibleFrame.minX + edgeMargin, min(rightX, visibleFrame.maxX - size.width - edgeMargin))
            }
        }

        var originY = round(anchorScreenRect.midY - size.height * 0.5)
        originY = max(visibleFrame.minY + edgeMargin, min(originY, visibleFrame.maxY - size.height - edgeMargin))

        let targetFrame = NSRect(x: round(originX), y: originY, width: size.width, height: size.height)
        let targetDisplayID = screen?.displayID
        if NSScreen.screensHaveSeparateSpaces && currentSpaceDisplayID != targetDisplayID {
            panel.orderOut(nil)
            currentSpaceDisplayID = targetDisplayID
        }
        panel.setFrame(targetFrame, display: false)
        tooltipView.frame = NSRect(origin: .zero, size: targetFrame.size)
        tooltipView.needsDisplay = true
        panel.orderFrontRegardless()
        panel.invalidateShadow()
    }
}

private final class FloatingTooltipPanel: NSWindow {
    init(contentView: NSView) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 120, height: 26),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.isReleasedWhenClosed = false
        self.hidesOnDeactivate = false
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.ignoresMouseEvents = true
        // Strictly above ToolbarWindow (screenSaverWindow - 1) and CanvasOverlayWindow (screenSaverWindow - 2)
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        self.contentView = contentView
    }

    override var canBecomeKey: Bool { return false }
    override var canBecomeMain: Bool { return false }
}

private final class FloatingTooltipView: NSView {
    var text: String = "" {
        didSet { needsDisplay = true }
    }

    private let hPad: CGFloat = 10.0
    private let vPad: CGFloat = 5.0

    override var isOpaque: Bool { return false }

    private var textAttributes: [NSAttributedString.Key: Any] {
        [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
            .foregroundColor: AppTheme.tooltipText,
        ]
    }

    func intrinsicBubbleSize() -> NSSize {
        let measured = (text as NSString).size(withAttributes: textAttributes)
        let w = ceil(measured.width) + hPad * 2.0 + 2.0
        let h = max(24.0, ceil(measured.height) + vPad * 2.0)
        return NSSize(width: w, height: h)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        bounds.fill(using: .copy)

        let rect = bounds.insetBy(dx: 0.75, dy: 0.75)
        let path = NSBezierPath(roundedRect: rect, xRadius: 7.0, yRadius: 7.0)
        AppTheme.tooltipBg.setFill()
        path.fill()
        AppTheme.tooltipBorder.setStroke()
        path.lineWidth = 1.0
        path.stroke()

        let attrs = textAttributes
        let sz = (text as NSString).size(withAttributes: attrs)
        let drawPt = NSPoint(
            x: round((bounds.width - sz.width) * 0.5),
            y: round((bounds.height - sz.height) * 0.5)
        )
        (text as NSString).draw(at: drawPt, withAttributes: attrs)
    }
}
