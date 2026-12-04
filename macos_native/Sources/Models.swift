import Cocoa

enum DrawType: CaseIterable {
    // Basic tools
    case cursor
    case pen
    case line
    case rect
    case circle
    case eraser
    case spotlight

    // PRO tools
    case arrow
    case highlighter
    case laser
    case stepStamp

    var isPro: Bool {
        switch self {
        case .arrow, .highlighter, .laser, .stepStamp:
            return true
        default:
            return false
        }
    }
}

enum BoardMode: Int, CaseIterable {
    case transparent = 0
    case darkBoard = 1
    case whiteBoard = 2

    var next: BoardMode {
        switch self {
        case .transparent: return .darkBoard
        case .darkBoard: return .whiteBoard
        case .whiteBoard: return .transparent
        }
    }

    var displayName: String {
        switch self {
        case .transparent: return "Escritorio transparente"
        case .darkBoard: return "Pizarra oscura"
        case .whiteBoard: return "Pizarra blanca"
        }
    }
}

enum SpotlightShape {
    case circle
    case roundedRect

    var toggled: SpotlightShape {
        self == .circle ? .roundedRect : .circle
    }
}

struct DrawElement {
    let type: DrawType
    var points: [CGPoint]
    let color: NSColor
    let strokeWidth: CGFloat
    let isDashed: Bool
    var stampNumber: Int? = nil
}

struct LaserStroke {
    var points: [CGPoint]
    let color: NSColor
    let strokeWidth: CGFloat
    var lastUpdated: TimeInterval
}

enum AppTheme {
    static let accent = NSColor(srgbRed: 0x00 / 255.0, green: 0xAD / 255.0, blue: 0xB5 / 255.0, alpha: 1.0)
    static let proGold = NSColor(srgbRed: 0xF5 / 255.0, green: 0xB0 / 255.0, blue: 0x41 / 255.0, alpha: 1.0)
    static let proGoldDark = NSColor(srgbRed: 0x1A / 255.0, green: 0x16 / 255.0, blue: 0x08 / 255.0, alpha: 1.0)
    static let toolbarBg = NSColor(srgbRed: 0x1E / 255.0, green: 0x20 / 255.0, blue: 0x22 / 255.0, alpha: 0.92)
    static let toolbarBorder = NSColor.white.withAlphaComponent(0.14)
    static let divider = NSColor.white.withAlphaComponent(0.10)
    static let iconInactive = NSColor.white.withAlphaComponent(0.78)
    static let redAccent = NSColor(srgbRed: 1.0, green: 0x52 / 255.0, blue: 0x52 / 255.0, alpha: 1.0)

    static let palette: [NSColor] = [
        NSColor(srgbRed: 0xFF / 255.0, green: 0x2E / 255.0, blue: 0x63 / 255.0, alpha: 1.0), // Neon Red
        NSColor(srgbRed: 0x08 / 255.0, green: 0xD9 / 255.0, blue: 0xD6 / 255.0, alpha: 1.0), // Cyan
        NSColor(srgbRed: 0xFF / 255.0, green: 0xD4 / 255.0, blue: 0x60 / 255.0, alpha: 1.0), // Yellow
        NSColor(srgbRed: 0xF0 / 255.0, green: 0x8A / 255.0, blue: 0x5D / 255.0, alpha: 1.0), // Orange
        NSColor(srgbRed: 0xB8 / 255.0, green: 0x3B / 255.0, blue: 0x5E / 255.0, alpha: 1.0), // Purple
        NSColor.white,                                                                      // White
        NSColor(srgbRed: 0x25 / 255.0, green: 0x2A / 255.0, blue: 0x34 / 255.0, alpha: 1.0), // Dark Grey
    ]

    static let brushSizes: [CGFloat] = [2.0, 5.0, 10.0, 15.0, 25.0]
}

final class AppState {
    var activeTool: DrawType = .cursor {
        didSet {
            if activeTool != .cursor && activeTool != .spotlight {
                isCanvasVisible = true
            }
            if activeTool == .cursor {
                isSpotlightPinned = false
            }
            notifyChange()
        }
    }

    var activeColor: NSColor = AppTheme.palette[0] {
        didSet { notifyChange() }
    }

    var brushSize: CGFloat = 5.0 {
        didSet { notifyChange() }
    }

    var isDashed: Bool = false {
        didSet { notifyChange() }
    }

    var isCanvasVisible: Bool = true {
        didSet { notifyChange() }
    }

    var isColorTrayExpanded: Bool = false {
        didSet { notifyChange() }
    }

    // PRO: Instant whiteboard / blackboard mode
    var boardMode: BoardMode = .transparent {
        didSet { notifyChange() }
    }

    // Spotlight ("Punto de enfoque") + PRO pinning/shape/opacity
    var spotlightCenter: CGPoint? = nil {
        didSet { notifyCanvasOnly() }
    }

    var spotlightRadius: CGFloat = 140.0 {
        didSet { notifyCanvasOnly() }
    }

    var spotlightShape: SpotlightShape = .circle {
        didSet { notifyCanvasOnly() }
    }

