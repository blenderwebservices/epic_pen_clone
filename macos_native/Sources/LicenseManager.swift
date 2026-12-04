import Cocoa

enum LicensePlan: String {
    case free = "free"
    case subscription = "subscription"
    case lifetime = "lifetime"

    var displayName: String {
        switch self {
        case .free: return "Gratuita (Acceso anticipado PRO)"
        case .subscription: return "Suscripción PRO"
        case .lifetime: return "Compra permanente PRO"
        }
    }
}

enum LicenseValidationResult {
    case success(plan: LicensePlan, message: String)
    case failure(message: String)
}

final class LicenseManager {
    static let shared = LicenseManager()

    /// Switch to `true` in a future commercial release to gate PRO features behind an active license.
    static let enforceProGate: Bool = false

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
        guard let raw = defaults.string(forKey: Keys.licensePlan),
              let plan = LicensePlan(rawValue: raw) else {
            return .free
        }
        return plan
    }

    var activatedDate: Date? {
        defaults.object(forKey: Keys.activatedAt) as? Date
    }

    var isLicensed: Bool {
        activePlan == .subscription || activePlan == .lifetime
    }

    var canUseProFeatures: Bool {
        !LicenseManager.enforceProGate || isLicensed
    }

    var maskedKey: String {
        let key = storedKey
        guard key.count >= 8 else { return key }
        let prefix = key.prefix(9)
        let suffix = key.suffix(4)
        return "\(prefix)****-\(suffix)"
    }

    /// Validates and activates either a Subscription key (`PENS-SUB-XXXX-XXXX-XXXX`)
    /// or a Lifetime / Permanent key (`PENS-PRO-XXXX-XXXX-XXXX` / `PENS-LIFE-XXXX-XXXX-XXXX`).
    /// Designed so an online verification call (Stripe / LemonSqueezy / Paddle / custom API)
    /// can be plugged directly into this method in a future release.
    func activate(rawKey: String, preferredPlan: LicensePlan? = nil) -> LicenseValidationResult {
        let normalized = rawKey
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        guard !normalized.isEmpty else {
            return .failure(message: "Ingresa una clave de licencia válida.")
        }

        let parts = normalized.split(separator: "-").map(String.init)
        guard parts.count == 5, parts[0] == "PENS" else {
            return .failure(message: "Formato inválido. Usa PENS-SUB-XXXX-XXXX-XXXX (suscripción) o PENS-PRO-XXXX-XXXX-XXXX (permanente).")
        }

        let typeCode = parts[1]
        let detectedPlan: LicensePlan
        switch typeCode {
        case "SUB":
            detectedPlan = .subscription
        case "PRO", "LIFE":
            detectedPlan = .lifetime
        default:
            return .failure(message: "Prefijo de plan no reconocido (\(typeCode)). Usa SUB para suscripción o PRO/LIFE para compra permanente.")
        }

        if let preferred = preferredPlan, preferred != .free, preferred != detectedPlan {
            let expectedPrefix = (preferred == .subscription) ? "PENS-SUB-..." : "PENS-PRO-... o PENS-LIFE-..."
            return .failure(message: "La clave ingresada no coincide con el tipo seleccionado. Se esperaba \(expectedPrefix).")
        }

        let segments = Array(parts[2...4])
        let allowed = CharacterSet.alphanumerics
        for seg in segments {
            if seg.count != 4 || seg.unicodeScalars.contains(where: { !allowed.contains($0) }) {
                return .failure(message: "Cada bloque de la clave debe tener exactamente 4 caracteres alfanuméricos.")
            }
        }

        defaults.set(normalized, forKey: Keys.licenseKey)
        defaults.set(detectedPlan.rawValue, forKey: Keys.licensePlan)
        defaults.set(Date(), forKey: Keys.activatedAt)
        onLicenseChanged?()

        let label = (detectedPlan == .subscription) ? "Suscripción PRO" : "Compra permanente PRO"
        return .success(plan: detectedPlan, message: "\(label) activada correctamente.")
    }

    func deactivate() {
        defaults.removeObject(forKey: Keys.licenseKey)
        defaults.removeObject(forKey: Keys.licensePlan)
        defaults.removeObject(forKey: Keys.activatedAt)
        onLicenseChanged?()
    }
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
    }

    private let defaults = UserDefaults.standard

    var globalHotkeysEnabled: Bool {
        get {
            if defaults.object(forKey: Keys.globalHotkeysEnabled) == nil { return true }
            return defaults.bool(forKey: Keys.globalHotkeysEnabled)
        }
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
        get {
            if defaults.object(forKey: Keys.saveScreenshotToDesktop) == nil { return true }
            return defaults.bool(forKey: Keys.saveScreenshotToDesktop)
        }
        set { defaults.set(newValue, forKey: Keys.saveScreenshotToDesktop) }
    }

    var rememberToolbarPosition: Bool {
        get {
            if defaults.object(forKey: Keys.rememberToolbarPosition) == nil { return true }
            return defaults.bool(forKey: Keys.rememberToolbarPosition)
        }
        set { defaults.set(newValue, forKey: Keys.rememberToolbarPosition) }
    }

    var savedToolbarOrigin: NSPoint? {
        get {
            guard rememberToolbarPosition,
                  defaults.object(forKey: Keys.toolbarOriginX) != nil,
                  defaults.object(forKey: Keys.toolbarOriginY) != nil else {
                return nil
            }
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
}
