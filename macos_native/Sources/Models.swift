import Cocoa

enum FeatureTier {
    case basic
    case pro
    case plus
}

enum DrawType: CaseIterable {
    // Basic tools
    case cursor
    case pen
    case line
    case rect
    case circle
    case eraser
    case spotlight
    case selectMove

    // PRO tools
    case arrow
    case highlighter
    case laser
    case stepStamp

    // PLUS tools
    case text
    case pixelate
    case curvedArrow
    case magnifier
    case regionCapture
    case pixelRuler
    case eyedropper

    var tier: FeatureTier {
        switch self {
        case .cursor, .pen, .line, .rect, .circle, .eraser, .spotlight, .selectMove:
            return .basic
        case .arrow, .highlighter, .laser, .stepStamp:
            return .pro
        case .text, .pixelate, .curvedArrow, .magnifier, .regionCapture, .pixelRuler, .eyedropper:
            return .plus
        }
    }

    var isPro: Bool { tier == .pro }
    var isPlus: Bool { tier == .plus }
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
    var text: String? = nil
    var fontSize: CGFloat = 22.0
    var isFilled: Bool = false
    var fillOpacity: CGFloat = 0.22
    var pixelatedImage: CGImage? = nil
}

struct LaserStroke {
    var points: [CGPoint]
    let color: NSColor
    let strokeWidth: CGFloat
    var lastUpdated: TimeInterval
}

struct ClickRipple {
    let screenPoint: NSPoint
    let isRightClick: Bool
    let startedAt: TimeInterval
}

struct KeystrokeBadge {
    let text: String
    let startedAt: TimeInterval
}

