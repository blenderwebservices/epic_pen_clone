import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let state = AppState()
    private var canvasWindows: [CGDirectDisplayID: CanvasOverlayWindow] = [:]
    private var toolbarWindow: ToolbarWindow!
    private var settingsController: SettingsWindowController?
    private var presenterHUDManager: PresenterHUDManager!
    private var crossDisplayHoverMonitors: [Any] = []
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    private var isToolbarHidden: Bool = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        applyTheme(showFeedback: false)
        observeSystemThemeChanges()
        setupMenuBar()
        setupStatusBarItem()

        presenterHUDManager = PresenterHUDManager(state: state)

        let mainScreen = NSScreen.main ?? NSScreen.screens.first!
        state.activeDisplayID = mainScreen.displayID

        toolbarWindow = ToolbarWindow(state: state, screen: mainScreen)
        rebuildCanvasWindows()

        state.onStateChanged = { [weak self] in
            guard let self = self else { return }
            self.toolbarWindow.syncWithState(self.state)
            self.syncAllCanvasWindows()
            if self.state.shouldCaptureCanvasEvents {
                for win in self.canvasWindows.values {
                    win.orderFrontRegardless()
                }
                if self.state.activeTool == .spotlight || self.state.activeTool == .magnifier || self.state.isBreakTimerActive {
                    self.activeCanvasWindow()?.makeKey()
                }
            }
            self.updateCrossDisplayHoverMonitors()
            if !self.isToolbarHidden {
                self.toolbarWindow.orderFrontRegardless()
            }
        }

        state.onCanvasNeedsRedraw = { [weak self] in
            guard let self = self else { return }
            for win in self.canvasWindows.values {
                win.canvasView.needsDisplay = true
            }
        }

        state.onProGateBlocked = { [weak self] message in
            self?.state.showHUD(message)
            self?.openSettings(tab: 3)
        }

        state.onPlusGateBlocked = { [weak self] message in
            self?.state.showHUD(message)
            self?.openSettings(tab: 3)
        }

        state.onRequestFreezeCapture = { [weak self] in
            self?.captureFreezeSnapshots()
        }

        state.onRequestMagnifierCapture = { [weak self] in
            self?.captureMagnifierSnapshots()
        }

        state.onRegionCaptured = { [weak self] viewRect, screen in
            self?.captureRegionScreenshot(viewRect: viewRect, on: screen)
        }

        state.onPresenterHUDToggled = { [weak self] enabled in
            if enabled {
                self?.presenterHUDManager.start()
            } else {
                self?.presenterHUDManager.stop()
            }
        }

        toolbarWindow.onScreenChanged = { [weak self] newScreen in
            guard let self = self else { return }
            if let screen = newScreen {
                self.state.activeDisplayID = screen.displayID
            }
            if !AppPreferences.shared.multiMonitorEnabled {
                self.rebuildCanvasWindows()
            }
            self.syncAllCanvasWindows()
            if !self.isToolbarHidden {
                self.toolbarWindow.orderFrontRegardless()
            }
        }

        toolbarWindow.onOpenSettings = { [weak self] in
            self?.openSettings(tab: 0)
        }

        toolbarWindow.onCaptureScreenshot = { [weak self] in
            self?.captureAnnotatedScreenshot()
        }

        toolbarWindow.onMinimizePanel = { [weak self] in
            self?.hideToolbarPanel()
        }

        toolbarWindow.onToggleMultiMonitor = { [weak self] in
            self?.toggleMultiMonitorMode()
        }

        LicenseManager.shared.onLicenseChanged = { [weak self] in
            self?.toolbarWindow.toolbarView.refreshFromState()
        }

        setupGlobalHotKeys()

        for win in canvasWindows.values {
            win.orderFrontRegardless()
        }

        let startMinimized = ProcessInfo.processInfo.arguments.contains("--minimized")
        if startMinimized {
            isToolbarHidden = true
            toolbarWindow.orderOut(nil)
        } else {
            toolbarWindow.makeKeyAndOrderFront(nil)
            toolbarWindow.orderFrontRegardless()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        DistributedNotificationCenter.default().removeObserver(self)
        stopCrossDisplayHoverMonitors()
        presenterHUDManager?.stop()
        GlobalHotKeyManager.shared.unregisterAll()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showToolbarPanel()
        return true
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        rebuildCanvasWindows()
        syncAllCanvasWindows()
        if !isToolbarHidden {
            toolbarWindow?.orderFrontRegardless()
        }
    }

    // MARK: - Multi-Monitor Canvas Management

    private func activeCanvasWindow() -> CanvasOverlayWindow? {
        if let win = canvasWindows[state.activeDisplayID] { return win }
        if let screen = toolbarWindow?.screen, let win = canvasWindows[screen.displayID] { return win }
        return canvasWindows.values.first
    }

    private func rebuildCanvasWindows() {
        let screens: [NSScreen]
        if AppPreferences.shared.multiMonitorEnabled {
            screens = NSScreen.screens
        } else {
            let active = toolbarWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first
            screens = active.map { [$0] } ?? []
        }

        let desiredIDs = Set(screens.map { $0.displayID })

        // Safely close canvases for removed/inactive monitors (isReleasedWhenClosed = false prevents double-free)
        for (id, win) in canvasWindows where !desiredIDs.contains(id) {
            win.canvasView.stopTimers()
            win.orderOut(nil)
            win.close()
            canvasWindows.removeValue(forKey: id)
        }

        // Create or update canvases for active monitors
        for screen in screens {
            let id = screen.displayID
            if let existing = canvasWindows[id] {
                existing.syncWithState(state, targetScreen: screen)
            } else {
                let win = CanvasOverlayWindow(state: state, screen: screen)
                canvasWindows[id] = win
                win.orderFrontRegardless()
            }
        }

        if let currentScreen = toolbarWindow?.screen ?? screens.first {
            state.activeDisplayID = currentScreen.displayID
        }
    }

    private func syncAllCanvasWindows() {
        let screenMap = Dictionary(uniqueKeysWithValues: NSScreen.screens.map { ($0.displayID, $0) })
        for (id, win) in canvasWindows {
            win.syncWithState(state, targetScreen: screenMap[id])
        }
    }

    private func toggleMultiMonitorMode() {
        guard LicenseManager.shared.canUsePlusFeatures else {
            state.onPlusGateBlocked?("El modo multi-monitor simultáneo requiere penScreen PLUS.")
            return
        }
        AppPreferences.shared.multiMonitorEnabled.toggle()
        rebuildCanvasWindows()
        state.notifyChange()
        let msg = AppPreferences.shared.multiMonitorEnabled
            ? "Multi-monitor simultáneo [PLUS]: activado (\(canvasWindows.count) pantallas)"
            : "Multi-monitor: solo pantalla activa"
        state.showHUD(msg)
    }

    private func captureFreezeSnapshots() {
        for (id, win) in canvasWindows {
            state.canvasData(for: id).frozenImage = win.captureScreenBelow()
        }
    }

    private func captureMagnifierSnapshots() {
        for (id, win) in canvasWindows {
            state.canvasData(for: id).magnifierSnapshot = win.captureScreenBelow()
        }
    }

    // MARK: - Cross-Monitor Live Tracking for Magnifier & Spotlight

    private func updateCrossDisplayHoverMonitors() {
        let needsTracking = (state.activeTool == .magnifier && !state.isMagnifierPinned) || state.isSpotlightTrackingMouse
        if needsTracking && crossDisplayHoverMonitors.isEmpty {
            let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
            if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] ev in
                self?.syncHoverAcrossDisplays()
                return ev
            }) {
                crossDisplayHoverMonitors.append(local)
            }
            if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
                self?.syncHoverAcrossDisplays()
            }) {
                crossDisplayHoverMonitors.append(global)
            }
            syncHoverAcrossDisplays()
        } else if !needsTracking && !crossDisplayHoverMonitors.isEmpty {
            stopCrossDisplayHoverMonitors()
        }
    }

    private func stopCrossDisplayHoverMonitors() {
        for m in crossDisplayHoverMonitors {
            NSEvent.removeMonitor(m)
        }
        crossDisplayHoverMonitors.removeAll()
    }

    private func syncHoverAcrossDisplays() {
        let mouseLoc = NSEvent.mouseLocation
        guard let targetWin = canvasWindows.values.first(where: { $0.frame.contains(mouseLoc) }) else {
            return
        }
        let winPt = targetWin.convertPoint(fromScreen: mouseLoc)
        let viewPt = targetWin.canvasView.convert(winPt, from: nil)
        if state.activeDisplayID != targetWin.displayID {
            state.activeDisplayID = targetWin.displayID
        }
        if state.activeTool == .magnifier && !state.isMagnifierPinned {
            state.magnifierCenter = viewPt
        }
        if state.isSpotlightTrackingMouse {
            state.spotlightCenter = viewPt
        }
    }

    // MARK: - Panel Visibility & Top-Right Menu Bar (NSStatusBar)

    private func hideToolbarPanel() {
        isToolbarHidden = true
        toolbarWindow?.orderOut(nil)
        let hk = GlobalHotKeyAction.togglePanel.shortcutDisplay
        state.showHUD("Panel oculto — recupéralo desde el icono superior o \(hk)", duration: 2.3)
    }

    private func showToolbarPanel() {
        isToolbarHidden = false
        toolbarWindow?.makeKeyAndOrderFront(nil)
        toolbarWindow?.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func toggleToolbarPanelAction() {
        if isToolbarHidden { showToolbarPanel() } else { hideToolbarPanel() }
    }

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = createStatusBarTemplateIcon()
            button.toolTip = "penScreen — Herramientas de pantalla"
        }
        let menu = NSMenu(title: "penScreen")
        menu.delegate = self
        item.menu = menu
        self.statusItem = item
        self.statusMenu = menu
        rebuildStatusMenu(menu)
    }

    func menuWillOpen(_ menu: NSMenu) {
        if menu == statusMenu { rebuildStatusMenu(menu) }
    }

    private func rebuildStatusMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let toggleHK = GlobalHotKeyAction.togglePanel.shortcutDisplay
        let togglePanelTitle = isToolbarHidden
            ? "Mostrar panel flotante (\(toggleHK))"
            : "Ocultar panel flotante (\(toggleHK))"
        let togglePanelItem = NSMenuItem(title: togglePanelTitle, action: #selector(toggleToolbarPanelAction), keyEquivalent: "")
        togglePanelItem.target = self
        menu.addItem(togglePanelItem)

        menu.addItem(.separator())

        let quickTools: [(String, Selector, Bool)] = [
            ("Cursor / Interactuar (\(GlobalHotKeyAction.toolCursor.shortcutDisplay))", #selector(selectCursorTool), state.activeTool == .cursor),
            ("Lápiz (\(GlobalHotKeyAction.toolPen.shortcutDisplay))", #selector(selectPenTool), state.activeTool == .pen),
            ("Punto de enfoque (\(GlobalHotKeyAction.toolSpotlight.shortcutDisplay))", #selector(selectSpotlightTool), state.isSpotlightVisible),
            ("Flecha [PRO]", #selector(selectArrowTool), state.activeTool == .arrow),
            ("Resaltador [PRO]", #selector(selectHighlighterTool), state.activeTool == .highlighter),
            ("Puntero láser [PRO]", #selector(selectLaserTool), state.activeTool == .laser),
            ("Texto rápido [PLUS]", #selector(selectTextTool), state.activeTool == .text),
            ("Censura / Pixelado [PLUS]", #selector(selectPixelateTool), state.activeTool == .pixelate),
            ("Congelar pantalla [PLUS]", #selector(toggleFreezeAction), state.isScreenFrozen),
            ("Lupa / Zoom [PLUS]", #selector(toggleMagnifierAction), state.isMagnifierVisible),
            ("Temporizador de pausa [PLUS]", #selector(toggleBreakTimerAction), state.isBreakTimerActive),
            ("Efectos cursor / clics / teclas [PLUS]", #selector(togglePresenterHUDAction), state.isPresenterHUDEnabled),
        ]
        for (title, sel, active) in quickTools {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            item.target = self
            item.state = active ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let visTitle = state.isCanvasVisible
            ? "Ocultar anotaciones (\(GlobalHotKeyAction.toggleVisibility.shortcutDisplay))"
            : "Mostrar anotaciones (\(GlobalHotKeyAction.toggleVisibility.shortcutDisplay))"
        let visItem = NSMenuItem(title: visTitle, action: #selector(toggleVisibilityAction), keyEquivalent: "")
        visItem.target = self
        menu.addItem(visItem)

        let boardItem = NSMenuItem(title: "Pizarra [PRO]: \(state.boardMode.displayName)", action: #selector(cycleBoardAction), keyEquivalent: "")
        boardItem.target = self
        boardItem.state = (state.boardMode != .transparent) ? .on : .off
        menu.addItem(boardItem)

        let shotItem = NSMenuItem(title: "Captura pantalla completa [PRO]", action: #selector(screenshotAction), keyEquivalent: "")
        shotItem.target = self
        menu.addItem(shotItem)

        let regionShotItem = NSMenuItem(title: "Captura de región [PLUS]", action: #selector(selectRegionCaptureTool), keyEquivalent: "")
        regionShotItem.target = self
        menu.addItem(regionShotItem)

        let clearItem = NSMenuItem(title: "Limpiar pantalla (\(GlobalHotKeyAction.clearCanvas.shortcutDisplay))", action: #selector(clearAction), keyEquivalent: "")
        clearItem.target = self
        menu.addItem(clearItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Ajustes… (\(GlobalHotKeyAction.openSettings.shortcutDisplay))", action: #selector(openSettingsMenuAction), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let themeMenuItem = NSMenuItem(title: "Apariencia (\(AppPreferences.shared.themeMode.displayName))", action: nil, keyEquivalent: "")
        themeMenuItem.submenu = buildAppearanceSubmenu()
        menu.addItem(themeMenuItem)

        let plusSettingsItem = NSMenuItem(title: "Ajustes Plus…", action: #selector(openPlusSettingsMenuAction), keyEquivalent: "")
        plusSettingsItem.target = self
        menu.addItem(plusSettingsItem)

        let licenseItem = NSMenuItem(title: "Licencia PRO / PLUS…", action: #selector(openLicenseMenuAction), keyEquivalent: "")
        licenseItem.target = self
        menu.addItem(licenseItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Salir de penScreen", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)
    }

    private func createStatusBarTemplateIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            ctx.saveGState()
            ctx.translateBy(x: 9.5, y: 8.5)
            ctx.rotate(by: -.pi / 4.0)
            let body = NSBezierPath(roundedRect: NSRect(x: -5.5, y: -2.2, width: 11.0, height: 4.4), xRadius: 1.5, yRadius: 1.5)
            body.lineWidth = 1.5
            body.stroke()

            ctx.beginPath()
            ctx.move(to: CGPoint(x: -5.5, y: -2.0))
            ctx.addLine(to: CGPoint(x: -8.6, y: 0.0))
            ctx.addLine(to: CGPoint(x: -5.5, y: 2.0))
            ctx.closePath()
            ctx.fillPath()
            ctx.restoreGState()

            ctx.beginPath()
            ctx.move(to: CGPoint(x: 2.5, y: 14.8))
            ctx.addCurve(to: CGPoint(x: 15.2, y: 14.2), control1: CGPoint(x: 6.5, y: 16.5), control2: CGPoint(x: 11.5, y: 12.2))
            ctx.setLineWidth(1.6)
            ctx.strokePath()
            ctx.restoreGState()
            return true
        }
        img.isTemplate = true
        return img
    }

    // MARK: - Global Hotkeys

    private func setupGlobalHotKeys() {
        GlobalHotKeyManager.shared.onAction = { [weak self] action in
            guard let self = self else { return }
            switch action {
            case .toolCursor:
                self.state.selectTool(.cursor)
                self.state.showHUD("Modo Cursor")
            case .toolPen:
                self.state.selectTool(.pen)
                self.state.showHUD("Lápiz")
            case .toolLine:
                self.state.selectTool(.line)
                self.state.showHUD("Línea")
            case .toolRect:
                self.state.selectTool(.rect)
                self.state.showHUD("Rectángulo")
            case .toolCircle:
                self.state.selectTool(.circle)
                self.state.showHUD("Círculo")
            case .toolEraser:
                self.state.selectTool(.eraser)
                self.state.showHUD("Borrador")
            case .toolSpotlight:
                self.state.toggleSpotlight()
            case .toggleVisibility:
                self.state.toggleVisibility()
            case .toggleDashed:
                self.state.toggleDashed()
            case .clearCanvas:
                self.state.clearCanvas()
            case .undo:
                self.state.undo()
            case .cycleBrushSize:
                self.state.cycleBrushSize()
            case .openSettings:
                self.openSettings(tab: 0)
            case .togglePanel:
                self.toggleToolbarPanelAction()
            }
        }

        if AppPreferences.shared.globalHotkeysEnabled {
            GlobalHotKeyManager.shared.registerAll()
        }
    }

    // MARK: - Appearance / Theme Switching (System / Light / Dark)

    private func observeSystemThemeChanges() {
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(systemThemeDidChange),
            name: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil
        )
    }

    @objc private func systemThemeDidChange() {
        DispatchQueue.main.async { [weak self] in
            if AppPreferences.shared.themeMode == .system {
                self?.applyTheme(showFeedback: false)
            }
        }
    }

    private func applyTheme(showFeedback: Bool) {
        let mode = AppPreferences.shared.themeMode
        switch mode {
        case .system:
            NSApp.appearance = nil
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }

        toolbarWindow?.toolbarView.refreshFromState()
        toolbarWindow?.invalidateShadow()
        FloatingTooltipController.shared.refreshAppearance()
        for win in canvasWindows.values {
            win.canvasView.needsDisplay = true
        }
        settingsController?.refreshIfOpen()

        if showFeedback {
            state.showHUD("Tema: \(mode.displayName)")
        }
    }

    private func setThemeMode(_ mode: AppThemeMode) {
        AppPreferences.shared.themeMode = mode
        applyTheme(showFeedback: true)
    }

    @objc private func setThemeSystemAction() { setThemeMode(.system) }
    @objc private func setThemeLightAction() { setThemeMode(.light) }
    @objc private func setThemeDarkAction() { setThemeMode(.dark) }

    private func buildAppearanceSubmenu() -> NSMenu {
        let sub = NSMenu(title: "Apariencia")
        let current = AppPreferences.shared.themeMode
        let entries: [(AppThemeMode, Selector)] = [
            (.system, #selector(setThemeSystemAction)),
            (.light, #selector(setThemeLightAction)),
            (.dark, #selector(setThemeDarkAction)),
        ]
        for (mode, sel) in entries {
            let item = NSMenuItem(title: mode.displayName, action: sel, keyEquivalent: "")
            item.target = self
            item.state = (current == mode) ? .on : .off
            sub.addItem(item)
        }
        return sub
    }

    // MARK: - Settings & License Window

    private func openSettings(tab: Int = 0) {
        if settingsController == nil {
            settingsController = SettingsWindowController(
                state: state,
                onHotkeysUpdated: { enabled in
                    if enabled {
                        GlobalHotKeyManager.shared.registerAll()
                    } else {
                        GlobalHotKeyManager.shared.unregisterAll()
                    }
                },
                onMultiMonitorChanged: { [weak self] in
                    self?.rebuildCanvasWindows()
                },
                onThemeChanged: { [weak self] in
                    self?.applyTheme(showFeedback: true)
                }
            )
        }
        settingsController?.show(selectingTab: tab)
    }

    // MARK: - Screenshot Captures (Full & Region)

    private func captureAnnotatedScreenshot() {
        guard LicenseManager.shared.canUseProFeatures else {
            state.onProGateBlocked?("La captura rápida requiere penScreen PRO.")
            return
        }
        guard let targetScreen = toolbarWindow.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let fullRect = CGRect(origin: .zero, size: targetScreen.frame.size)
        captureRegionScreenshot(viewRect: fullRect, on: targetScreen, prefix: "penScreen")
    }

    private func captureRegionScreenshot(viewRect: CGRect, on screen: NSScreen, prefix: String = "penScreen-region") {
        let displayBounds = CGDisplayBounds(screen.displayID)
        let cgRect = CGRect(
            x: displayBounds.origin.x + viewRect.origin.x,
            y: displayBounds.origin.y + viewRect.origin.y,
            width: viewRect.width,
            height: viewRect.height
        )

        guard let cgImage = CGWindowListCreateImage(
            cgRect,
            .optionOnScreenBelowWindow,
            CGWindowID(toolbarWindow.windowNumber),
            [.bestResolution]
        ) else {
            state.showHUD("No se pudo capturar (verifica permiso de Grabación de pantalla)")
            return
        }

        let nsImage = NSImage(cgImage: cgImage, size: viewRect.size)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([nsImage])

        var savedName: String? = nil
        if AppPreferences.shared.saveScreenshotToDesktop {
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyyMMdd-HHmmss"
            let filename = "\(prefix)-\(fmt.string(from: Date())).png"
            if let url = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first?.appendingPathComponent(filename) {
                let rep = NSBitmapImageRep(cgImage: cgImage)
                if let png = rep.representation(using: .png, properties: [:]) {
                    if (try? png.write(to: url)) != nil {
                        savedName = filename
                    }
                }
            }
        }

        if let name = savedName {
            state.showHUD("Captura copiada y guardada: ~/Desktop/\(name)", duration: 2.4)
        } else {
            state.showHUD("Captura copiada al portapapeles", duration: 2.0)
        }
    }

    // MARK: - Menu Actions

    @objc private func openSettingsMenuAction() { openSettings(tab: 0) }
    @objc private func openPlusSettingsMenuAction() { openSettings(tab: 1) }
    @objc private func openHotkeysMenuAction() { openSettings(tab: 2) }
    @objc private func openLicenseMenuAction() { openSettings(tab: 3) }
    @objc private func undoAction() { state.undo() }
    @objc private func redoAction() { state.redo() }
    @objc private func clearAction() { state.clearCanvas() }
    @objc private func toggleVisibilityAction() { state.toggleVisibility() }
    @objc private func toggleDashedAction() { state.toggleDashed() }
    @objc private func selectCursorTool() { state.selectTool(.cursor) }
    @objc private func selectPenTool() { state.selectTool(.pen) }
    @objc private func selectLineTool() { state.selectTool(.line) }
    @objc private func selectRectTool() { state.selectTool(.rect) }
    @objc private func selectCircleTool() { state.selectTool(.circle) }
    @objc private func selectEraserTool() { state.selectTool(.eraser) }
    @objc private func selectSpotlightTool() { state.toggleSpotlight() }
    @objc private func selectArrowTool() { state.selectTool(.arrow) }
    @objc private func selectHighlighterTool() { state.selectTool(.highlighter) }
    @objc private func selectLaserTool() { state.selectTool(.laser) }
    @objc private func selectStepStampTool() { state.selectTool(.stepStamp) }
    @objc private func cycleBoardAction() { state.cycleBoardMode() }
    @objc private func screenshotAction() { captureAnnotatedScreenshot() }

    // Plus actions
    @objc private func selectTextTool() { state.selectTool(.text) }
    @objc private func selectPixelateTool() { state.selectTool(.pixelate) }
    @objc private func selectMoveTool() { state.selectTool(.selectMove) }
    @objc private func selectCurvedArrowTool() { state.selectTool(.curvedArrow) }
    @objc private func toggleFillAction() { state.toggleShapeFilled() }
    @objc private func toggleFreezeAction() { state.toggleFreezeScreen() }
    @objc private func toggleMagnifierAction() { state.toggleMagnifier() }
    @objc private func togglePresenterHUDAction() { state.togglePresenterHUD() }
    @objc private func toggleBreakTimerAction() { state.toggleBreakTimer() }
    @objc private func selectRegionCaptureTool() { state.selectTool(.regionCapture) }
    @objc private func selectRulerTool() { state.selectTool(.pixelRuler) }
    @objc private func selectEyedropperTool() { state.selectTool(.eyedropper) }

    // Section quick toggles for menu / testing
    @objc private func toggleSectionPro() { toolbarWindow?.toggleSection(.pro) }
    @objc private func toggleSectionTop5() { toolbarWindow?.toggleSection(.plusTop5) }
    @objc private func toggleSectionPresent() { toolbarWindow?.toggleSection(.plusPresent) }
    @objc private func toggleSectionAnnotate() { toolbarWindow?.toggleSection(.plusAnnotate) }
    @objc private func toggleSectionProductive() { toolbarWindow?.toggleSection(.plusProductive) }

    private func setupMenuBar() {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "penScreen")
        appMenu.addItem(withTitle: "Acerca de penScreen", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Ajustes…", action: #selector(openSettingsMenuAction), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)

        let appearanceMenuItem = NSMenuItem(title: "Apariencia", action: nil, keyEquivalent: "")
        appearanceMenuItem.submenu = buildAppearanceSubmenu()
        appMenu.addItem(appearanceMenuItem)

        let plusItem = NSMenuItem(title: "Ajustes Plus…", action: #selector(openPlusSettingsMenuAction), keyEquivalent: "")
        plusItem.target = self
        appMenu.addItem(plusItem)

        let hkItem = NSMenuItem(title: "Atajos Globales…", action: #selector(openHotkeysMenuAction), keyEquivalent: "")
        hkItem.target = self
        appMenu.addItem(hkItem)

        let licenseItem = NSMenuItem(title: "Licencia PRO / PLUS…", action: #selector(openLicenseMenuAction), keyEquivalent: "")
        licenseItem.target = self
        appMenu.addItem(licenseItem)

        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Ocultar penScreen", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Salir de penScreen", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Canvas menu
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Lienzo")
        let undoItem = NSMenuItem(title: "Deshacer", action: #selector(undoAction), keyEquivalent: "z")
        undoItem.target = self
        editMenu.addItem(undoItem)
        let redoItem = NSMenuItem(title: "Rehacer", action: #selector(redoAction), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        redoItem.target = self
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        let clearItem = NSMenuItem(title: "Limpiar pantalla", action: #selector(clearAction), keyEquivalent: "k")
        clearItem.target = self
        editMenu.addItem(clearItem)
        let visItem = NSMenuItem(title: "Mostrar / Ocultar anotaciones", action: #selector(toggleVisibilityAction), keyEquivalent: "v")
        visItem.keyEquivalentModifierMask = [.command, .shift]
        visItem.target = self
        editMenu.addItem(visItem)
        let dashItem = NSMenuItem(title: "Línea sólida / punteada", action: #selector(toggleDashedAction), keyEquivalent: "d")
        dashItem.keyEquivalentModifierMask = [.command, .shift]
        dashItem.target = self
        editMenu.addItem(dashItem)
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // Tools menu
        let toolsMenuItem = NSMenuItem()
        let toolsMenu = NSMenu(title: "Herramientas")
        let basicItems: [(String, Selector, String)] = [
            ("Cursor (Interactuar)", #selector(selectCursorTool), "1"),
            ("Lápiz", #selector(selectPenTool), "2"),
            ("Línea", #selector(selectLineTool), "3"),
            ("Rectángulo", #selector(selectRectTool), "4"),
            ("Círculo", #selector(selectCircleTool), "5"),
            ("Borrador", #selector(selectEraserTool), "6"),
            ("Punto de enfoque (Spotlight)", #selector(selectSpotlightTool), "7"),
            ("Seleccionar y mover objetos", #selector(selectMoveTool), "m"),
        ]
        for (title, sel, key) in basicItems {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: key)
            item.target = self
            toolsMenu.addItem(item)
        }
        toolsMenu.addItem(.separator())
        let proItems: [(String, Selector, String)] = [
            ("Flecha [PRO]", #selector(selectArrowTool), "8"),
            ("Resaltador [PRO]", #selector(selectHighlighterTool), "9"),
            ("Puntero láser efímero [PRO]", #selector(selectLaserTool), "l"),
            ("Sellos numerados ① ② ③ [PRO]", #selector(selectStepStampTool), "n"),
            ("Pizarra instantánea [PRO]", #selector(cycleBoardAction), "b"),
            ("Captura pantalla completa [PRO]", #selector(screenshotAction), "s"),
        ]
        for (title, sel, key) in proItems {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: key)
            item.keyEquivalentModifierMask = [.command, .shift]
            item.target = self
            toolsMenu.addItem(item)
        }
        toolsMenuItem.submenu = toolsMenu
        mainMenu.addItem(toolsMenuItem)

        // Plus menu
        let plusMenuItem = NSMenuItem()
        let plusMenu = NSMenu(title: "Plus")
        let plusActions: [(String, Selector)] = [
            ("Texto rápido en pantalla [PLUS]", #selector(selectTextTool)),
            ("Censura / Pixelado [PLUS]", #selector(selectPixelateTool)),
            ("Flecha curva [PLUS]", #selector(selectCurvedArrowTool)),
            ("Relleno translúcido [PLUS]", #selector(toggleFillAction)),
            ("Congelar pantalla [PLUS]", #selector(toggleFreezeAction)),
            ("Lupa / Zoom en vivo [PLUS]", #selector(toggleMagnifierAction)),
            ("Efectos cursor / clics / teclas [PLUS]", #selector(togglePresenterHUDAction)),
            ("Temporizador de pausa [PLUS]", #selector(toggleBreakTimerAction)),
            ("Captura de región [PLUS]", #selector(selectRegionCaptureTool)),
            ("Regla de píxeles [PLUS]", #selector(selectRulerTool)),
            ("Cuentagotas [PLUS]", #selector(selectEyedropperTool)),
        ]
        for (title, sel) in plusActions {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            item.target = self
            plusMenu.addItem(item)
        }
        plusMenu.addItem(.separator())
        let secToggles: [(String, Selector)] = [
            ("Desplegar sección PRO", #selector(toggleSectionPro)),
            ("Desplegar sección PLUS · Top 5", #selector(toggleSectionTop5)),
            ("Desplegar sección PLUS · Presentación", #selector(toggleSectionPresent)),
            ("Desplegar sección PLUS · Anotación", #selector(toggleSectionAnnotate)),
            ("Desplegar sección PLUS · Productividad", #selector(toggleSectionProductive)),
        ]
        for (title, sel) in secToggles {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            item.target = self
            plusMenu.addItem(item)
        }
        plusMenuItem.submenu = plusMenu
        mainMenu.addItem(plusMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
