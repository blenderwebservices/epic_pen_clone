import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let state = AppState()
    private var canvasWindow: CanvasOverlayWindow!
    private var toolbarWindow: ToolbarWindow!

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
                if self.state.isSpotlightActive {
                    self.canvasWindow.makeKey()
                }
            }
            self.toolbarWindow.orderFrontRegardless()
        }

        state.onCanvasNeedsRedraw = { [weak self] in
            self?.canvasWindow.canvasView.needsDisplay = true
        }

        toolbarWindow.onScreenChanged = { [weak self] newScreen in
            guard let self = self else { return }
            self.canvasWindow.syncWithState(self.state, targetScreen: newScreen ?? NSScreen.main)
            self.toolbarWindow.orderFrontRegardless()
        }

        canvasWindow.orderFrontRegardless()
        toolbarWindow.makeKeyAndOrderFront(nil)
        toolbarWindow.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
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

    // MARK: - Menu Actions

    @objc private func undoAction() { state.undo() }
    @objc private func clearAction() { state.clearCanvas() }
    @objc private func toggleVisibilityAction() { state.toggleVisibility() }
    @objc private func toggleDashedAction() { state.toggleDashed() }
    @objc private func selectCursorTool() { state.activeTool = .cursor }
    @objc private func selectPenTool() { state.activeTool = .pen }
    @objc private func selectLineTool() { state.activeTool = .line }
    @objc private func selectRectTool() { state.activeTool = .rect }
    @objc private func selectCircleTool() { state.activeTool = .circle }
    @objc private func selectEraserTool() { state.activeTool = .eraser }
    @objc private func selectSpotlightTool() {
        state.activeTool = (state.activeTool == .spotlight) ? .cursor : .spotlight
    }
    @objc private func increaseSpotlightAction() {
        if state.isSpotlightActive { state.adjustSpotlightRadius(by: 24.0) }
    }
    @objc private func decreaseSpotlightAction() {
        if state.isSpotlightActive { state.adjustSpotlightRadius(by: -24.0) }
    }

    private func setupMenuBar() {
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Epic Pen Clone")
        appMenu.addItem(withTitle: "About Epic Pen Clone", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Epic Pen Clone", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Epic Pen Clone", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Edit / Canvas menu
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Canvas")
        let undoItem = NSMenuItem(title: "Undo", action: #selector(undoAction), keyEquivalent: "z")
        undoItem.target = self
        editMenu.addItem(undoItem)

        let clearItem = NSMenuItem(title: "Clear Screen", action: #selector(clearAction), keyEquivalent: "k")
        clearItem.target = self
        editMenu.addItem(clearItem)

        editMenu.addItem(.separator())

        let visItem = NSMenuItem(title: "Toggle Visibility", action: #selector(toggleVisibilityAction), keyEquivalent: "v")
        visItem.keyEquivalentModifierMask = [.command, .shift]
        visItem.target = self
        editMenu.addItem(visItem)

        let dashItem = NSMenuItem(title: "Toggle Dashed Line", action: #selector(toggleDashedAction), keyEquivalent: "d")
        dashItem.keyEquivalentModifierMask = [.command, .shift]
        dashItem.target = self
        editMenu.addItem(dashItem)

        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // Tools menu
        let toolsMenuItem = NSMenuItem()
        let toolsMenu = NSMenu(title: "Tools")
        let toolItems: [(String, Selector, String)] = [
            ("Cursor (Interact)", #selector(selectCursorTool), "1"),
            ("Pen", #selector(selectPenTool), "2"),
            ("Line", #selector(selectLineTool), "3"),
            ("Rectangle", #selector(selectRectTool), "4"),
            ("Circle", #selector(selectCircleTool), "5"),
            ("Eraser", #selector(selectEraserTool), "6"),
            ("Punto de enfoque (Spotlight)", #selector(selectSpotlightTool), "7"),
        ]
        for (title, sel, key) in toolItems {
            let item = NSMenuItem(title: title, action: sel, keyEquivalent: key)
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
