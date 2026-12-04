import Cocoa

enum DrawType: CaseIterable {
    case cursor
    case pen
    case line
    case rect
    case circle
    case eraser
    case spotlight
}

struct DrawElement {
    let type: DrawType
    var points: [CGPoint]
    let color: NSColor
    let strokeWidth: CGFloat
    let isDashed: Bool
}

enum AppTheme {
    static let accent = NSColor(srgbRed: 0x00 / 255.0, green: 0xAD / 255.0, blue: 0xB5 / 255.0, alpha: 1.0)
    static let toolbarBg = NSColor(srgbRed: 0x1E / 255.0, green: 0x20 / 255.0, blue: 0x22 / 255.0, alpha: 0.90)
    static let toolbarBorder = NSColor.white.withAlphaComponent(0.14)
    static let divider = NSColor.white.withAlphaComponent(0.10)
    static let iconInactive = NSColor.white.withAlphaComponent(0.75)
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
            if activeTool != .cursor {
                isCanvasVisible = true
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

    // Spotlight ("Punto de enfoque") state
    var spotlightCenter: CGPoint? = nil {
        didSet { notifyCanvasOnly() }
    }

    var spotlightRadius: CGFloat = 140.0 {
        didSet { notifyCanvasOnly() }
    }

    let spotlightMinRadius: CGFloat = 40.0
    let spotlightMaxRadius: CGFloat = 650.0
    let spotlightDimAlpha: CGFloat = 0.68

    var drawingElements: [DrawElement] = [] {
        didSet { notifyCanvasOnly() }
    }

    var currentDrawingElement: DrawElement? {
        didSet { notifyCanvasOnly() }
    }

    var onStateChanged: (() -> Void)?
    var onCanvasNeedsRedraw: (() -> Void)?

    var isSpotlightActive: Bool {
        activeTool == .spotlight
    }

    var isDrawingInteractive: Bool {
        activeTool != .cursor && activeTool != .spotlight && isCanvasVisible
    }

    var shouldCaptureCanvasEvents: Bool {
        isDrawingInteractive || isSpotlightActive
    }

    func adjustSpotlightRadius(by delta: CGFloat) {
        let updated = max(spotlightMinRadius, min(spotlightMaxRadius, spotlightRadius + delta))
        if abs(updated - spotlightRadius) > 0.1 {
            spotlightRadius = updated
        }
    }

    func cycleBrushSize() {
        let idx = AppTheme.brushSizes.firstIndex(of: brushSize) ?? 1
        let next = (idx + 1) % AppTheme.brushSizes.count
        brushSize = AppTheme.brushSizes[next]
    }

    func toggleVisibility() {
        isCanvasVisible.toggle()
    }

    func toggleDashed() {
        isDashed.toggle()
    }

    func clearCanvas() {
        drawingElements.removeAll()
        currentDrawingElement = nil
    }

    func undo() {
        if currentDrawingElement != nil {
            currentDrawingElement = nil
        } else if !drawingElements.isEmpty {
            drawingElements.removeLast()
        }
    }

    private func notifyChange() {
        onStateChanged?()
        onCanvasNeedsRedraw?()
    }

    private func notifyCanvasOnly() {
        onCanvasNeedsRedraw?()
    }
}
