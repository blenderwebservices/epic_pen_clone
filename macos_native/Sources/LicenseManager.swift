import Cocoa

enum AppThemeMode: String, CaseIterable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var displayName: String {
        switch self {
        case .system: return "Sistema"
        case .light: return "Claro"
        case .dark: return "Oscuro"
        }
    }
}

enum LicensePlan: String, CaseIterable {
    case free = "free"
    case proSubscription = "pro_subscription"
    case proLifetime = "pro_lifetime"
    case plusSubscription = "plus_subscription"
    case plusLifetime = "plus_lifetime"

    var displayName: String {
        switch self {
        case .free: return "Gratuita (Acceso anticipado PRO + PLUS)"
        case .proSubscription: return "PRO — Suscripción"
        case .proLifetime: return "PRO — Compra permanente"
        case .plusSubscription: return "PLUS — Suscripción"
        case .plusLifetime: return "PLUS — Compra permanente"
        }
    }

    var includesPro: Bool {
        self != .free
    }

    var includesPlus: Bool {
        self == .plusSubscription || self == .plusLifetime
    }

    var expectedPrefix: String {
        switch self {
        case .free: return ""
        case .proSubscription: return "PENS-SUB-XXXX-XXXX-XXXX"
        case .proLifetime: return "PENS-PRO-XXXX-XXXX-XXXX"
        case .plusSubscription: return "PENS-PSUB-XXXX-XXXX-XXXX"
        case .plusLifetime: return "PENS-PLUS-XXXX-XXXX-XXXX"
        }
    }
}

enum LicenseValidationResult {
    case success(plan: LicensePlan, message: String)
    case failure(message: String)
}

final class LicenseManager {
    static let shared = LicenseManager()

    /// Switch to `true` in a future freemium release to gate PRO / PLUS features behind active licenses.
    static let enforceProGate: Bool = false
    static let enforcePlusGate: Bool = false

    private enum Keys {
        static let licenseKey = "penScreen.license.key"
        static let licensePlan = "penScreen.license.plan"
        static let activatedAt = "penScreen.license.activatedAt"
    }

    private let defaults = UserDefaults.standard
    var onLicenseChanged: (() -> Void)?

    var storedKey: String {
        defaults.string(forKey: Keys.licenseKey) ?? ""
    }

    var activePlan: LicensePlan {
        guard let raw = defaults.string(forKey: Keys.licensePlan) else { return .free }
        // Backward compatibility with previous version keys ("subscription" / "lifetime")
        if raw == "subscription" { return .proSubscription }
        if raw == "lifetime" { return .proLifetime }
        return LicensePlan(rawValue: raw) ?? .free
    }

    var activatedDate: Date? {
        defaults.object(forKey: Keys.activatedAt) as? Date
    }

    var isLicensed: Bool {
        activePlan != .free
    }

    var canUseProFeatures: Bool {
        !LicenseManager.enforceProGate || activePlan.includesPro
    }

    var canUsePlusFeatures: Bool {
        !LicenseManager.enforcePlusGate || activePlan.includesPlus
    }

    var maskedKey: String {
        let key = storedKey
        guard key.count >= 8 else { return key }
        return "\(key.prefix(9))****-\(key.suffix(4))"
    }

    /// Validates PRO (`PENS-SUB-...`, `PENS-PRO-...`, `PENS-LIFE-...`) and
    /// PLUS (`PENS-PSUB-...`, `PENS-PLUS-...`) keys.
    func activate(rawKey: String, preferredPlan: LicensePlan? = nil) -> LicenseValidationResult {
        let normalized = rawKey
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        guard !normalized.isEmpty else {
            return .failure(message: "Ingresa una clave de licencia válida.")
        }

        let parts = normalized.split(separator: "-").map(String.init)
        guard parts.count == 5, parts[0] == "PENS" else {
            return .failure(message: "Formato inválido. Ejemplo PRO: PENS-PRO-XXXX-XXXX-XXXX · Ejemplo PLUS: PENS-PLUS-XXXX-XXXX-XXXX.")
        }

        let typeCode = parts[1]
        let detectedPlan: LicensePlan
        switch typeCode {
        case "SUB":
            detectedPlan = .proSubscription
        case "PRO", "LIFE":
            detectedPlan = .proLifetime
        case "PSUB":
            detectedPlan = .plusSubscription
        case "PLUS":
            detectedPlan = .plusLifetime
        default:
            return .failure(message: "Prefijo no reconocido (\(typeCode)). Usa SUB / PRO / LIFE (PRO) o PSUB / PLUS (PLUS).")
        }

        if let preferred = preferredPlan, preferred != .free, preferred != detectedPlan {
            return .failure(message: "La clave no coincide con el plan elegido. Se esperaba \(preferred.expectedPrefix).")
        }

        let allowed = CharacterSet.alphanumerics
        for seg in parts[2...4] {
            if seg.count != 4 || seg.unicodeScalars.contains(where: { !allowed.contains($0) }) {
                return .failure(message: "Cada bloque debe tener exactamente 4 caracteres alfanuméricos.")
            }
        }

        defaults.set(normalized, forKey: Keys.licenseKey)
        defaults.set(detectedPlan.rawValue, forKey: Keys.licensePlan)
        defaults.set(Date(), forKey: Keys.activatedAt)
        onLicenseChanged?()

        return .success(plan: detectedPlan, message: "\(detectedPlan.displayName) activada correctamente.")
    }

