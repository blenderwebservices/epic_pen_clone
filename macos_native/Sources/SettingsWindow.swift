import Cocoa

final class SettingsWindowController: NSWindowController {
    private let state: AppState
    private let onHotkeysToggled: (Bool) -> Void

    private var tabView: NSTabView!

    // General controls
    private var hotkeysCheckbox: NSButton!
    private var dimSlider: NSSlider!
    private var dimValueLabel: NSTextField!
    private var laserSlider: NSSlider!
    private var laserValueLabel: NSTextField!
    private var saveDesktopCheckbox: NSButton!
    private var rememberPosCheckbox: NSButton!

    // Hotkeys status label
    private var hotkeysStatusLabel: NSTextField!

    // License controls
    private var planStatusTitle: NSTextField!
    private var planStatusSubtitle: NSTextField!
    private var planSegment: NSSegmentedControl!
    private var keyInputField: NSTextField!
    private var activateButton: NSButton!
    private var deactivateButton: NSButton!
    private var licenseFeedbackLabel: NSTextField!

    init(state: AppState, onHotkeysToggled: @escaping (Bool) -> Void) {
        self.state = state
        self.onHotkeysToggled = onHotkeysToggled

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 470),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "penScreen — Ajustes y Licencia PRO"
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.center()

        super.init(window: window)
        buildUI()
        refreshAllUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(selectingTab index: Int = 0) {
        refreshAllUI()
        if index >= 0 && index < tabView.numberOfTabViewItems {
            tabView.selectTabViewItem(at: index)
        }
        window?.center()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildUI() {
        guard let contentView = window?.contentView else { return }

        tabView = NSTabView(frame: contentView.bounds.insetBy(dx: 16, dy: 14))
        tabView.autoresizingMask = [.width, .height]

        let generalItem = NSTabViewItem(identifier: "general")
        generalItem.label = "General"
        generalItem.view = buildGeneralTab()

        let hotkeysItem = NSTabViewItem(identifier: "hotkeys")
        hotkeysItem.label = "Atajos Globales"
        hotkeysItem.view = buildHotkeysTab()

        let licenseItem = NSTabViewItem(identifier: "license")
        licenseItem.label = "Licencia PRO"
        licenseItem.view = buildLicenseTab()

        tabView.addTabViewItem(generalItem)
        tabView.addTabViewItem(hotkeysItem)
        tabView.addTabViewItem(licenseItem)

        contentView.addSubview(tabView)
    }

    // MARK: - Tab 1: General

    private func buildGeneralTab() -> NSView {
        let view = FlippedContainerView(frame: NSRect(x: 0, y: 0, width: 520, height: 400))
        var y: CGFloat = 18

        let header = makeLabel("Preferencias generales", size: 15, weight: .semibold)
        header.frame = NSRect(x: 20, y: y, width: 480, height: 22)
        view.addSubview(header)
        y += 32

        hotkeysCheckbox = NSButton(checkboxWithTitle: "Habilitar atajos globales del sistema (⌃⌥1–7, ⌃⌥V, ⌃⌥C, etc.)", target: self, action: #selector(toggleGlobalHotkeys))
        hotkeysCheckbox.frame = NSRect(x: 20, y: y, width: 480, height: 22)
        view.addSubview(hotkeysCheckbox)
        y += 28

        saveDesktopCheckbox = NSButton(checkboxWithTitle: "Guardar captura rápida [PRO] como PNG en el Escritorio (además de copiarla)", target: self, action: #selector(toggleSaveDesktop))
        saveDesktopCheckbox.frame = NSRect(x: 20, y: y, width: 480, height: 22)
        view.addSubview(saveDesktopCheckbox)
        y += 28

        rememberPosCheckbox = NSButton(checkboxWithTitle: "Recordar la última posición de la barra flotante al abrir penScreen", target: self, action: #selector(toggleRememberPos))
        rememberPosCheckbox.frame = NSRect(x: 20, y: y, width: 480, height: 22)
        view.addSubview(rememberPosCheckbox)
        y += 40

        // Spotlight Dim Slider
        let dimTitle = makeLabel("Intensidad de oscurecimiento del Punto de enfoque:", size: 13, weight: .medium)
        dimTitle.frame = NSRect(x: 20, y: y, width: 380, height: 20)
        view.addSubview(dimTitle)

        dimValueLabel = makeLabel("68 %", size: 13, weight: .semibold, color: AppTheme.accent)
        dimValueLabel.alignment = .right
        dimValueLabel.frame = NSRect(x: 410, y: y, width: 80, height: 20)
        view.addSubview(dimValueLabel)
        y += 24

        dimSlider = NSSlider(value: 0.68, minValue: 0.25, maxValue: 0.92, target: self, action: #selector(dimSliderChanged))
        dimSlider.frame = NSRect(x: 20, y: y, width: 470, height: 22)
        view.addSubview(dimSlider)
        y += 40

        // Laser fade slider
        let laserTitle = makeLabel("Duración del trazo del Puntero láser [PRO]:", size: 13, weight: .medium)
        laserTitle.frame = NSRect(x: 20, y: y, width: 380, height: 20)
        view.addSubview(laserTitle)

        laserValueLabel = makeLabel("2.2 s", size: 13, weight: .semibold, color: AppTheme.proGold)
        laserValueLabel.alignment = .right
        laserValueLabel.frame = NSRect(x: 410, y: y, width: 80, height: 20)
        view.addSubview(laserValueLabel)
        y += 24

        laserSlider = NSSlider(value: 2.2, minValue: 1.0, maxValue: 5.0, target: self, action: #selector(laserSliderChanged))
        laserSlider.frame = NSRect(x: 20, y: y, width: 470, height: 22)
        view.addSubview(laserSlider)
        y += 42

        let note = makeLabel(
            "Consejo: en modo Punto de enfoque puedes usar Scroll para cambiar el tamaño, Option + Scroll para ajustar la oscuridad, Clic para fijar el foco y dibujar dentro, y la tecla R o clic derecho para alternar entre círculo y rectángulo.",
            size: 11.5,
            weight: .regular,
            color: .secondaryLabelColor,
            multiline: true
        )
        note.frame = NSRect(x: 20, y: y, width: 470, height: 64)
        view.addSubview(note)

        return view
    }

    // MARK: - Tab 2: Global Shortcuts

    private func buildHotkeysTab() -> NSView {
        let view = FlippedContainerView(frame: NSRect(x: 0, y: 0, width: 520, height: 400))

        let header = makeLabel("Atajos globales (funciones básicas)", size: 15, weight: .semibold)
        header.frame = NSRect(x: 20, y: 14, width: 340, height: 22)
        view.addSubview(header)

        hotkeysStatusLabel = makeLabel("Activos", size: 12, weight: .bold, color: .systemGreen)
        hotkeysStatusLabel.alignment = .right
        hotkeysStatusLabel.frame = NSRect(x: 370, y: 16, width: 120, height: 18)
        view.addSubview(hotkeysStatusLabel)

        let subtitle = makeLabel("Funcionan desde cualquier aplicación (Zoom, Meet, navegador, Keynote, VS Code):", size: 11.5, weight: .regular, color: .secondaryLabelColor)
        subtitle.frame = NSRect(x: 20, y: 38, width: 470, height: 18)
        view.addSubview(subtitle)

        let scroll = NSScrollView(frame: NSRect(x: 20, y: 62, width: 474, height: 268))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.drawsBackground = true

        let rowH: CGFloat = 24
        let listH = CGFloat(GlobalHotKeyAction.allCases.count) * rowH + 10
        let docView = FlippedContainerView(frame: NSRect(x: 0, y: 0, width: 454, height: max(264, listH)))

        for (index, action) in GlobalHotKeyAction.allCases.enumerated() {
            let y = 5 + CGFloat(index) * rowH
            let nameLabel = makeLabel(action.title, size: 12.5, weight: .regular)
            nameLabel.frame = NSRect(x: 12, y: y + 2, width: 320, height: 18)
            docView.addSubview(nameLabel)

            let keyLabel = makeLabel(action.shortcutDisplay, size: 12.5, weight: .semibold, color: AppTheme.accent)
            keyLabel.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .semibold)
            keyLabel.alignment = .right
            keyLabel.frame = NSRect(x: 340, y: y + 2, width: 100, height: 18)
            docView.addSubview(keyLabel)
        }
        scroll.documentView = docView
        view.addSubview(scroll)

        let tip = makeLabel("Modificadores en pantalla: Esc = volver a cursor · Shift = líneas a 45° / cuadrados exactos · ⌘Z / ⇧⌘Z = Deshacer / Rehacer", size: 11, weight: .regular, color: .secondaryLabelColor, multiline: true)
        tip.frame = NSRect(x: 20, y: 340, width: 474, height: 34)
        view.addSubview(tip)

        return view
    }

    // MARK: - Tab 3: PRO License

    private func buildLicenseTab() -> NSView {
        let view = FlippedContainerView(frame: NSRect(x: 0, y: 0, width: 520, height: 400))
        var y: CGFloat = 14

        // Status Card
        let card = NSBox(frame: NSRect(x: 20, y: y, width: 474, height: 76))
        card.boxType = .custom
        card.cornerRadius = 10
        card.borderWidth = 1.2
        card.borderColor = AppTheme.proGold.withAlphaComponent(0.55)
        card.fillColor = AppTheme.proGold.withAlphaComponent(0.08)

        let cardContent = FlippedContainerView(frame: card.bounds)
        planStatusTitle = makeLabel("Acceso anticipado PRO activo", size: 14, weight: .bold, color: AppTheme.proGold)
        planStatusTitle.frame = NSRect(x: 14, y: 12, width: 446, height: 20)
        cardContent.addSubview(planStatusTitle)

        planStatusSubtitle = makeLabel("", size: 11.5, weight: .regular, color: .secondaryLabelColor, multiline: true)
        planStatusSubtitle.frame = NSRect(x: 14, y: 34, width: 446, height: 34)
        cardContent.addSubview(planStatusSubtitle)
        card.contentView = cardContent
        view.addSubview(card)
        y += 90

        // Plan selector
        let typeLabel = makeLabel("Tipo de licencia a registrar:", size: 12.5, weight: .medium)
        typeLabel.frame = NSRect(x: 20, y: y, width: 200, height: 20)
        view.addSubview(typeLabel)

        planSegment = NSSegmentedControl(labels: ["Suscripción", "Compra permanente"], trackingMode: .selectOne, target: self, action: #selector(planSegmentChanged))
        planSegment.selectedSegment = 1
        planSegment.frame = NSRect(x: 224, y: y - 3, width: 270, height: 26)
        view.addSubview(planSegment)
        y += 34

        // Key input
        let keyLabel = makeLabel("Clave de licencia:", size: 12.5, weight: .medium)
        keyLabel.frame = NSRect(x: 20, y: y, width: 474, height: 18)
        view.addSubview(keyLabel)
        y += 22

        keyInputField = NSTextField(frame: NSRect(x: 20, y: y, width: 474, height: 26))
        keyInputField.placeholderString = "PENS-PRO-XXXX-XXXX-XXXX"
        keyInputField.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .medium)
        view.addSubview(keyInputField)
        y += 34

        activateButton = NSButton(title: "Activar licencia", target: self, action: #selector(activateLicenseClicked))
        activateButton.bezelStyle = .rounded
        activateButton.keyEquivalent = "\r"
        activateButton.frame = NSRect(x: 20, y: y, width: 150, height: 28)
        view.addSubview(activateButton)

        deactivateButton = NSButton(title: "Quitar licencia", target: self, action: #selector(deactivateLicenseClicked))
        deactivateButton.bezelStyle = .rounded
        deactivateButton.frame = NSRect(x: 180, y: y, width: 130, height: 28)
        view.addSubview(deactivateButton)
        y += 34

        licenseFeedbackLabel = makeLabel("", size: 11.5, weight: .medium, multiline: true)
        licenseFeedbackLabel.frame = NSRect(x: 20, y: y, width: 474, height: 32)
        view.addSubview(licenseFeedbackLabel)
        y += 38

        // Included PRO features summary
        let proListTitle = makeLabel("Funciones incluidas en penScreen PRO:", size: 12.5, weight: .semibold)
        proListTitle.frame = NSRect(x: 20, y: y, width: 474, height: 18)
        view.addSubview(proListTitle)
        y += 22

        let proSummary = makeLabel(
            "• Flechas vectoriales (con Shift a 45°) y Resaltador translúcido\n• Puntero láser con tinta efímera que se desvanece automáticamente\n• Sellos numerados consecutivos (① ② ③) y Pizarra instantánea (oscura/blanca)\n• Captura rápida de pantalla con anotaciones (portapapeles + Escritorio)\n• Punto de enfoque Pro fijable para dibujar dentro del área iluminada",
            size: 11.5,
            weight: .regular,
            color: .secondaryLabelColor,
            multiline: true
        )
        proSummary.frame = NSRect(x: 20, y: y, width: 474, height: 92)
        view.addSubview(proSummary)

        return view
    }

    // MARK: - Actions & Refresh

    private func refreshAllUI() {
        let prefs = AppPreferences.shared
        hotkeysCheckbox.state = prefs.globalHotkeysEnabled ? .on : .off
        saveDesktopCheckbox.state = prefs.saveScreenshotToDesktop ? .on : .off
        rememberPosCheckbox.state = prefs.rememberToolbarPosition ? .on : .off

        dimSlider.doubleValue = Double(prefs.spotlightDimAlpha)
        dimValueLabel.stringValue = "\(Int(round(prefs.spotlightDimAlpha * 100))) %"

        laserSlider.doubleValue = prefs.laserFadeDuration
        laserValueLabel.stringValue = String(format: "%.1f s", prefs.laserFadeDuration)

        let hkActive = prefs.globalHotkeysEnabled && GlobalHotKeyManager.shared.isRegistered
        hotkeysStatusLabel.stringValue = hkActive ? "● Activos" : "○ Desactivados"
        hotkeysStatusLabel.textColor = hkActive ? .systemGreen : .secondaryLabelColor

        let license = LicenseManager.shared
        if license.isLicensed {
            planStatusTitle.stringValue = "★ \(license.activePlan.displayName) — Activa"
            planStatusTitle.textColor = .systemGreen
            let fmt = DateFormatter()
            fmt.dateStyle = .medium
            let dateText = license.activatedDate.map { " · Activada el \(fmt.string(from: $0))" } ?? ""
            planStatusSubtitle.stringValue = "Clave registrada: \(license.maskedKey)\(dateText)"
            deactivateButton.isEnabled = true
        } else {
            planStatusTitle.stringValue = "PRO — Acceso anticipado habilitado"
            planStatusTitle.textColor = AppTheme.proGold
            planStatusSubtitle.stringValue = "Todas las herramientas PRO están desbloqueadas en esta versión. En versiones posteriores requerirán suscripción o compra permanente."
            deactivateButton.isEnabled = false
        }
        updateKeyPlaceholder()
    }

    private func updateKeyPlaceholder() {
        keyInputField.placeholderString = (planSegment.selectedSegment == 0)
            ? "PENS-SUB-XXXX-XXXX-XXXX"
            : "PENS-PRO-XXXX-XXXX-XXXX"
    }

    @objc private func toggleGlobalHotkeys() {
        let enabled = (hotkeysCheckbox.state == .on)
        AppPreferences.shared.globalHotkeysEnabled = enabled
        onHotkeysToggled(enabled)
        refreshAllUI()
    }

    @objc private func toggleSaveDesktop() {
        AppPreferences.shared.saveScreenshotToDesktop = (saveDesktopCheckbox.state == .on)
    }

    @objc private func toggleRememberPos() {
        AppPreferences.shared.rememberToolbarPosition = (rememberPosCheckbox.state == .on)
    }

    @objc private func dimSliderChanged() {
        let val = CGFloat(dimSlider.doubleValue)
        state.spotlightDimAlpha = val
        dimValueLabel.stringValue = "\(Int(round(val * 100))) %"
    }

    @objc private func laserSliderChanged() {
        let val = laserSlider.doubleValue
        AppPreferences.shared.laserFadeDuration = val
        laserValueLabel.stringValue = String(format: "%.1f s", val)
    }

    @objc private func planSegmentChanged() {
        updateKeyPlaceholder()
        licenseFeedbackLabel.stringValue = ""
    }

    @objc private func activateLicenseClicked() {
        let preferred: LicensePlan = (planSegment.selectedSegment == 0) ? .subscription : .lifetime
        let result = LicenseManager.shared.activate(rawKey: keyInputField.stringValue, preferredPlan: preferred)
        switch result {
        case .success(_, let msg):
            licenseFeedbackLabel.stringValue = "✓ \(msg)"
            licenseFeedbackLabel.textColor = .systemGreen
            keyInputField.stringValue = ""
            refreshAllUI()
        case .failure(let msg):
            licenseFeedbackLabel.stringValue = "✕ \(msg)"
            licenseFeedbackLabel.textColor = .systemRed
        }
    }

    @objc private func deactivateLicenseClicked() {
        LicenseManager.shared.deactivate()
        licenseFeedbackLabel.stringValue = "Licencia eliminada de este equipo."
        licenseFeedbackLabel.textColor = .secondaryLabelColor
        refreshAllUI()
    }

    private func makeLabel(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor = .labelColor, multiline: Bool = false) -> NSTextField {
        let lbl = NSTextField(labelWithString: text)
        lbl.font = NSFont.systemFont(ofSize: size, weight: weight)
        lbl.textColor = color
        lbl.isEditable = false
        lbl.isBezeled = false
        lbl.drawsBackground = false
        if multiline {
            lbl.usesSingleLineMode = false
            lbl.cell?.wraps = true
            lbl.cell?.isScrollable = false
            lbl.lineBreakMode = .byWordWrapping
            lbl.maximumNumberOfLines = 0
        }
        return lbl
    }
}

final class FlippedContainerView: NSView {
    override var isFlipped: Bool { return true }
}