    var isSpotlightPinned: Bool = false {
        didSet { notifyChange() }
    }

    var spotlightDimAlpha: CGFloat {
        get { AppPreferences.shared.spotlightDimAlpha }
        set {
            AppPreferences.shared.spotlightDimAlpha = newValue
            notifyCanvasOnly()
        }
    }

    let spotlightMinRadius: CGFloat = 40.0
    let spotlightMaxRadius: CGFloat = 650.0

    // Drawing elements & Undo/Redo
    var drawingElements: [DrawElement] = [] {
        didSet { notifyCanvasOnly() }
    }

    var redoStack: [DrawElement] = []

    var currentDrawingElement: DrawElement? {
        didSet { notifyCanvasOnly() }
    }

    // PRO: Ephemeral laser strokes
    var laserStrokes: [LaserStroke] = [] {
        didSet { notifyCanvasOnly() }
    }

    // PRO: Auto-incrementing numbered step stamp counter
    var nextStepNumber: Int = 1

    // HUD transient toast notification text
    var hudMessage: String? = nil {
        didSet { notifyCanvasOnly() }
    }
    private var hudTimer: Timer?

    var onStateChanged: (() -> Void)?
    var onCanvasNeedsRedraw: (() -> Void)?
    var onProGateBlocked: ((String) -> Void)?

    var isSpotlightVisible: Bool {
        activeTool == .spotlight || isSpotlightPinned
    }

    var isSpotlightTrackingMouse: Bool {
        activeTool == .spotlight && !isSpotlightPinned
    }

    var isDrawingInteractive: Bool {
        activeTool != .cursor && activeTool != .spotlight && isCanvasVisible
    }

    var shouldCaptureCanvasEvents: Bool {
        isDrawingInteractive || activeTool == .spotlight
    }

    func selectTool(_ tool: DrawType) {
        if tool.isPro && !LicenseManager.shared.canUseProFeatures {
            onProGateBlocked?("Esta herramienta requiere penScreen PRO.")
            return
        }
        activeTool = tool
    }

    func toggleSpotlight() {
        if activeTool == .spotlight || isSpotlightPinned {
            isSpotlightPinned = false
            activeTool = .cursor
        } else {
            activeTool = .spotlight
            showHUD("Punto de enfoque — Scroll: tamaño · Clic: fijar · R: forma")
        }
    }

    func cycleBoardMode() {
        guard LicenseManager.shared.canUseProFeatures else {
            onProGateBlocked?("La pizarra instantánea requiere penScreen PRO.")
            return
        }
        boardMode = boardMode.next
        if boardMode != .transparent && activeTool == .cursor {
            activeTool = .pen
        }
        showHUD("Pizarra: \(boardMode.displayName)")
    }

    func cycleBrushSize() {
        let idx = AppTheme.brushSizes.firstIndex(of: brushSize) ?? 1
        let next = (idx + 1) % AppTheme.brushSizes.count
        brushSize = AppTheme.brushSizes[next]
        showHUD("Grosor: \(Int(brushSize)) px")
    }

    func toggleVisibility() {
        isCanvasVisible.toggle()
        showHUD(isCanvasVisible ? "Anotaciones visibles" : "Anotaciones ocultas")
    }

    func toggleDashed() {
        isDashed.toggle()
        showHUD(isDashed ? "Línea punteada" : "Línea sólida")
    }

    func adjustSpotlightRadius(by delta: CGFloat) {
        let updated = max(spotlightMinRadius, min(spotlightMaxRadius, spotlightRadius + delta))
        if abs(updated - spotlightRadius) > 0.1 {
            spotlightRadius = updated
        }
    }

    func adjustSpotlightDim(by delta: CGFloat) {
        spotlightDimAlpha = max(0.25, min(0.92, spotlightDimAlpha + delta))
    }

    func commitElement(_ element: DrawElement) {
        redoStack.removeAll()
        drawingElements.append(element)
    }

    func clearCanvas() {
        drawingElements.removeAll()
        redoStack.removeAll()
        currentDrawingElement = nil
        laserStrokes.removeAll()
        nextStepNumber = 1
        showHUD("Pantalla limpiada")
    }

    func undo() {
        if currentDrawingElement != nil {
            currentDrawingElement = nil
            return
        }
        if let last = drawingElements.popLast() {
            redoStack.append(last)
            if last.type == .stepStamp, let n = last.stampNumber {
                nextStepNumber = max(1, n)
            }
        }
    }

    func redo() {
        if let restored = redoStack.popLast() {
            drawingElements.append(restored)
            if restored.type == .stepStamp, let n = restored.stampNumber {
                nextStepNumber = max(nextStepNumber, n + 1)
            }
        }
    }

    func showHUD(_ message: String, duration: TimeInterval = 1.9) {
        hudTimer?.invalidate()
        hudMessage = message
        hudTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            self?.hudMessage = nil
        }
    }

    func notifyPreferencesChanged() {
        notifyChange()
    }

    private func notifyChange() {
        onStateChanged?()
        onCanvasNeedsRedraw?()
    }

    private func notifyCanvasOnly() {
        onCanvasNeedsRedraw?()
    }
}