    func deactivate() {
        defaults.removeObject(forKey: Keys.licenseKey)
        defaults.removeObject(forKey: Keys.licensePlan)
        defaults.removeObject(forKey: Keys.activatedAt)
        onLicenseChanged?()
    }
}

struct StoredHotKey: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
}

final class AppPreferences {
    static let shared = AppPreferences()

    private enum Keys {
        static let globalHotkeysEnabled = "penScreen.prefs.globalHotkeysEnabled"
        static let spotlightDimAlpha = "penScreen.prefs.spotlightDimAlpha"
        static let laserFadeDuration = "penScreen.prefs.laserFadeDuration"
        static let saveScreenshotToDesktop = "penScreen.prefs.saveScreenshotToDesktop"
        static let rememberToolbarPosition = "penScreen.prefs.rememberToolbarPosition"
        static let toolbarOriginX = "penScreen.prefs.toolbarOriginX"
        static let toolbarOriginY = "penScreen.prefs.toolbarOriginY"

        // Plus preferences
        static let launchAtLogin = "penScreen.prefs.launchAtLogin"
        static let launchMinimized = "penScreen.prefs.launchMinimized"
        static let multiMonitorEnabled = "penScreen.prefs.multiMonitorEnabled"
        static let presenterCursorHalo = "penScreen.prefs.presenterCursorHalo"
        static let presenterClickRipples = "penScreen.prefs.presenterClickRipples"
        static let presenterKeystrokeHUD = "penScreen.prefs.presenterKeystrokeHUD"
        static let breakTimerMinutes = "penScreen.prefs.breakTimerMinutes"
        static let breakTimerTitle = "penScreen.prefs.breakTimerTitle"
        static let magnifierZoom = "penScreen.prefs.magnifierZoom"
        static let magnifierZoomStep = "penScreen.prefs.magnifierZoomStep"
        static let magnifierRadius = "penScreen.prefs.magnifierRadius"
        static let textFontSize = "penScreen.prefs.textFontSize"
        static let pixelateBlockSize = "penScreen.prefs.pixelateBlockSize"
        static let shapeFillOpacity = "penScreen.prefs.shapeFillOpacity"
        static let customPaletteHex = "penScreen.prefs.customPaletteHex"
        static let selectedPaletteIndex = "penScreen.prefs.selectedPaletteIndex"
        static let themeMode = "penScreen.prefs.themeMode"
        static let customHotKeys = "penScreen.prefs.customHotKeys"
    }

    private let defaults = UserDefaults.standard

    var globalHotkeysEnabled: Bool {
        get { defaults.object(forKey: Keys.globalHotkeysEnabled) == nil ? true : defaults.bool(forKey: Keys.globalHotkeysEnabled) }
        set { defaults.set(newValue, forKey: Keys.globalHotkeysEnabled) }
    }

    var spotlightDimAlpha: CGFloat {
        get {
            let val = defaults.double(forKey: Keys.spotlightDimAlpha)
            return val > 0.1 ? CGFloat(min(0.92, max(0.25, val))) : 0.68
        }
        set { defaults.set(Double(min(0.92, max(0.25, newValue))), forKey: Keys.spotlightDimAlpha) }
    }

