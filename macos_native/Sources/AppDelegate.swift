import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let state = AppState()
    private var canvasWindow: CanvasOverlayWindow!
    private var toolbarWindow: ToolbarWindow!
    private var settingsController: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMenuBar()

        let screen = NSScreen.main ?? NSScreen.screens.first!

        canvasWindow = CanvasOverlayWindow(state: state, screen: screen)
        toolbarWindow = ToolbarWindow(state: state, screen: screen)

        state.onStateChanged = { [weak self] in
            guard let self = self else { return }
            self.toolbarWindow.syncWithState(self.state)
            self.canvasWindow.syncWithState(self.state, targetScreen: self.toolbarWindow.screen ?? NSScreen.main)
            if self.state.shouldCaptureCanvasEvents {
                self.canvasWindow.orderFrontRegardless()
                if self.state.activeTool == .spotlight {
                    self.canvasWindow.makeKey()
                }
            }
            self.toolbarWindow.orderFrontRegardless()
        }

        state.onCanvasNeedsRedraw = { [weak self] in
            self?.canvasWindow.canvasView.needsDisplay = true
        }

        state.onProGateBlocked = { [weak self] message in
            self?.state.showHUD(message)
            self?.openSettings(tab: 2)
        }

        toolbarWindow.onScreenChanged = { [weak self] newScreen in
            guard let self = self else { return }
            self.canvasWindow.syncWithState(self.state, targetScreen: newScreen ?? NSScreen.main)
            self.toolbarWindow.orderFrontRegardless()
        }

        toolbarWindow.onOpenSettings = { [weak self] in
            self?.openSettings(tab: 0)
        }

        toolbarWindow.onCaptureScreenshot = { [weak self] in
            self?.captureAnnotatedScreenshot()
        }

        LicenseManager.shared.onLicenseChanged = { [weak self] in
            self?.toolbarWindow.toolbarView.refreshFromState()
        }

        setupGlobalHotKeys()

        canvasWindow.orderFrontRegardless()
        toolbarWindow.makeKeyAndOrderFront(nil)
        toolbarWindow.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        GlobalHotKeyManager.shared.unregisterAll()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        toolbarWindow?.makeKeyAndOrderFront(nil)
        toolbarWindow?.orderFrontRegardless()
        return true
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        let targetScreen = toolbarWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first
        canvasWindow?.syncWithState(state, targetScreen: targetScreen)
        toolbarWindow?.orderFrontRegardless()
    }

    // MARK: - Global Hotkeys (Basic Functions)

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
            }
        }

        if AppPreferences.shared.globalHotkeysEnabled {
            GlobalHotKeyManager.shared.registerAll()
        }
    }

    // MARK: - Settings & License Window

    private func openSettings(tab: Int = 0) {
        if settingsController == nil {
            settingsController = SettingsWindowController(state: state) { enabled in
                if enabled {
                    GlobalHotKeyManager.shared.registerAll()
                } else {
                    GlobalHotKeyManager.shared.unregisterAll()
                }
            }
        }
        settingsController?.show(selectingTab: tab)
    }

    // MARK: - PRO Screenshot Capture with Annotations

    private func captureAnnotatedScreenshot() {
        guard LicenseManager.shared.canUseProFeatures else {
            state.onProGateBlocked?("La captura rápida requiere penScreen PRO.")
            return
        }

        guard let targetScreen = toolbarWindow.screen ?? NSScreen.main ?? NSScreen.screens.first else {
            return
        }

        // Convert AppKit bottom-left screen rect into CoreGraphics top-left display coordinates
        let primaryHeight = NSScreen.screens.first?.frame.height ?? targetScreen.frame.height
        let screenFrame = targetScreen.frame
        let cgRect = CGRect(
            x: screenFrame.origin.x,
            y: primaryHeight - (screenFrame.origin.y + screenFrame.height),
            width: screenFrame.width,
            height: screenFrame.height
        )

        // Capture everything below the floating toolbar (so desktop + our annotations are included, without toolbar)
        guard let cgImage = CGWindowListCreateImage(
            cgRect,
            .optionOnScreenBelowWindow,
            CGWindowID(toolbarWindow.windowNumber),
            [.bestResolution]
        ) else {
            state.showHUD("No se pudo capturar la pantalla (verifica permiso de Grabación de pantalla)")
            return
        }

        let nsImage = NSImage(cgImage: cgImage, size: screenFrame.size)

        // Always copy to clipboard
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([nsImage])

        var savedPathText: String? = nil
        if AppPreferences.shared.saveScreenshotToDesktop {
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyyMMdd-HHmmss"
            let filename = "penScreen-\(fmt.string(from: Date())).png"
            let desktopURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            if let fileURL = desktopURL?.appendingPathComponent(filename) {
                let rep = NSBitmapImageRep(cgImage: cgImage)
                if let pngData = rep.representation(using: .png, properties: [:]) {
                    do {
                        try pngData.write(to: fileURL)
                        savedPathText = filename
                    } catch {
                        savedPathText = nil
                    }
                }
            }
        }

        if let savedName = savedPathText {
            state.showHUD("Captura copiada y guardada: ~/Desktop/\(savedName)", duration: 2.5)
        } else {
            state.showHUD("Captura copiada al portapapeles", duration: 2.0)
        }
    }

    // MARK: - Menu Actions

    @objc private func openSettingsMenuAction() { openSettings(tab: 0) }
    @objc private func openLicenseMenuAction() { openSettings(tab: 2) }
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
    @objc private func increaseSpotlightAction() {
        if state.isSpotlightVisible { state.adjustSpotlightRadius(by: 24.0) }
    }
    @objc private func decreaseSpotlightAction() {
        if state.isSpotlightVisible { state.adjustSpotlightRadius(by: -24.0) }
    }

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

        let licenseItem = NSMenuItem(title: "Licencia PRO (Suscripción / Permanente)…", action: #selector(openLicenseMenuAction), keyEquivalent: "")
        licenseItem.target = self
        appMenu.addItem(licenseItem)

        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Ocultar penScreen", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Salir de penScreen", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Canvas / Edit menu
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
            ("Captura rápida con anotaciones [PRO]", #selector(screenshotAction), "s"),
        ]
        for (title, sel, key) in proItems {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: key)
            item.keyEquivalentModifierMask = [.command, .shift]
            item.target = self
            toolsMenu.addItem(item)
        }

        toolsMenu.addItem(.separator())
        let incSpot = NSMenuItem(title: "Aumentar punto de enfoque", action: #selector(increaseSpotlightAction), keyEquivalent: "+")
        incSpot.target = self
        toolsMenu.addItem(incSpot)
        let decSpot = NSMenuItem(title: "Reducir punto de enfoque", action: #selector(decreaseSpotlightAction), keyEquivalent: "-")
        decSpot.target = self
        toolsMenu.addItem(decSpot)

        toolsMenuItem.submenu = toolsMenu
        mainMenu.addItem(toolsMenuItem)

        NSApp.mainMenu = mainMenu
    }
}
