import Cocoa

final class SettingsWindowController: NSWindowController {
    private let state: AppState
    private let onHotkeysUpdated: (Bool) -> Void
    private let onMultiMonitorChanged: () -> Void
    private let onThemeChanged: () -> Void

    private var tabView: NSTabView!

    // Tab 1: General
    private var themeSegment: NSSegmentedControl!
    private var hotkeysCheckbox: NSButton!
    private var launchAtLoginCheckbox: NSButton!
    private var launchMinimizedCheckbox: NSButton!
    private var multiMonitorCheckbox: NSButton!
    private var saveDesktopCheckbox: NSButton!
    private var rememberPosCheckbox: NSButton!
    private var dimSlider: NSSlider!
    private var dimValueLabel: NSTextField!
    private var laserSlider: NSSlider!
    private var laserValueLabel: NSTextField!

    // Tab 2: Plus
    private var haloCheckbox: NSButton!
    private var ripplesCheckbox: NSButton!
    private var keystrokeCheckbox: NSButton!
    private var timerMinsSlider: NSSlider!
    private var timerMinsLabel: NSTextField!
    private var timerTitleField: NSTextField!
    private var magZoomSlider: NSSlider!
    private var magZoomLabel: NSTextField!
    private var magZoomStepSegment: NSSegmentedControl!
    private var textFontSlider: NSSlider!
    private var textFontLabel: NSTextField!
    private var pixelBlockSlider: NSSlider!
    private var pixelBlockLabel: NSTextField!
    private var fillOpacitySlider: NSSlider!
    private var fillOpacityLabel: NSTextField!

    // Tab 3: Hotkeys + Recorder
    private var hotkeysStatusLabel: NSTextField!
    private var shortcutButtons: [GlobalHotKeyAction: ShortcutRecorderButton] = [:]

    // Tab 4: License (PRO & PLUS)
    private var planStatusTitle: NSTextField!
    private var planStatusSubtitle: NSTextField!
    private var planPopup: NSPopUpButton!
    private var keyInputField: NSTextField!
    private var activateButton: NSButton!
    private var deactivateButton: NSButton!
    private var licenseFeedbackLabel: NSTextField!

    private let selectablePlans: [LicensePlan] = [.proSubscription, .proLifetime, .plusSubscription, .plusLifetime]
    private let magnifierStepOptions: [CGFloat] = [0.1, 0.25, 0.5, 1.0]