    var laserFadeDuration: TimeInterval {
        get {
            let val = defaults.double(forKey: Keys.laserFadeDuration)
            return val >= 0.8 ? min(6.0, val) : 2.2
        }
        set { defaults.set(min(6.0, max(0.8, newValue)), forKey: Keys.laserFadeDuration) }
    }

    var saveScreenshotToDesktop: Bool {
        get { defaults.object(forKey: Keys.saveScreenshotToDesktop) == nil ? true : defaults.bool(forKey: Keys.saveScreenshotToDesktop) }
        set { defaults.set(newValue, forKey: Keys.saveScreenshotToDesktop) }
    }

    var rememberToolbarPosition: Bool {
        get { defaults.object(forKey: Keys.rememberToolbarPosition) == nil ? true : defaults.bool(forKey: Keys.rememberToolbarPosition) }
        set { defaults.set(newValue, forKey: Keys.rememberToolbarPosition) }
    }

    var savedToolbarOrigin: NSPoint? {
        get {
            guard rememberToolbarPosition,
                  defaults.object(forKey: Keys.toolbarOriginX) != nil,
                  defaults.object(forKey: Keys.toolbarOriginY) != nil else { return nil }
            return NSPoint(
                x: defaults.double(forKey: Keys.toolbarOriginX),
                y: defaults.double(forKey: Keys.toolbarOriginY)
            )
        }
        set {
            guard let pt = newValue else {
                defaults.removeObject(forKey: Keys.toolbarOriginX)
                defaults.removeObject(forKey: Keys.toolbarOriginY)
                return
            }
            defaults.set(Double(pt.x), forKey: Keys.toolbarOriginX)
            defaults.set(Double(pt.y), forKey: Keys.toolbarOriginY)
        }
    }

    // MARK: - Plus Preferences

    var launchAtLogin: Bool {
        get { defaults.bool(forKey: Keys.launchAtLogin) }
        set {
            defaults.set(newValue, forKey: Keys.launchAtLogin)
            applyLaunchAtLoginAgent(enabled: newValue)
        }
    }

    var launchMinimized: Bool {
        get { defaults.bool(forKey: Keys.launchMinimized) }
        set {
            defaults.set(newValue, forKey: Keys.launchMinimized)
            if launchAtLogin {
                applyLaunchAtLoginAgent(enabled: true)
            }
        }
    }

    var multiMonitorEnabled: Bool {
        get { defaults.object(forKey: Keys.multiMonitorEnabled) == nil ? true : defaults.bool(forKey: Keys.multiMonitorEnabled) }
        set { defaults.set(newValue, forKey: Keys.multiMonitorEnabled) }
    }

    var presenterCursorHalo: Bool {
        get { defaults.object(forKey: Keys.presenterCursorHalo) == nil ? true : defaults.bool(forKey: Keys.presenterCursorHalo) }
        set { defaults.set(newValue, forKey: Keys.presenterCursorHalo) }
    }

    var presenterClickRipples: Bool {
        get { defaults.object(forKey: Keys.presenterClickRipples) == nil ? true : defaults.bool(forKey: Keys.presenterClickRipples) }
        set { defaults.set(newValue, forKey: Keys.presenterClickRipples) }
    }

    var presenterKeystrokeHUD: Bool {
        get { defaults.object(forKey: Keys.presenterKeystrokeHUD) == nil ? true : defaults.bool(forKey: Keys.presenterKeystrokeHUD) }
        set { defaults.set(newValue, forKey: Keys.presenterKeystrokeHUD) }
    }

    var breakTimerMinutes: Int {
        get {
            let v = defaults.integer(forKey: Keys.breakTimerMinutes)
            return v > 0 ? min(120, max(1, v)) : 5
        }
        set { defaults.set(min(120, max(1, newValue)), forKey: Keys.breakTimerMinutes) }
    }

    var breakTimerTitle: String {
        get {
            let s = defaults.string(forKey: Keys.breakTimerTitle) ?? ""
            return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Volvemos en" : s
        }
        set { defaults.set(newValue, forKey: Keys.breakTimerTitle) }
    }

    var magnifierZoom: CGFloat {
        get {
            let v = defaults.double(forKey: Keys.magnifierZoom)
            return v >= 1.5 ? CGFloat(min(6.0, v)) : 2.5
        }
        set { defaults.set(Double(min(6.0, max(1.5, newValue))), forKey: Keys.magnifierZoom) }
    }