enum AppTheme {
    static var isDarkMode: Bool {
        switch AppPreferences.shared.themeMode {
        case .dark:
            return true
        case .light:
            return false
        case .system:
            if let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") {
                return style.caseInsensitiveCompare("Dark") == .orderedSame
            }
            return NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }
    }

    static var accent: NSColor {
        isDarkMode
            ? NSColor(srgbRed: 0x00 / 255.0, green: 0xAD / 255.0, blue: 0xB5 / 255.0, alpha: 1.0)
            : NSColor(srgbRed: 0x00 / 255.0, green: 0x89 / 255.0, blue: 0x91 / 255.0, alpha: 1.0)
    }

    static var proGold: NSColor {
        isDarkMode
            ? NSColor(srgbRed: 0xF5 / 255.0, green: 0xB0 / 255.0, blue: 0x41 / 255.0, alpha: 1.0)
            : NSColor(srgbRed: 0xD4 / 255.0, green: 0x88 / 255.0, blue: 0x06 / 255.0, alpha: 1.0)
    }

    static let proGoldDark = NSColor(srgbRed: 0x1A / 255.0, green: 0x16 / 255.0, blue: 0x08 / 255.0, alpha: 1.0)

    static var plusPurple: NSColor {
        isDarkMode
            ? NSColor(srgbRed: 0xA8 / 255.0, green: 0x55 / 255.0, blue: 0xF7 / 255.0, alpha: 1.0)
            : NSColor(srgbRed: 0x8B / 255.0, green: 0x35 / 255.0, blue: 0xE8 / 255.0, alpha: 1.0)
    }

    static let plusPurpleText = NSColor.white

    static var toolbarBg: NSColor {
        isDarkMode
            ? NSColor(srgbRed: 0x1E / 255.0, green: 0x20 / 255.0, blue: 0x22 / 255.0, alpha: 0.93)
            : NSColor(srgbRed: 0xF5 / 255.0, green: 0xF6 / 255.0, blue: 0xF9 / 255.0, alpha: 0.95)
    }

    static var toolbarBorder: NSColor {
        isDarkMode ? NSColor.white.withAlphaComponent(0.14) : NSColor.black.withAlphaComponent(0.14)
    }

    static var divider: NSColor {
        isDarkMode ? NSColor.white.withAlphaComponent(0.10) : NSColor.black.withAlphaComponent(0.10)
    }

    static var iconInactive: NSColor {
        isDarkMode
            ? NSColor.white.withAlphaComponent(0.80)
            : NSColor(srgbRed: 0x1D / 255.0, green: 0x21 / 255.0, blue: 0x28 / 255.0, alpha: 0.85)
    }

    static var iconDisabled: NSColor {
        isDarkMode ? NSColor.white.withAlphaComponent(0.32) : NSColor.black.withAlphaComponent(0.28)
    }

    static var hoverFill: NSColor {
        isDarkMode ? NSColor.white.withAlphaComponent(0.09) : NSColor.black.withAlphaComponent(0.07)
    }

    static var handleCapFill: NSColor {
        isDarkMode ? NSColor.white.withAlphaComponent(0.05) : NSColor.black.withAlphaComponent(0.04)
    }

    static var handleButtonBg: NSColor {
        isDarkMode ? NSColor.white.withAlphaComponent(0.10) : NSColor.black.withAlphaComponent(0.07)
    }

    static var handleButtonHoverBg: NSColor {
        isDarkMode ? NSColor.white.withAlphaComponent(0.24) : NSColor.black.withAlphaComponent(0.16)
    }

    static var handleGrip: NSColor {
        isDarkMode ? NSColor.white.withAlphaComponent(0.45) : NSColor.black.withAlphaComponent(0.35)
    }

    static var sectionTitle: NSColor {
        isDarkMode
            ? NSColor.white.withAlphaComponent(0.92)
            : NSColor(srgbRed: 0x1C / 255.0, green: 0x20 / 255.0, blue: 0x26 / 255.0, alpha: 0.92)
    }

    static var colorTrayBg: NSColor {
        isDarkMode ? NSColor.black.withAlphaComponent(0.32) : NSColor.black.withAlphaComponent(0.07)
    }

    static var swatchBorder: NSColor {
        isDarkMode ? NSColor.white.withAlphaComponent(0.45) : NSColor.black.withAlphaComponent(0.28)
    }

    static var swatchActiveBorder: NSColor {
        isDarkMode ? NSColor.white : NSColor(srgbRed: 0x1C / 255.0, green: 0x20 / 255.0, blue: 0x26 / 255.0, alpha: 0.95)
    }

    static var hudBg: NSColor {
        isDarkMode
            ? NSColor(srgbRed: 0x18 / 255.0, green: 0x1A / 255.0, blue: 0x1E / 255.0, alpha: 0.92)
            : NSColor(srgbRed: 0xFF / 255.0, green: 0xFF / 255.0, blue: 0xFF / 255.0, alpha: 0.95)
    }

    static var hudText: NSColor {
        isDarkMode ? NSColor.white : NSColor(srgbRed: 0x1C / 255.0, green: 0x20 / 255.0, blue: 0x26 / 255.0, alpha: 1.0)
    }

    static var hudBorder: NSColor {
        isDarkMode ? NSColor.white.withAlphaComponent(0.18) : NSColor.black.withAlphaComponent(0.14)
    }

    static var tooltipBg: NSColor {
        isDarkMode
            ? NSColor(srgbRed: 0x1A / 255.0, green: 0x1C / 255.0, blue: 0x22 / 255.0, alpha: 0.97)
            : NSColor(srgbRed: 0xFD / 255.0, green: 0xFE / 255.0, blue: 0xFF / 255.0, alpha: 0.98)
    }

    static var tooltipText: NSColor {
        isDarkMode
            ? NSColor(srgbRed: 0xF4 / 255.0, green: 0xF6 / 255.0, blue: 0xFA / 255.0, alpha: 1.0)
            : NSColor(srgbRed: 0x18 / 255.0, green: 0x1B / 255.0, blue: 0x24 / 255.0, alpha: 1.0)
    }

    static var tooltipBorder: NSColor {
        isDarkMode ? NSColor.white.withAlphaComponent(0.18) : NSColor.black.withAlphaComponent(0.16)
    }

    static var redAccent: NSColor {
        isDarkMode
            ? NSColor(srgbRed: 1.0, green: 0x52 / 255.0, blue: 0x52 / 255.0, alpha: 1.0)
            : NSColor(srgbRed: 0xDC / 255.0, green: 0x26 / 255.0, blue: 0x26 / 255.0, alpha: 1.0)
    }

    static let defaultPaletteHex: [String] = [
        "#FF2E63", // Neon Red
        "#08D9D6", // Cyan
        "#FFD460", // Yellow
        "#F08A5D", // Orange
        "#B83B5E", // Purple
        "#FFFFFF", // White
        "#252A34", // Dark Grey
    ]

    static let brushSizes: [CGFloat] = [2.0, 5.0, 10.0, 15.0, 25.0]

    static func color(fromHex hex: String) -> NSColor {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let val = UInt32(cleaned, radix: 16) else { return .systemPink }
        let r = CGFloat((val >> 16) & 0xFF) / 255.0
        let g = CGFloat((val >> 8) & 0xFF) / 255.0
        let b = CGFloat(val & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    static func hexString(from color: NSColor) -> String {
        guard let c = color.usingColorSpace(.sRGB) else { return "#FF2E63" }
        let r = Int(round(c.redComponent * 255.0))
        let g = Int(round(c.greenComponent * 255.0))
        let b = Int(round(c.blueComponent * 255.0))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

final class DisplayCanvasData {
    var drawingElements: [DrawElement] = []
    var redoStack: [DrawElement] = []
    var currentDrawingElement: DrawElement? = nil
    var laserStrokes: [LaserStroke] = []
    var frozenImage: CGImage? = nil
    var magnifierSnapshot: CGImage? = nil
    var selectedElementIndex: Int? = nil
    var rulerPoints: [CGPoint] = []
    var regionSelectionRect: CGRect? = nil
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

final class AppState {
    var activeTool: DrawType = .cursor {
        didSet {
            if activeTool != .cursor && activeTool != .spotlight && activeTool != .magnifier {
                isCanvasVisible = true
            }
            if activeTool == .cursor {
                isSpotlightPinned = false
                isMagnifierPinned = false
                clearSelection()
            }
            if activeTool != .selectMove {
                clearSelection()
            }
            notifyChange()
        }
    }

    var palette: [NSColor] = []
    var activePaletteIndex: Int = 0
    var activeColor: NSColor {
        get {
            guard activePaletteIndex >= 0 && activePaletteIndex < palette.count else {
                return palette.first ?? AppTheme.color(fromHex: "#FF2E63")
            }
            return palette[activePaletteIndex]
        }
        set {
            if activePaletteIndex >= 0 && activePaletteIndex < palette.count {
                palette[activePaletteIndex] = newValue
                savePaletteToPrefs()
            }
            notifyChange()
        }
    }

    var brushSize: CGFloat = 5.0 {
        didSet { notifyChange() }
    }

    var isDashed: Bool = false {
        didSet { notifyChange() }
    }

    var isShapeFilled: Bool = false {
        didSet { notifyChange() }
    }

    var isCanvasVisible: Bool = true {
        didSet { notifyChange() }
    }

    var isColorTrayExpanded: Bool = false {
        didSet { notifyChange() }
    }

    // PRO: Whiteboard / Blackboard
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

    // PLUS: Freeze Screen
    var isScreenFrozen: Bool = false {
        didSet { notifyChange() }
    }

    // PLUS: Live Magnifier
    var magnifierCenter: CGPoint? = nil {
        didSet { notifyCanvasOnly() }
    }
    var magnifierZoom: CGFloat {
        get { AppPreferences.shared.magnifierZoom }
        set {
            AppPreferences.shared.magnifierZoom = newValue
            notifyCanvasOnly()
        }
    }
    var magnifierZoomStep: CGFloat {
        get { AppPreferences.shared.magnifierZoomStep }
        set { AppPreferences.shared.magnifierZoomStep = newValue }
    }
    var formattedMagnifierZoom: String {
        let step = magnifierZoomStep
        let decimals = (abs(step - 0.25) < 0.01) ? 2 : 1
        return String(format: "%.\(decimals)f×", magnifierZoom)
    }
    private var magnifierScrollAccumulator: CGFloat = 0.0
    private var lastMagnifierScrollTime: TimeInterval = 0.0
    private var lastDiscreteMagnifierStepTime: TimeInterval = 0.0
    var isMagnifierPinned: Bool = false {
        didSet { notifyChange() }
    }

    // PLUS: Eyedropper hover preview
    var eyedropperPoint: CGPoint? = nil {
        didSet { notifyCanvasOnly() }
    }
    var eyedropperPreviewColor: NSColor? = nil {
        didSet { notifyCanvasOnly() }
    }

    // PLUS: Presenter HUD (Halo + Click Ripples + Keystrokes)
    var isPresenterHUDEnabled: Bool = false {
        didSet {
            onPresenterHUDToggled?(isPresenterHUDEnabled)
            notifyChange()
        }
    }
    var presenterMouseScreenPoint: NSPoint = NSEvent.mouseLocation
    var presenterRipples: [ClickRipple] = []
    var presenterKeystroke: KeystrokeBadge? = nil

    // PLUS: Break Timer
    var isBreakTimerActive: Bool = false {
        didSet { notifyChange() }
    }
    var breakTimerRemaining: Int = 300 {
        didSet { notifyCanvasOnly() }
    }
    var isBreakTimerPaused: Bool = false {
        didSet { notifyCanvasOnly() }
    }
    private var breakTimerTick: Timer?

    // Per-display canvas storage (for real multi-monitor support!)
    private var canvases: [CGDirectDisplayID: DisplayCanvasData] = [:]
    var activeDisplayID: CGDirectDisplayID = 0
    var nextStepNumber: Int = 1

    // HUD transient toast
    var hudMessage: String? = nil {
        didSet { notifyCanvasOnly() }
    }
    private var hudTimer: Timer?

    var onStateChanged: (() -> Void)?
    var onCanvasNeedsRedraw: (() -> Void)?
    var onProGateBlocked: ((String) -> Void)?
    var onPlusGateBlocked: ((String) -> Void)?
    var onRequestFreezeCapture: (() -> Void)?
    var onRequestMagnifierCapture: (() -> Void)?
    var onRegionCaptured: ((CGRect, NSScreen) -> Void)?
    var onPresenterHUDToggled: ((Bool) -> Void)?
    var onMultiMonitorChanged: (() -> Void)?

    init() {
        loadPaletteFromPrefs()
        let savedIdx = AppPreferences.shared.selectedPaletteIndex
        activePaletteIndex = max(0, min(palette.count - 1, savedIdx))
    }

    func canvasData(for displayID: CGDirectDisplayID) -> DisplayCanvasData {
        if let existing = canvases[displayID] {
            return existing
        }
        let created = DisplayCanvasData()
        canvases[displayID] = created
        return created
    }

    func allCanvasData() -> [DisplayCanvasData] {
        return Array(canvases.values)
    }

    var hasAnyDrawings: Bool {
        canvases.values.contains { !$0.drawingElements.isEmpty }
    }

    // MARK: - Palette persistence

    func loadPaletteFromPrefs() {
        let hexes = AppPreferences.shared.customPaletteHex ?? AppTheme.defaultPaletteHex
        palette = hexes.map { AppTheme.color(fromHex: $0) }
        if palette.isEmpty {
            palette = AppTheme.defaultPaletteHex.map { AppTheme.color(fromHex: $0) }
        }
    }

    func savePaletteToPrefs() {
        AppPreferences.shared.customPaletteHex = palette.map { AppTheme.hexString(from: $0) }
    }

    func resetPaletteToDefaults() {
        AppPreferences.shared.customPaletteHex = nil
        loadPaletteFromPrefs()
        activePaletteIndex = 0
        AppPreferences.shared.selectedPaletteIndex = 0
        notifyChange()
        showHUD("Paleta restaurada a colores predeterminados")
    }

    func selectPaletteIndex(_ idx: Int) {
        guard idx >= 0 && idx < palette.count else { return }
        activePaletteIndex = idx
        AppPreferences.shared.selectedPaletteIndex = idx
        notifyChange()
    }

    // MARK: - Feature Gate & Mode Helpers

    var isSpotlightVisible: Bool {
        activeTool == .spotlight || isSpotlightPinned
    }

    var isSpotlightTrackingMouse: Bool {
        activeTool == .spotlight && !isSpotlightPinned
    }

    var isMagnifierVisible: Bool {
        activeTool == .magnifier || isMagnifierPinned
    }

    var isDrawingInteractive: Bool {
        switch activeTool {
        case .cursor, .spotlight, .magnifier:
            return false
        default:
            return isCanvasVisible || activeTool == .regionCapture || activeTool == .pixelRuler || activeTool == .eyedropper || activeTool == .selectMove
        }
    }

    var shouldCaptureCanvasEvents: Bool {
        isDrawingInteractive || activeTool == .spotlight || activeTool == .magnifier || isBreakTimerActive
    }

    func selectTool(_ tool: DrawType) {
        if tool.isPro && !LicenseManager.shared.canUseProFeatures {
            onProGateBlocked?("Esta herramienta requiere penScreen PRO.")
            return
        }
        if tool.isPlus && !LicenseManager.shared.canUsePlusFeatures {
            onPlusGateBlocked?("Esta herramienta requiere penScreen PLUS.")
            return
        }
        if tool == .magnifier {
            onRequestMagnifierCapture?()
            showHUD("Lupa [PLUS] — Scroll: zoom (\(formattedMagnifierZoom), paso \(formattedStepLabel)) · Clic: fijar · Esc: salir")
        } else if tool == .text {
            showHUD("Texto rápido [PLUS] — Haz clic en pantalla y escribe (Enter para confirmar)")
        } else if tool == .pixelate {
            showHUD("Censura / Pixelado [PLUS] — Arrastra sobre el área a ocultar")
        } else if tool == .selectMove {
            showHUD("Seleccionar y mover — Clic para seleccionar · Arrastra para mover · ⌫ para borrar")
        } else if tool == .curvedArrow {
            showHUD("Flecha curva [PLUS] — Arrastra para dibujar")
        } else if tool == .regionCapture {
            showHUD("Captura de región [PLUS] — Arrastra el área a capturar")
        } else if tool == .pixelRuler {
            showHUD("Regla de píxeles [PLUS] — Arrastra para medir ancho, alto y distancia")
        } else if tool == .eyedropper {
            showHUD("Cuentagotas [PLUS] — Haz clic para tomar un color y guardarlo en tu paleta")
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

    func toggleFreezeScreen() {
        guard LicenseManager.shared.canUsePlusFeatures else {
            onPlusGateBlocked?("Congelar pantalla requiere penScreen PLUS.")
            return
        }
        if isScreenFrozen {
            isScreenFrozen = false
            for data in canvases.values {
                data.frozenImage = nil
            }
            showHUD("Pantalla descongelada")
        } else {
            onRequestFreezeCapture?()
            isScreenFrozen = true
            if activeTool == .cursor {
                activeTool = .pen
            }
            showHUD("Pantalla congelada [PLUS] — Anota libremente (pulsa de nuevo para soltar)")
        }
    }

    func toggleMagnifier() {
        if activeTool == .magnifier || isMagnifierPinned {
            isMagnifierPinned = false
            for data in canvases.values { data.magnifierSnapshot = nil }
            activeTool = .cursor
            showHUD("Lupa desactivada")
        } else {
            selectTool(.magnifier)
        }
    }

    func togglePresenterHUD() {
        guard LicenseManager.shared.canUsePlusFeatures else {
            onPlusGateBlocked?("Los efectos de cursor y teclas requieren penScreen PLUS.")
            return
        }
        isPresenterHUDEnabled.toggle()
        showHUD(isPresenterHUDEnabled ? "Efectos de presentación [PLUS] activados" : "Efectos de presentación desactivados")
    }

    func toggleBreakTimer() {
        guard LicenseManager.shared.canUsePlusFeatures else {
            onPlusGateBlocked?("El temporizador de pausa requiere penScreen PLUS.")
            return
        }
        if isBreakTimerActive {
            stopBreakTimer()
            showHUD("Temporizador cerrado")
        } else {
            breakTimerRemaining = AppPreferences.shared.breakTimerMinutes * 60
            isBreakTimerPaused = false
            isBreakTimerActive = true
            breakTimerTick?.invalidate()
            breakTimerTick = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                guard let self = self, self.isBreakTimerActive, !self.isBreakTimerPaused else { return }
                if self.breakTimerRemaining > 0 {
                    self.breakTimerRemaining -= 1
                }
            }
        }
    }

    func stopBreakTimer() {
        breakTimerTick?.invalidate()
        breakTimerTick = nil
        isBreakTimerActive = false
        isBreakTimerPaused = false
    }

    func adjustBreakTimer(minutesDelta: Int) {
        breakTimerRemaining = max(10, min(180 * 60, breakTimerRemaining + minutesDelta * 60))
    }

    func toggleShapeFilled() {
        guard LicenseManager.shared.canUsePlusFeatures else {
            onPlusGateBlocked?("El relleno translúcido requiere penScreen PLUS.")
            return
        }
        isShapeFilled.toggle()
        showHUD(isShapeFilled ? "Relleno translúcido [PLUS] activo" : "Figuras sin relleno")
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
        brushSize = AppTheme.brushSizes[(idx + 1) % AppTheme.brushSizes.count]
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

    var formattedStepLabel: String {
        let step = magnifierZoomStep
        if abs(step - 0.25) < 0.01 { return "0.25×" }
        return String(format: "%.1f×", step)
    }

    func stepMagnifierZoom(direction: CGFloat) {
        guard direction != 0 else { return }
        let step = magnifierZoomStep
        let sign: CGFloat = direction > 0 ? 1.0 : -1.0
        let rawNext = magnifierZoom + sign * step
        let snapped = (rawNext / step).rounded() * step
        let clamped = max(1.5, min(6.0, snapped))
        if abs(clamped - magnifierZoom) > 0.001 {
            magnifierZoom = clamped
            showHUD("Zoom lupa: \(formattedMagnifierZoom) (paso \(formattedStepLabel))", duration: 0.9)
        }
    }

    func handleMagnifierScroll(event: NSEvent) {
        // Ignore momentum/inertia events (trackpad, Magic Mouse, Mac Mouse Fix, Mos)
        guard event.momentumPhase.isEmpty else { return }

        if event.phase == .ended || event.phase == .cancelled {
            magnifierScrollAccumulator = 0.0
            return
        }

        let now = CACurrentMediaTime()
        if event.phase == .began || (now - lastMagnifierScrollTime) > 0.25 {
            magnifierScrollAccumulator = 0.0
        }
        lastMagnifierScrollTime = now

        // Enforce a predictable cadence (~7 steps/sec max) so scroll-smoothing apps
        // (Mac Mouse Fix, Mos, SmoothScroll) or fast flicks never skip multiple zoom levels at once.
        let minStepInterval: TimeInterval = 0.14

        if event.hasPreciseScrollingDeltas {
            let dy = event.scrollingDeltaY
            guard dy != 0 else { return }

            // If we just stepped, absorb residual smoothed frames without banking them
            if (now - lastDiscreteMagnifierStepTime) < minStepInterval {
                return
            }

            if (dy > 0 && magnifierScrollAccumulator < 0) || (dy < 0 && magnifierScrollAccumulator > 0) {
                magnifierScrollAccumulator = 0.0
            }
            magnifierScrollAccumulator += dy

            let threshold: CGFloat = 36.0
            if abs(magnifierScrollAccumulator) >= threshold {
                let dir: CGFloat = magnifierScrollAccumulator > 0 ? 1.0 : -1.0
                magnifierScrollAccumulator = 0.0
                lastDiscreteMagnifierStepTime = now
                stepMagnifierZoom(direction: dir)
            }
        } else {
            let raw = (event.scrollingDeltaY != 0) ? event.scrollingDeltaY : event.deltaY
            guard raw != 0 else { return }
            guard (now - lastDiscreteMagnifierStepTime) >= minStepInterval else { return }
            lastDiscreteMagnifierStepTime = now
            stepMagnifierZoom(direction: raw > 0 ? 1.0 : -1.0)
        }
    }

    func adjustMagnifierZoom(by delta: CGFloat) {
        magnifierZoom = max(1.5, min(6.0, magnifierZoom + delta))
    }

    func commitElement(_ element: DrawElement, on displayID: CGDirectDisplayID) {
        let data = canvasData(for: displayID)
        data.redoStack.removeAll()
        data.drawingElements.append(element)
        activeDisplayID = displayID
        notifyChange()
    }

    func clearSelection() {
        for data in canvases.values {
            data.selectedElementIndex = nil
        }
    }

    func clearCanvas() {
        for data in canvases.values {
            data.drawingElements.removeAll()
            data.redoStack.removeAll()
            data.currentDrawingElement = nil
            data.laserStrokes.removeAll()
            data.selectedElementIndex = nil
            data.rulerPoints.removeAll()
            data.regionSelectionRect = nil
        }
        nextStepNumber = 1
        notifyChange()
        showHUD("Pantalla limpiada")
    }

    func undo() {
        let data = canvasData(for: activeDisplayID)
        if data.currentDrawingElement != nil {
            data.currentDrawingElement = nil
            notifyCanvasOnly()
            return
        }
        if let last = data.drawingElements.popLast() {
            data.redoStack.append(last)
            data.selectedElementIndex = nil
            if last.type == .stepStamp, let n = last.stampNumber {
                nextStepNumber = max(1, n)
            }
            notifyChange()
        }
    }

    func redo() {
        let data = canvasData(for: activeDisplayID)
        if let restored = data.redoStack.popLast() {
            data.drawingElements.append(restored)
            if restored.type == .stepStamp, let n = restored.stampNumber {
                nextStepNumber = max(nextStepNumber, n + 1)
            }
            notifyChange()
        }
    }

    func showHUD(_ message: String, duration: TimeInterval = 2.0) {
        hudTimer?.invalidate()
        hudMessage = message
        hudTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            self?.hudMessage = nil
        }
    }

    func notifyPreferencesChanged() {
        notifyChange()
    }

    func notifyChange() {
        onStateChanged?()
        onCanvasNeedsRedraw?()
    }

    func notifyCanvasOnly() {
        onCanvasNeedsRedraw?()
    }
}