    init(state: AppState, onHotkeysUpdated: @escaping (Bool) -> Void, onMultiMonitorChanged: @escaping () -> Void, onThemeChanged: @escaping () -> Void) {
        self.state = state
        self.onHotkeysUpdated = onHotkeysUpdated
        self.onMultiMonitorChanged = onMultiMonitorChanged
        self.onThemeChanged = onThemeChanged

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 590, height: 550),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "penScreen — Ajustes, Plus y Licencias"
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 1)
        window.center()

        super.init(window: window)
        buildUI()
        refreshAllUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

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

    func refreshIfOpen() {
        if window?.isVisible == true {
            refreshAllUI()
        }
    }

    private func buildUI() {
        guard let contentView = window?.contentView else { return }

        tabView = NSTabView(frame: contentView.bounds.insetBy(dx: 16, dy: 14))
        tabView.autoresizingMask = [.width, .height]

        let generalItem = NSTabViewItem(identifier: "general")
        generalItem.label = "General"
        generalItem.view = buildGeneralTab()

        let plusItem = NSTabViewItem(identifier: "plus")
        plusItem.label = "Ajustes Plus"
        plusItem.view = buildPlusTab()

        let hotkeysItem = NSTabViewItem(identifier: "hotkeys")
        hotkeysItem.label = "Atajos Globales"
        hotkeysItem.view = buildHotkeysTab()

        let licenseItem = NSTabViewItem(identifier: "license")
        licenseItem.label = "Licencia PRO / PLUS"
        licenseItem.view = buildLicenseTab()

        tabView.addTabViewItem(generalItem)
        tabView.addTabViewItem(plusItem)
        tabView.addTabViewItem(hotkeysItem)
        tabView.addTabViewItem(licenseItem)

        contentView.addSubview(tabView)
    }

    // MARK: - Tab 1: General

    private func buildGeneralTab() -> NSView {
        let view = FlippedContainerView(frame: NSRect(x: 0, y: 0, width: 550, height: 450))
        var y: CGFloat = 14

        let header = makeLabel("Preferencias generales y sistema", size: 15, weight: .semibold)
        header.frame = NSRect(x: 20, y: y, width: 500, height: 22)
        view.addSubview(header)
        y += 30

        let themeLbl = makeLabel("Apariencia (Tema):", size: 12.5, weight: .medium)
        themeLbl.frame = NSRect(x: 20, y: y + 3, width: 150, height: 18)
        view.addSubview(themeLbl)

        themeSegment = NSSegmentedControl(labels: ["Sistema", "Claro", "Oscuro"], trackingMode: .selectOne, target: self, action: #selector(themeSegmentChanged))
        themeSegment.frame = NSRect(x: 180, y: y, width: 340, height: 24)
        view.addSubview(themeSegment)
        y += 34

        hotkeysCheckbox = NSButton(checkboxWithTitle: "Habilitar atajos globales del sistema (personalizables en Atajos Globales)", target: self, action: #selector(toggleGlobalHotkeys))
        hotkeysCheckbox.frame = NSRect(x: 20, y: y, width: 510, height: 22)
        view.addSubview(hotkeysCheckbox)
        y += 26

        launchAtLoginCheckbox = NSButton(checkboxWithTitle: "Iniciar penScreen automáticamente al encender macOS [PLUS]", target: self, action: #selector(toggleLaunchAtLogin))
        launchAtLoginCheckbox.frame = NSRect(x: 20, y: y, width: 510, height: 22)
        view.addSubview(launchAtLoginCheckbox)
        y += 24

        launchMinimizedCheckbox = NSButton(checkboxWithTitle: "Al iniciar con macOS, abrir minimizada en la barra superior derecha", target: self, action: #selector(toggleLaunchMinimized))
        launchMinimizedCheckbox.frame = NSRect(x: 42, y: y, width: 488, height: 22)
        view.addSubview(launchMinimizedCheckbox)
        y += 28

        multiMonitorCheckbox = NSButton(checkboxWithTitle: "Multi-monitor simultáneo: lienzo independiente en cada pantalla [PLUS]", target: self, action: #selector(toggleMultiMonitor))
        multiMonitorCheckbox.frame = NSRect(x: 20, y: y, width: 510, height: 22)
        view.addSubview(multiMonitorCheckbox)
        y += 26

        saveDesktopCheckbox = NSButton(checkboxWithTitle: "Guardar capturas rápidas [PRO / PLUS] como PNG en ~/Desktop", target: self, action: #selector(toggleSaveDesktop))
        saveDesktopCheckbox.frame = NSRect(x: 20, y: y, width: 510, height: 22)
        view.addSubview(saveDesktopCheckbox)
        y += 26

        rememberPosCheckbox = NSButton(checkboxWithTitle: "Recordar última posición de la barra flotante", target: self, action: #selector(toggleRememberPos))
        rememberPosCheckbox.frame = NSRect(x: 20, y: y, width: 510, height: 22)
        view.addSubview(rememberPosCheckbox)
        y += 34

        // Spotlight Dim Slider
        let dimTitle = makeLabel("Oscurecimiento del Punto de enfoque:", size: 12.5, weight: .medium)
        dimTitle.frame = NSRect(x: 20, y: y, width: 380, height: 18)
        view.addSubview(dimTitle)

        dimValueLabel = makeLabel("68 %", size: 12.5, weight: .semibold, color: AppTheme.accent)
        dimValueLabel.alignment = .right
        dimValueLabel.frame = NSRect(x: 420, y: y, width: 100, height: 18)
        view.addSubview(dimValueLabel)
        y += 22

        dimSlider = NSSlider(value: 0.68, minValue: 0.25, maxValue: 0.92, target: self, action: #selector(dimSliderChanged))
        dimSlider.frame = NSRect(x: 20, y: y, width: 500, height: 20)
        view.addSubview(dimSlider)
        y += 34

        // Laser fade slider
        let laserTitle = makeLabel("Duración del trazo del Puntero láser [PRO]:", size: 12.5, weight: .medium)
        laserTitle.frame = NSRect(x: 20, y: y, width: 380, height: 18)
        view.addSubview(laserTitle)

        laserValueLabel = makeLabel("2.2 s", size: 12.5, weight: .semibold, color: AppTheme.proGold)
        laserValueLabel.alignment = .right
        laserValueLabel.frame = NSRect(x: 420, y: y, width: 100, height: 18)
        view.addSubview(laserValueLabel)
        y += 22

        laserSlider = NSSlider(value: 2.2, minValue: 1.0, maxValue: 5.0, target: self, action: #selector(laserSliderChanged))
        laserSlider.frame = NSRect(x: 20, y: y, width: 500, height: 20)
        view.addSubview(laserSlider)
        y += 34

        let note = makeLabel(
            "En modo Punto de enfoque: Scroll ajusta tamaño · Option+Scroll ajusta oscuridad · Clic fija el foco para dibujar dentro · R o clic derecho alterna círculo/rectángulo.",
            size: 11.5,
            weight: .regular,
            color: .secondaryLabelColor,
            multiline: true
        )
        note.frame = NSRect(x: 20, y: y, width: 500, height: 48)
        view.addSubview(note)

        return view
    }

    // MARK: - Tab 2: Plus Settings

    private func buildPlusTab() -> NSView {
        let view = FlippedContainerView(frame: NSRect(x: 0, y: 0, width: 550, height: 450))
        var y: CGFloat = 12

        let header = makeLabel("Configuración de funciones PLUS (Presentación, Anotación y Productividad)", size: 14, weight: .semibold, color: AppTheme.plusPurple)
        header.frame = NSRect(x: 20, y: y, width: 510, height: 20)
        view.addSubview(header)
        y += 28

        // Presentation effects
        let presHeader = makeLabel("Bloque 1 — Efectos de presentación y temporizador", size: 12.5, weight: .semibold)
        presHeader.frame = NSRect(x: 20, y: y, width: 500, height: 18)
        view.addSubview(presHeader)
        y += 22

        haloCheckbox = NSButton(checkboxWithTitle: "Halo luminoso alrededor del cursor", target: self, action: #selector(plusPrefsChanged))
        haloCheckbox.frame = NSRect(x: 20, y: y, width: 250, height: 20)
        view.addSubview(haloCheckbox)

        ripplesCheckbox = NSButton(checkboxWithTitle: "Ondas animadas al hacer clic (izq./der.)", target: self, action: #selector(plusPrefsChanged))
        ripplesCheckbox.frame = NSRect(x: 270, y: y, width: 260, height: 20)
        view.addSubview(ripplesCheckbox)
        y += 24

        keystrokeCheckbox = NSButton(checkboxWithTitle: "Mostrar cápsula flotante con atajos/teclas pulsadas (Keystroke HUD)", target: self, action: #selector(plusPrefsChanged))
        keystrokeCheckbox.frame = NSRect(x: 20, y: y, width: 510, height: 20)
        view.addSubview(keystrokeCheckbox)
        y += 28

        let timerLbl = makeLabel("Temporizador de pausa (minutos):", size: 12, weight: .medium)
        timerLbl.frame = NSRect(x: 20, y: y, width: 210, height: 18)
        view.addSubview(timerLbl)

        timerMinsSlider = NSSlider(value: 5, minValue: 1, maxValue: 60, target: self, action: #selector(plusSlidersChanged))
        timerMinsSlider.frame = NSRect(x: 230, y: y - 1, width: 210, height: 20)
        view.addSubview(timerMinsSlider)

        timerMinsLabel = makeLabel("5 min", size: 12, weight: .semibold, color: AppTheme.plusPurple)
        timerMinsLabel.alignment = .right
        timerMinsLabel.frame = NSRect(x: 450, y: y, width: 70, height: 18)
        view.addSubview(timerMinsLabel)
        y += 26

        let titleLbl = makeLabel("Texto del temporizador:", size: 12, weight: .medium)
        titleLbl.frame = NSRect(x: 20, y: y + 2, width: 160, height: 18)
        view.addSubview(titleLbl)

        timerTitleField = NSTextField(frame: NSRect(x: 185, y: y, width: 335, height: 22))
        timerTitleField.placeholderString = "Volvemos en"
        timerTitleField.target = self
        timerTitleField.action = #selector(timerTitleEdited)
        view.addSubview(timerTitleField)
        y += 30

        let zoomLbl = makeLabel("Zoom inicial de la Lupa:", size: 12, weight: .medium)
        zoomLbl.frame = NSRect(x: 20, y: y, width: 210, height: 18)
        view.addSubview(zoomLbl)

        magZoomSlider = NSSlider(value: 2.5, minValue: 1.5, maxValue: 5.0, target: self, action: #selector(plusSlidersChanged))
        magZoomSlider.frame = NSRect(x: 230, y: y - 1, width: 210, height: 20)
        view.addSubview(magZoomSlider)

        magZoomLabel = makeLabel("2.5×", size: 12, weight: .semibold, color: AppTheme.plusPurple)
        magZoomLabel.alignment = .right
        magZoomLabel.frame = NSRect(x: 450, y: y, width: 70, height: 18)
        view.addSubview(magZoomLabel)
        y += 26

        let stepLbl = makeLabel("Intervalo de zoom (Scroll / ±):", size: 12, weight: .medium)
        stepLbl.frame = NSRect(x: 20, y: y + 2, width: 210, height: 18)
        view.addSubview(stepLbl)

        magZoomStepSegment = NSSegmentedControl(labels: ["0.1×", "0.25×", "0.5×", "1.0×"], trackingMode: .selectOne, target: self, action: #selector(magZoomStepChanged))
        magZoomStepSegment.frame = NSRect(x: 230, y: y - 2, width: 290, height: 24)
        view.addSubview(magZoomStepSegment)
        y += 30

        // Block 2: Annotation
        let annotHeader = makeLabel("Bloque 2 — Anotación y privacidad", size: 12.5, weight: .semibold)
        annotHeader.frame = NSRect(x: 20, y: y, width: 500, height: 18)
        view.addSubview(annotHeader)
        y += 24

        let fontLbl = makeLabel("Tamaño de fuente (Texto rápido):", size: 12, weight: .medium)
        fontLbl.frame = NSRect(x: 20, y: y, width: 210, height: 18)
        view.addSubview(fontLbl)

        textFontSlider = NSSlider(value: 22, minValue: 12, maxValue: 48, target: self, action: #selector(plusSlidersChanged))
        textFontSlider.frame = NSRect(x: 230, y: y - 1, width: 210, height: 20)
        view.addSubview(textFontSlider)

        textFontLabel = makeLabel("22 pt", size: 12, weight: .semibold, color: AppTheme.plusPurple)
        textFontLabel.alignment = .right
        textFontLabel.frame = NSRect(x: 450, y: y, width: 70, height: 18)
        view.addSubview(textFontLabel)
        y += 26

        let pixLbl = makeLabel("Tamaño de mosaico (Pixelado):", size: 12, weight: .medium)
        pixLbl.frame = NSRect(x: 20, y: y, width: 210, height: 18)
        view.addSubview(pixLbl)

        pixelBlockSlider = NSSlider(value: 14, minValue: 6, maxValue: 28, target: self, action: #selector(plusSlidersChanged))
        pixelBlockSlider.frame = NSRect(x: 230, y: y - 1, width: 210, height: 20)
        view.addSubview(pixelBlockSlider)

        pixelBlockLabel = makeLabel("14 px", size: 12, weight: .semibold, color: AppTheme.plusPurple)
        pixelBlockLabel.alignment = .right
        pixelBlockLabel.frame = NSRect(x: 450, y: y, width: 70, height: 18)
        view.addSubview(pixelBlockLabel)
        y += 26

        let fillLbl = makeLabel("Opacidad del relleno de figuras:", size: 12, weight: .medium)
        fillLbl.frame = NSRect(x: 20, y: y, width: 210, height: 18)
        view.addSubview(fillLbl)

        fillOpacitySlider = NSSlider(value: 0.22, minValue: 0.08, maxValue: 0.70, target: self, action: #selector(plusSlidersChanged))
        fillOpacitySlider.frame = NSRect(x: 230, y: y - 1, width: 210, height: 20)
        view.addSubview(fillOpacitySlider)

        fillOpacityLabel = makeLabel("22 %", size: 12, weight: .semibold, color: AppTheme.plusPurple)
        fillOpacityLabel.alignment = .right
        fillOpacityLabel.frame = NSRect(x: 450, y: y, width: 70, height: 18)
        view.addSubview(fillOpacityLabel)
        y += 36

        // Block 3: Palette Reset
        let resetPaletteBtn = NSButton(title: "Restaurar paleta de colores predeterminada", target: self, action: #selector(resetPaletteClicked))
        resetPaletteBtn.bezelStyle = .rounded
        resetPaletteBtn.frame = NSRect(x: 20, y: y, width: 310, height: 28)
        view.addSubview(resetPaletteBtn)

        return view
    }

    // MARK: - Tab 3: Interactive Shortcut Recorder

    private func buildHotkeysTab() -> NSView {
        let view = FlippedContainerView(frame: NSRect(x: 0, y: 0, width: 550, height: 450))

        let header = makeLabel("Atajos globales (haz clic en un atajo para personalizarlo)", size: 14, weight: .semibold)
        header.frame = NSRect(x: 20, y: 12, width: 390, height: 22)
        view.addSubview(header)

        hotkeysStatusLabel = makeLabel("● Activos", size: 12, weight: .bold, color: .systemGreen)
        hotkeysStatusLabel.alignment = .right
        hotkeysStatusLabel.frame = NSRect(x: 420, y: 14, width: 105, height: 18)
        view.addSubview(hotkeysStatusLabel)

        let subtitle = makeLabel("Usa al menos un modificador (⌃, ⌥, ⇧ o ⌘) + tecla. Esc cancela la grabación.", size: 11.5, weight: .regular, color: .secondaryLabelColor)
        subtitle.frame = NSRect(x: 20, y: 36, width: 505, height: 18)
        view.addSubview(subtitle)

        let scroll = NSScrollView(frame: NSRect(x: 20, y: 60, width: 506, height: 310))
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.drawsBackground = true

        let rowH: CGFloat = 28
        let listH = CGFloat(GlobalHotKeyAction.allCases.count) * rowH + 10
        let docView = FlippedContainerView(frame: NSRect(x: 0, y: 0, width: 486, height: max(306, listH)))

        for (index, action) in GlobalHotKeyAction.allCases.enumerated() {
            let y = 5 + CGFloat(index) * rowH
            let nameLabel = makeLabel(action.title, size: 12.5, weight: .regular)
            nameLabel.frame = NSRect(x: 12, y: y + 4, width: 340, height: 18)
            docView.addSubview(nameLabel)

            let recBtn = ShortcutRecorderButton(action: action) { [weak self] keyCode, mods in
                AppPreferences.shared.setCustomHotKey(StoredHotKey(keyCode: keyCode, modifiers: mods), for: action.rawValue)
                self?.onHotkeysUpdated(AppPreferences.shared.globalHotkeysEnabled)
                self?.refreshAllUI()
            }
            recBtn.frame = NSRect(x: 365, y: y + 2, width: 110, height: 22)
            docView.addSubview(recBtn)
            shortcutButtons[action] = recBtn
        }
        scroll.documentView = docView
        view.addSubview(scroll)

        let resetBtn = NSButton(title: "Restaurar atajos predeterminados", target: self, action: #selector(resetHotkeysClicked))
        resetBtn.bezelStyle = .rounded
        resetBtn.frame = NSRect(x: 20, y: 380, width: 240, height: 28)
        view.addSubview(resetBtn)

        let tip = makeLabel("Esc = volver a cursor · Shift = 45° / cuadrados · ⌘Z / ⇧⌘Z = Deshacer / Rehacer", size: 11, weight: .regular, color: .secondaryLabelColor, multiline: true)
        tip.frame = NSRect(x: 270, y: 378, width: 256, height: 32)
        view.addSubview(tip)

        return view
    }

    // MARK: - Tab 4: License (PRO & PLUS)

    private func buildLicenseTab() -> NSView {
        let view = FlippedContainerView(frame: NSRect(x: 0, y: 0, width: 550, height: 450))
        var y: CGFloat = 12

        // Status Card
        let card = NSBox(frame: NSRect(x: 20, y: y, width: 506, height: 80))
        card.boxType = .custom
        card.cornerRadius = 10
        card.borderWidth = 1.2
        card.borderColor = AppTheme.plusPurple.withAlphaComponent(0.55)
        card.fillColor = AppTheme.plusPurple.withAlphaComponent(0.08)

        let cardContent = FlippedContainerView(frame: card.bounds)
        planStatusTitle = makeLabel("Acceso anticipado PRO + PLUS habilitado", size: 14, weight: .bold, color: AppTheme.plusPurple)
        planStatusTitle.frame = NSRect(x: 14, y: 12, width: 478, height: 20)
        cardContent.addSubview(planStatusTitle)

        planStatusSubtitle = makeLabel("", size: 11.5, weight: .regular, color: .secondaryLabelColor, multiline: true)
        planStatusSubtitle.frame = NSRect(x: 14, y: 34, width: 478, height: 38)
        cardContent.addSubview(planStatusSubtitle)
        card.contentView = cardContent
        view.addSubview(card)
        y += 92

        // Plan selector
        let typeLabel = makeLabel("Plan y modalidad a registrar:", size: 12.5, weight: .medium)
        typeLabel.frame = NSRect(x: 20, y: y + 3, width: 195, height: 18)
        view.addSubview(typeLabel)

        planPopup = NSPopUpButton(frame: NSRect(x: 220, y: y, width: 306, height: 26), pullsDown: false)
        for plan in selectablePlans {
            planPopup.addItem(withTitle: plan.displayName)
        }
        planPopup.selectItem(at: 3) // PLUS Permanente default
        planPopup.target = self
        planPopup.action = #selector(planPopupChanged)
        view.addSubview(planPopup)
        y += 36

        let keyLabel = makeLabel("Clave de licencia:", size: 12.5, weight: .medium)
        keyLabel.frame = NSRect(x: 20, y: y, width: 506, height: 18)
        view.addSubview(keyLabel)
        y += 22

        keyInputField = NSTextField(frame: NSRect(x: 20, y: y, width: 506, height: 26))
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
        licenseFeedbackLabel.frame = NSRect(x: 20, y: y, width: 506, height: 32)
        view.addSubview(licenseFeedbackLabel)
        y += 36

        let compareTitle = makeLabel("Comparativa de planes freemium:", size: 12.5, weight: .semibold)
        compareTitle.frame = NSRect(x: 20, y: y, width: 506, height: 18)
        view.addSubview(compareTitle)
        y += 22

        let compareText = makeLabel(
            "• Básico (Gratis): Lápiz, Línea, Rectángulo, Círculo, Punteado, Borrador, Punto de enfoque, Seleccionar/Mover objetos y Atajos globales.\n• PRO (PENS-SUB / PENS-PRO): Flechas, Resaltador, Puntero láser efímero, Sellos numerados ①②③, Pizarra instantánea y Captura completa.\n• PLUS (PENS-PSUB / PENS-PLUS): Incluye todo PRO + Texto rápido, Censura/Pixelado, Congelar pantalla, Lupa/Zoom, Temporizador de pausa, Efectos de clic/teclas, Flecha curva, Relleno, Captura de región, Multi-monitor, Regla px, Cuentagotas e Inicio con macOS.",
            size: 11.2,
            weight: .regular,
            color: .secondaryLabelColor,
            multiline: true
        )
        compareText.frame = NSRect(x: 20, y: y, width: 506, height: 112)
        view.addSubview(compareText)

        return view
    }

    // MARK: - Refresh & Actions

    private func refreshAllUI() {
        let prefs = AppPreferences.shared
        switch prefs.themeMode {
        case .system: themeSegment.selectedSegment = 0
        case .light: themeSegment.selectedSegment = 1
        case .dark: themeSegment.selectedSegment = 2
        }
        hotkeysCheckbox.state = prefs.globalHotkeysEnabled ? .on : .off
        launchAtLoginCheckbox.state = prefs.launchAtLogin ? .on : .off
        launchMinimizedCheckbox.state = prefs.launchMinimized ? .on : .off
        launchMinimizedCheckbox.isEnabled = prefs.launchAtLogin
        multiMonitorCheckbox.state = prefs.multiMonitorEnabled ? .on : .off
        saveDesktopCheckbox.state = prefs.saveScreenshotToDesktop ? .on : .off
        rememberPosCheckbox.state = prefs.rememberToolbarPosition ? .on : .off

        dimSlider.doubleValue = Double(prefs.spotlightDimAlpha)
        dimValueLabel.stringValue = "\(Int(round(prefs.spotlightDimAlpha * 100))) %"
        laserSlider.doubleValue = prefs.laserFadeDuration
        laserValueLabel.stringValue = String(format: "%.1f s", prefs.laserFadeDuration)

        // Plus tab
        haloCheckbox.state = prefs.presenterCursorHalo ? .on : .off
        ripplesCheckbox.state = prefs.presenterClickRipples ? .on : .off
        keystrokeCheckbox.state = prefs.presenterKeystrokeHUD ? .on : .off
        timerMinsSlider.integerValue = prefs.breakTimerMinutes
        timerMinsLabel.stringValue = "\(prefs.breakTimerMinutes) min"
        timerTitleField.stringValue = prefs.breakTimerTitle
        magZoomSlider.doubleValue = Double(prefs.magnifierZoom)
        magZoomLabel.stringValue = state.formattedMagnifierZoom
        let currentStep = prefs.magnifierZoomStep
        let bestIdx = magnifierStepOptions.enumerated().min(by: { abs($0.element - currentStep) < abs($1.element - currentStep) })?.offset ?? 1
        magZoomStepSegment.selectedSegment = bestIdx
        textFontSlider.doubleValue = Double(prefs.textFontSize)
        textFontLabel.stringValue = "\(Int(round(prefs.textFontSize))) pt"
        pixelBlockSlider.integerValue = prefs.pixelateBlockSize
        pixelBlockLabel.stringValue = "\(prefs.pixelateBlockSize) px"
        fillOpacitySlider.doubleValue = Double(prefs.shapeFillOpacity)
        fillOpacityLabel.stringValue = "\(Int(round(prefs.shapeFillOpacity * 100))) %"

        // Hotkeys tab
        let hkActive = prefs.globalHotkeysEnabled && GlobalHotKeyManager.shared.isRegistered
        hotkeysStatusLabel.stringValue = hkActive ? "● Activos" : "○ Desactivados"
        hotkeysStatusLabel.textColor = hkActive ? .systemGreen : .secondaryLabelColor
        for (action, btn) in shortcutButtons {
            btn.refreshTitle(for: action)
        }

        // License tab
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
            planStatusTitle.stringValue = "PRO + PLUS — Acceso anticipado habilitado"
            planStatusTitle.textColor = AppTheme.plusPurple
            planStatusSubtitle.stringValue = "Todas las herramientas PRO y PLUS están desbloqueadas temporalmente. En versiones futuras corresponderán a planes de suscripción o compra permanente."
            deactivateButton.isEnabled = false
        }
        updateKeyPlaceholder()
    }

    private func updateKeyPlaceholder() {
        let idx = max(0, min(selectablePlans.count - 1, planPopup.indexOfSelectedItem))
        keyInputField.placeholderString = selectablePlans[idx].expectedPrefix
    }

    @objc private func themeSegmentChanged() {
        let modes: [AppThemeMode] = [.system, .light, .dark]
        let idx = max(0, min(modes.count - 1, themeSegment.selectedSegment))
        AppPreferences.shared.themeMode = modes[idx]
        onThemeChanged()
        refreshAllUI()
    }

    @objc private func toggleGlobalHotkeys() {
        let enabled = (hotkeysCheckbox.state == .on)
        AppPreferences.shared.globalHotkeysEnabled = enabled
        onHotkeysUpdated(enabled)
        refreshAllUI()
    }

    @objc private func toggleLaunchAtLogin() {
        AppPreferences.shared.launchAtLogin = (launchAtLoginCheckbox.state == .on)
        refreshAllUI()
    }

    @objc private func toggleLaunchMinimized() {
        AppPreferences.shared.launchMinimized = (launchMinimizedCheckbox.state == .on)
    }

    @objc private func toggleMultiMonitor() {
        AppPreferences.shared.multiMonitorEnabled = (multiMonitorCheckbox.state == .on)
        onMultiMonitorChanged()
        state.notifyChange()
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

    @objc private func plusPrefsChanged() {
        AppPreferences.shared.presenterCursorHalo = (haloCheckbox.state == .on)
        AppPreferences.shared.presenterClickRipples = (ripplesCheckbox.state == .on)
        AppPreferences.shared.presenterKeystrokeHUD = (keystrokeCheckbox.state == .on)
        state.notifyCanvasOnly()
    }

    @objc private func plusSlidersChanged() {
        let mins = timerMinsSlider.integerValue
        AppPreferences.shared.breakTimerMinutes = mins
        timerMinsLabel.stringValue = "\(mins) min"

        let zoom = CGFloat((magZoomSlider.doubleValue * 4.0).rounded() / 4.0)
        AppPreferences.shared.magnifierZoom = zoom
        magZoomLabel.stringValue = state.formattedMagnifierZoom

        let fontSz = CGFloat(textFontSlider.integerValue)
        AppPreferences.shared.textFontSize = fontSz
        textFontLabel.stringValue = "\(Int(fontSz)) pt"

        let pix = pixelBlockSlider.integerValue
        AppPreferences.shared.pixelateBlockSize = pix
        pixelBlockLabel.stringValue = "\(pix) px"

        let fill = CGFloat(fillOpacitySlider.doubleValue)
        AppPreferences.shared.shapeFillOpacity = fill
        fillOpacityLabel.stringValue = "\(Int(round(fill * 100))) %"

        state.notifyCanvasOnly()
    }

    @objc private func timerTitleEdited() {
        AppPreferences.shared.breakTimerTitle = timerTitleField.stringValue
        state.notifyCanvasOnly()
    }

    @objc private func magZoomStepChanged() {
        let idx = max(0, min(magnifierStepOptions.count - 1, magZoomStepSegment.selectedSegment))
        AppPreferences.shared.magnifierZoomStep = magnifierStepOptions[idx]
        magZoomLabel.stringValue = state.formattedMagnifierZoom
        state.notifyCanvasOnly()
    }

    @objc private func resetPaletteClicked() {
        state.resetPaletteToDefaults()
    }

    @objc private func resetHotkeysClicked() {
        AppPreferences.shared.resetCustomHotKeys()
        onHotkeysUpdated(AppPreferences.shared.globalHotkeysEnabled)
        refreshAllUI()
        state.showHUD("Atajos globales restaurados")
    }

    @objc private func planPopupChanged() {
        updateKeyPlaceholder()
        licenseFeedbackLabel.stringValue = ""
    }

    @objc private func activateLicenseClicked() {
        let idx = max(0, min(selectablePlans.count - 1, planPopup.indexOfSelectedItem))
        let preferred = selectablePlans[idx]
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

final class ShortcutRecorderButton: NSButton {
    private let hotKeyAction: GlobalHotKeyAction
    private let onRecorded: (UInt32, UInt32) -> Void
    private var isRecording = false
    private var localMonitor: Any?

    init(action: GlobalHotKeyAction, onRecorded: @escaping (UInt32, UInt32) -> Void) {
        self.hotKeyAction = action
        self.onRecorded = onRecorded
        super.init(frame: .zero)
        self.bezelStyle = .rounded
        self.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)
        self.target = self
        self.action = #selector(clicked)
        refreshTitle(for: action)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func refreshTitle(for action: GlobalHotKeyAction) {
        if !isRecording {
            self.title = action.shortcutDisplay
        }
    }

    @objc private func clicked() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        self.title = "Pulsa atajo…"
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self = self, self.isRecording else { return event }
            if event.keyCode == 53 { // Escape cancels
                self.stopRecording()
                return nil
            }
            let mods = HotKeyFormatting.carbonModifiers(from: event.modifierFlags)
            guard mods != 0 else {
                NSSound.beep()
                return nil
            }
            let code = UInt32(event.keyCode)
            self.stopRecording()
            self.onRecorded(code, mods)
            return nil
        }
    }

    private func stopRecording() {
        isRecording = false
        if let m = localMonitor {
            NSEvent.removeMonitor(m)
            localMonitor = nil
        }
        refreshTitle(for: hotKeyAction)
    }
}

final class FlippedContainerView: NSView {
    override var isFlipped: Bool { return true }
}