    var magnifierZoomStep: CGFloat {
        get {
            let v = defaults.double(forKey: Keys.magnifierZoomStep)
            return v >= 0.05 ? CGFloat(min(2.0, v)) : 0.25
        }
        set { defaults.set(Double(min(2.0, max(0.05, newValue))), forKey: Keys.magnifierZoomStep) }
    }

    var magnifierRadius: CGFloat {
        get {
            let v = defaults.double(forKey: Keys.magnifierRadius)
            return v >= 70.0 ? CGFloat(min(260.0, v)) : 130.0
        }
        set { defaults.set(Double(min(260.0, max(70.0, newValue))), forKey: Keys.magnifierRadius) }
    }

    var textFontSize: CGFloat {
        get {
            let v = defaults.double(forKey: Keys.textFontSize)
            return v >= 12.0 ? CGFloat(min(56.0, v)) : 22.0
        }
        set { defaults.set(Double(min(56.0, max(12.0, newValue))), forKey: Keys.textFontSize) }
    }

    var pixelateBlockSize: Int {
        get {
            let v = defaults.integer(forKey: Keys.pixelateBlockSize)
            return v >= 6 ? min(32, v) : 14
        }
        set { defaults.set(min(32, max(6, newValue)), forKey: Keys.pixelateBlockSize) }
    }

    var shapeFillOpacity: CGFloat {
        get {
            if defaults.object(forKey: Keys.shapeFillOpacity) == nil { return 0.22 }
            return CGFloat(min(0.75, max(0.05, defaults.double(forKey: Keys.shapeFillOpacity))))
        }
        set { defaults.set(Double(min(0.75, max(0.05, newValue))), forKey: Keys.shapeFillOpacity) }
    }

    var customPaletteHex: [String]? {
        get { defaults.stringArray(forKey: Keys.customPaletteHex) }
        set {
            if let arr = newValue {
                defaults.set(arr, forKey: Keys.customPaletteHex)
            } else {
                defaults.removeObject(forKey: Keys.customPaletteHex)
            }
        }
    }

    var selectedPaletteIndex: Int {
        get { defaults.integer(forKey: Keys.selectedPaletteIndex) }
        set { defaults.set(newValue, forKey: Keys.selectedPaletteIndex) }
    }

    var themeMode: AppThemeMode {
        get {
            guard let raw = defaults.string(forKey: Keys.themeMode),
                  let mode = AppThemeMode(rawValue: raw) else {
                return .system
            }
            return mode
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.themeMode) }
    }

    func customHotKey(for actionID: UInt32) -> StoredHotKey? {
        guard let data = defaults.data(forKey: Keys.customHotKeys),
              let dict = try? JSONDecoder().decode([String: StoredHotKey].self, from: data) else {
            return nil
        }
        return dict["\(actionID)"]
    }

    func setCustomHotKey(_ hk: StoredHotKey, for actionID: UInt32) {
        var dict: [String: StoredHotKey] = [:]
        if let data = defaults.data(forKey: Keys.customHotKeys),
           let existing = try? JSONDecoder().decode([String: StoredHotKey].self, from: data) {
            dict = existing
        }
        dict["\(actionID)"] = hk
        if let encoded = try? JSONEncoder().encode(dict) {
            defaults.set(encoded, forKey: Keys.customHotKeys)
        }
    }

    func resetCustomHotKeys() {
        defaults.removeObject(forKey: Keys.customHotKeys)
    }

    // MARK: - LaunchAgent management (macOS 12–15 compatible, zero sandbox dependency)

    private var launchAgentURL: URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        return dir.appendingPathComponent("com.example.penScreen.plist")
    }

    private func applyLaunchAtLoginAgent(enabled: Bool) {
        let fm = FileManager.default
        if !enabled {
            try? fm.removeItem(at: launchAgentURL)
            return
        }

        let execPath = Bundle.main.executablePath ?? ProcessInfo.processInfo.arguments.first ?? "/Applications/penScreen.app/Contents/MacOS/penScreen"
        var args = [execPath]
        if launchMinimized {
            args.append("--minimized")
        }

        let plist: [String: Any] = [
            "Label": "com.example.penScreen",
            "ProgramArguments": args,
            "RunAtLoad": true,
            "KeepAlive": false,
        ]

        let parent = launchAgentURL.deletingLastPathComponent()
        try? fm.createDirectory(at: parent, withIntermediateDirectories: true)
        if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
            try? data.write(to: launchAgentURL)
        }
    }
}
