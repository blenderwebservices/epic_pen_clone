import Cocoa

final class PresenterHUDManager {
    private let state: AppState
    private var globalMonitors: [Any] = []
    private var localMonitors: [Any] = []
    private var animTimer: Timer?

    init(state: AppState) {
        self.state = state
    }

    func start() {
        stop()

        let mouseMask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mouseMask, handler: { [weak self] _ in
            self?.handleMouseMoved()
        }) { globalMonitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: mouseMask, handler: { [weak self] ev in
            self?.handleMouseMoved()
            return ev
        }) { localMonitors.append(m) }

        let clickMask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: clickMask, handler: { [weak self] ev in
            self?.handleClick(isRight: ev.type == .rightMouseDown)
        }) { globalMonitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: clickMask, handler: { [weak self] ev in
            self?.handleClick(isRight: ev.type == .rightMouseDown)
            return ev
        }) { localMonitors.append(m) }

        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown], handler: { [weak self] ev in
            self?.handleKeyDown(ev)
        }) { globalMonitors.append(m) }

        if let m = NSEvent.addLocalMonitorForEvents(matching: [.keyDown], handler: { [weak self] ev in
            self?.handleKeyDown(ev)
            return ev
        }) { localMonitors.append(m) }

        state.presenterMouseScreenPoint = NSEvent.mouseLocation
        state.notifyCanvasOnly()
    }

    func stop() {
        for m in globalMonitors { NSEvent.removeMonitor(m) }
        for m in localMonitors { NSEvent.removeMonitor(m) }
        globalMonitors.removeAll()
        localMonitors.removeAll()
        animTimer?.invalidate()
        animTimer = nil
        state.presenterRipples.removeAll()
        state.presenterKeystroke = nil
        state.notifyCanvasOnly()
    }

    private func handleMouseMoved() {
        guard state.isPresenterHUDEnabled, AppPreferences.shared.presenterCursorHalo else { return }
        state.presenterMouseScreenPoint = NSEvent.mouseLocation
        state.notifyCanvasOnly()
    }

    private func handleClick(isRight: Bool) {
        guard state.isPresenterHUDEnabled, AppPreferences.shared.presenterClickRipples else { return }
        let pt = NSEvent.mouseLocation
        state.presenterMouseScreenPoint = pt
        state.presenterRipples.append(ClickRipple(screenPoint: pt, isRightClick: isRight, startedAt: CACurrentMediaTime()))
        ensureTimer()
        state.notifyCanvasOnly()
    }

    private func handleKeyDown(_ event: NSEvent) {
        guard state.isPresenterHUDEnabled, AppPreferences.shared.presenterKeystrokeHUD else { return }
        let mods = HotKeyFormatting.carbonModifiers(from: event.modifierFlags)
        let keyLabel = HotKeyFormatting.displayString(keyCode: UInt32(event.keyCode), carbonModifiers: mods)
        state.presenterKeystroke = KeystrokeBadge(text: keyLabel, startedAt: CACurrentMediaTime())
        ensureTimer()
        state.notifyCanvasOnly()
    }

    private func ensureTimer() {
        guard animTimer == nil else { return }
        animTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        state.presenterRipples.removeAll { (now - $0.startedAt) > 0.55 }
        if let k = state.presenterKeystroke, (now - k.startedAt) > 1.7 {
            state.presenterKeystroke = nil
        }

        if state.presenterRipples.isEmpty && state.presenterKeystroke == nil {
            animTimer?.invalidate()
            animTimer = nil
        }
        state.notifyCanvasOnly()
    }
}
