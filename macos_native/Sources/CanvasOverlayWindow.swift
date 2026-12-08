import Cocoa

final class CanvasOverlayWindow: NSWindow {
    let displayID: CGDirectDisplayID
    let canvasView: CanvasDrawingView

    init(state: AppState, screen: NSScreen) {
        self.displayID = screen.displayID
        self.canvasView = CanvasDrawingView(state: state, displayID: screen.displayID, frame: NSRect(origin: .zero, size: screen.frame.size))
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        self.isReleasedWhenClosed = false
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        // Place above floating, popUpMenu, statusBar, PiP, and other always-on-top windows
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)) - 2)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        self.acceptsMouseMovedEvents = true
        self.ignoresMouseEvents = !state.shouldCaptureCanvasEvents
        self.contentView = canvasView
    }

    override var canBecomeKey: Bool {
        return !ignoresMouseEvents
    }

    override var canBecomeMain: Bool {
        return false
    }

    func syncWithState(_ state: AppState, targetScreen: NSScreen?) {
        if let screen = targetScreen, self.frame != screen.frame {
            let wasVisible = self.isVisible
            if wasVisible && NSScreen.screensHaveSeparateSpaces {
                self.orderOut(nil)
            }
            self.setFrame(screen.frame, display: true)
            self.canvasView.frame = NSRect(origin: .zero, size: screen.frame.size)
            if wasVisible && NSScreen.screensHaveSeparateSpaces {
                self.orderFrontRegardless()
            }
        }
        let capture = state.shouldCaptureCanvasEvents
        self.ignoresMouseEvents = !capture
        if state.isSpotlightTrackingMouse {
            self.canvasView.syncSpotlightToCurrentMouse()
        }
        if state.activeTool == .magnifier && !state.isMagnifierPinned {
            self.canvasView.syncMagnifierToCurrentMouse()
        }
        if state.activeTool != .text {
            self.canvasView.dismissInlineTextEditor(commit: false)
        }
        self.canvasView.needsDisplay = true
        self.invalidateCursorRects(for: self.canvasView)
    }

    func captureScreenBelow() -> CGImage? {
        let cgRect = CGDisplayBounds(displayID)
        guard !cgRect.isEmpty else { return nil }
        return CGWindowListCreateImage(
            cgRect,
            .optionOnScreenBelowWindow,
            CGWindowID(self.windowNumber),
            [.bestResolution]
        )
    }
}

final class CanvasDrawingView: NSView, NSTextFieldDelegate {
    private let state: AppState
    let displayID: CGDirectDisplayID
    private var trackingArea: NSTrackingArea?
    private var laserTimer: Timer?
    private var activeLaserStrokeIndex: Int?

    // Select & Move drag state
    private var draggingSelectedLastPoint: CGPoint?

    // Inline Text Editor (PLUS)
    private var inlineTextField: NSTextField?
    private var inlineTextPoint: CGPoint?

    // Region capture & pixelate drag start
    private var dragStartPoint: CGPoint?

    private var data: DisplayCanvasData {
        state.canvasData(for: displayID)
    }

    init(state: AppState, displayID: CGDirectDisplayID, frame: NSRect) {
        self.state = state
        self.displayID = displayID
        super.init(frame: frame)
    }

    deinit {
        stopTimers()
    }

    func stopTimers() {
        laserTimer?.invalidate()
        laserTimer = nil
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { return true }
    override var isOpaque: Bool { return false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    private func currentMouseInView() -> CGPoint? {
        guard let win = self.window else { return nil }
        let windowPoint = win.convertPoint(fromScreen: NSEvent.mouseLocation)
        let pt = convert(windowPoint, from: nil)
        return bounds.contains(pt) ? pt : nil
    }

    func syncSpotlightToCurrentMouse() {
        if let pt = currentMouseInView() {
            state.activeDisplayID = displayID
            state.spotlightCenter = pt
        } else if displayID == state.activeDisplayID && state.spotlightCenter == nil {
            state.spotlightCenter = CGPoint(x: bounds.midX, y: bounds.midY)
        }
    }

    func syncMagnifierToCurrentMouse() {
        if let pt = currentMouseInView() {
            state.activeDisplayID = displayID
            state.magnifierCenter = pt
        } else if displayID == state.activeDisplayID && state.magnifierCenter == nil {
            state.magnifierCenter = CGPoint(x: bounds.midX, y: bounds.midY)
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        switch state.activeTool {
        case .cursor, .spotlight, .selectMove:
            addCursorRect(bounds, cursor: .arrow)
        case .text:
            addCursorRect(bounds, cursor: .iBeam)
        default:
            addCursorRect(bounds, cursor: .crosshair)
        }
    }

    // MARK: - Pointer & Scroll Events

    override func mouseEntered(with event: NSEvent) {
        handleCrossDisplayHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        handleCrossDisplayHover(at: convert(event.locationInWindow, from: nil))
    }

    private func handleCrossDisplayHover(at pt: CGPoint) {
        guard bounds.contains(pt) else { return }
        if state.isSpotlightTrackingMouse {
            if state.activeDisplayID != displayID {
                state.activeDisplayID = displayID
            }
            state.spotlightCenter = pt
        }
        if state.activeTool == .magnifier && !state.isMagnifierPinned {
            if state.activeDisplayID != displayID {
                state.activeDisplayID = displayID
            }
            state.magnifierCenter = pt
        }
        if state.activeTool == .eyedropper {
            if state.activeDisplayID != displayID {
                state.activeDisplayID = displayID
            }
            state.eyedropperPoint = pt
            state.eyedropperPreviewColor = sampleColorAt(viewPoint: pt)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if state.isSpotlightVisible {
            state.spotlightShape = state.spotlightShape.toggled
            let label = (state.spotlightShape == .circle) ? "Círculo" : "Rectángulo"
            state.showHUD("Forma de enfoque: \(label)")
            return
        }
        super.rightMouseDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        if state.isMagnifierVisible {
            state.handleMagnifierScroll(event: event)
            return
        }

        let rawDelta: CGFloat
        if event.hasPreciseScrollingDeltas {
            rawDelta = event.scrollingDeltaY * 1.5
        } else {
            let step = (event.scrollingDeltaY != 0) ? event.scrollingDeltaY : event.deltaY
            rawDelta = step * 14.0
        }
        guard rawDelta != 0 else { return }

        if state.isBreakTimerActive {
            state.adjustBreakTimer(minutesDelta: rawDelta > 0 ? 1 : -1)
            return
        }
        if state.isSpotlightVisible {
            if event.modifierFlags.contains(.option) {
                state.adjustSpotlightDim(by: rawDelta * 0.0025)
                state.showHUD("Oscurecimiento: \(Int(round(state.spotlightDimAlpha * 100))) %", duration: 1.0)
            } else {
                state.adjustSpotlightRadius(by: rawDelta)
            }
            return
        }
        super.scrollWheel(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        state.activeDisplayID = displayID
        let point = convert(event.locationInWindow, from: nil)

        if state.isBreakTimerActive {
            state.isBreakTimerPaused.toggle()
            return
        }

        if state.activeTool == .spotlight {
            state.spotlightCenter = point
            state.isSpotlightPinned.toggle()
            state.showHUD(state.isSpotlightPinned
                ? "Foco fijado — selecciona lápiz o flecha para dibujar dentro"
                : "Foco liberado — sigue al cursor")
            return
        }

        if state.activeTool == .magnifier {
            state.activeDisplayID = displayID
            state.magnifierCenter = point
            if !state.isMagnifierPinned {
                // Capture a fresh full snapshot of this display right when pinning so annotations over it stay crisp
                if let overlayWin = window as? CanvasOverlayWindow {
                    data.magnifierSnapshot = overlayWin.captureScreenBelow()
                }
            }
            state.isMagnifierPinned.toggle()
            state.showHUD(state.isMagnifierPinned
                ? "Lupa fijada — selecciona una herramienta para dibujar encima"
                : "Lupa liberada — sigue al cursor en vivo")
            return
        }

        if state.activeTool == .eyedropper {
            if let sampled = sampleColorAt(viewPoint: point) {
                state.activeColor = sampled
                state.eyedropperPoint = nil
                state.eyedropperPreviewColor = nil
                state.showHUD("Color guardado en paleta: \(AppTheme.hexString(from: sampled))")
                state.activeTool = .pen
            }
            return
        }

        if state.activeTool == .text {
            beginInlineTextEntry(at: point)
            return
        }

        if state.activeTool == .selectMove {
            if let idx = hitTestElement(at: point) {
                data.selectedElementIndex = idx
                draggingSelectedLastPoint = point
                window?.makeKey()
            } else {
                data.selectedElementIndex = nil
                draggingSelectedLastPoint = nil
            }
            needsDisplay = true
            return
        }

        if state.activeTool == .regionCapture {
            dragStartPoint = point
            data.regionSelectionRect = CGRect(origin: point, size: .zero)
            needsDisplay = true
            return
        }

        if state.activeTool == .pixelRuler {
            dragStartPoint = point
            data.rulerPoints = [point, point]
            needsDisplay = true
            return
        }

        guard state.isDrawingInteractive else { return }

        if state.activeTool == .stepStamp {
            let num = state.nextStepNumber
            state.nextStepNumber += 1
            let stamp = DrawElement(
                type: .stepStamp,
                points: [point],
                color: state.activeColor,
                strokeWidth: state.brushSize,
                isDashed: false,
                stampNumber: num
            )
            state.commitElement(stamp, on: displayID)
            return
        }

        if state.activeTool == .laser {
            let now = CACurrentMediaTime()
            let stroke = LaserStroke(
                points: [point],
                color: state.activeColor,
                strokeWidth: max(4.0, state.brushSize),
                lastUpdated: now
            )
            data.laserStrokes.append(stroke)
            activeLaserStrokeIndex = data.laserStrokes.count - 1
            ensureLaserTimerRunning()
            needsDisplay = true
            return
        }

        data.currentDrawingElement = DrawElement(
            type: state.activeTool,
            points: [point],
            color: state.activeColor,
            strokeWidth: state.brushSize,
            isDashed: state.isDashed,
            isFilled: state.isShapeFilled,
            fillOpacity: AppPreferences.shared.shapeFillOpacity
        )
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let rawPoint = convert(event.locationInWindow, from: nil)

        if state.activeTool == .spotlight {
            if !state.isSpotlightPinned { state.spotlightCenter = rawPoint }
            return
        }
        if state.activeTool == .magnifier {
            if !state.isMagnifierPinned { state.magnifierCenter = rawPoint }
            return
        }
        if state.activeTool == .eyedropper {
            state.eyedropperPoint = rawPoint
            state.eyedropperPreviewColor = sampleColorAt(viewPoint: rawPoint)
            return
        }
        if state.activeTool == .selectMove {
            if let idx = data.selectedElementIndex, idx < data.drawingElements.count, let last = draggingSelectedLastPoint {
                let dx = rawPoint.x - last.x
                let dy = rawPoint.y - last.y
                for i in 0..<data.drawingElements[idx].points.count {
                    data.drawingElements[idx].points[i].x += dx
                    data.drawingElements[idx].points[i].y += dy
                }
                draggingSelectedLastPoint = rawPoint
                needsDisplay = true
            }
            return
        }
        if state.activeTool == .regionCapture {
            if let start = dragStartPoint {
                data.regionSelectionRect = CGRect(
                    x: min(start.x, rawPoint.x),
                    y: min(start.y, rawPoint.y),
                    width: abs(rawPoint.x - start.x),
                    height: abs(rawPoint.y - start.y)
                )
                needsDisplay = true
            }
            return
        }
        if state.activeTool == .pixelRuler {
            if let start = dragStartPoint {
                data.rulerPoints = [start, rawPoint]
                needsDisplay = true
            }
            return
        }
        if state.activeTool == .laser {
            if let idx = activeLaserStrokeIndex, idx < data.laserStrokes.count {
                data.laserStrokes[idx].points.append(rawPoint)
                data.laserStrokes[idx].lastUpdated = CACurrentMediaTime()
                ensureLaserTimerRunning()
                needsDisplay = true
            }
            return
        }

        guard var element = data.currentDrawingElement else { return }
        let shiftPressed = event.modifierFlags.contains(.shift)

        if element.type == .pen || element.type == .eraser || element.type == .highlighter {
            element.points.append(rawPoint)
        } else if element.type == .curvedArrow {
            let p1 = element.points[0]
            let dx = rawPoint.x - p1.x
            let dy = rawPoint.y - p1.y
            let mid = CGPoint(x: (p1.x + rawPoint.x) * 0.5, y: (p1.y + rawPoint.y) * 0.5)
            let bendDir: CGFloat = shiftPressed ? -1.0 : 1.0
            let ctrl = CGPoint(x: mid.x - dy * 0.25 * bendDir, y: mid.y + dx * 0.25 * bendDir)
            element.points = [p1, ctrl, rawPoint]
        } else {
            let constrained = shiftPressed ? constrainShapePoint(start: element.points[0], current: rawPoint, type: element.type) : rawPoint
            if element.points.count < 2 {
                element.points.append(constrained)
            } else {
                element.points[1] = constrained
            }
        }
        data.currentDrawingElement = element
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if state.activeTool == .spotlight || state.activeTool == .magnifier || state.activeTool == .stepStamp || state.activeTool == .text || state.activeTool == .eyedropper {
            return
        }
        if state.activeTool == .selectMove {
            draggingSelectedLastPoint = nil
            return
        }
        if state.activeTool == .regionCapture {
            if let rect = data.regionSelectionRect, rect.width >= 8, rect.height >= 8, let screen = window?.screen {
                data.regionSelectionRect = nil
                dragStartPoint = nil
                needsDisplay = true
                state.activeTool = .cursor
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                    self?.state.onRegionCaptured?(rect, screen)
                }
            } else {
                data.regionSelectionRect = nil
                dragStartPoint = nil
                needsDisplay = true
            }
            return
        }
        if state.activeTool == .pixelRuler {
            dragStartPoint = nil
            return
        }
        if state.activeTool == .laser {
            activeLaserStrokeIndex = nil
            return
        }

        guard var element = data.currentDrawingElement else { return }
        if element.type == .pixelate && element.points.count >= 2 {
            let p1 = element.points[0]
            let p2 = element.points[1]
            let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            if rect.width >= 6 && rect.height >= 6 {
                element.pixelatedImage = makePixelatedSnapshot(inViewRect: rect)
                state.commitElement(element, on: displayID)
            }
        } else {
            state.commitElement(element, on: displayID)
        }
        data.currentDrawingElement = nil
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        // Escape cancels Break Timer / Inline Text / Ruler / Magnifier / Spotlight and returns to Cursor
        if event.keyCode == 53 {
            if inlineTextField != nil {
                dismissInlineTextEditor(commit: false)
                return
            }
            if state.isBreakTimerActive {
                state.stopBreakTimer()
                return
            }
            data.rulerPoints.removeAll()
            data.regionSelectionRect = nil
            state.isSpotlightPinned = false
            state.isMagnifierPinned = false
            state.activeTool = .cursor
            return
        }

        if state.isBreakTimerActive {
            if event.keyCode == 49 { // Space toggles pause
                state.isBreakTimerPaused.toggle()
                return
            }
            if event.charactersIgnoringModifiers == "+" || event.charactersIgnoringModifiers == "=" || event.keyCode == 126 {
                state.adjustBreakTimer(minutesDelta: 1)
                return
            }
            if event.charactersIgnoringModifiers == "-" || event.keyCode == 125 {
                state.adjustBreakTimer(minutesDelta: -1)
                return
            }
        }

        // Delete selected element in Select & Move mode
        if state.activeTool == .selectMove && (event.keyCode == 51 || event.keyCode == 117) {
            if let idx = data.selectedElementIndex, idx < data.drawingElements.count {
                let removed = data.drawingElements.remove(at: idx)
                data.redoStack.append(removed)
                data.selectedElementIndex = nil
                state.notifyChange()
                return
            }
        }

        if state.isMagnifierVisible {
            if event.keyCode == 126 || event.charactersIgnoringModifiers == "+" || event.charactersIgnoringModifiers == "=" {
                state.stepMagnifierZoom(direction: 1.0)
                return
            }
            if event.keyCode == 125 || event.charactersIgnoringModifiers == "-" {
                state.stepMagnifierZoom(direction: -1.0)
                return
            }
        }

        if state.isSpotlightVisible {
            if event.keyCode == 126 || event.charactersIgnoringModifiers == "+" || event.charactersIgnoringModifiers == "=" {
                state.adjustSpotlightRadius(by: 20.0)
                return
            }
            if event.keyCode == 125 || event.charactersIgnoringModifiers == "-" {
                state.adjustSpotlightRadius(by: -20.0)
                return
            }
            if event.charactersIgnoringModifiers?.lowercased() == "r" {
                state.spotlightShape = state.spotlightShape.toggled
                state.showHUD("Forma de enfoque: \(state.spotlightShape == .circle ? "Círculo" : "Rectángulo")")
                return
            }
        }
        super.keyDown(with: event)
    }

    // MARK: - Inline Text Editor (PLUS)

    private func beginInlineTextEntry(at point: CGPoint) {
        dismissInlineTextEditor(commit: true)
        inlineTextPoint = point

        let fontSize = AppPreferences.shared.textFontSize
        let field = NSTextField(frame: NSRect(x: point.x, y: point.y - fontSize * 0.65, width: 280, height: fontSize + 14))
        field.font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        field.textColor = state.activeColor
        field.backgroundColor = NSColor(srgbRed: 0.10, green: 0.11, blue: 0.13, alpha: 0.88)
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.placeholderString = "Escribe y pulsa Enter…"
        field.delegate = self
        addSubview(field)
        inlineTextField = field
        window?.makeKey()
        window?.makeFirstResponder(field)
    }

    func dismissInlineTextEditor(commit: Bool) {
        guard let field = inlineTextField else { return }
        let trimmed = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let origin = inlineTextPoint ?? field.frame.origin
        field.removeFromSuperview()
        inlineTextField = nil
        inlineTextPoint = nil

        if commit && !trimmed.isEmpty {
            let elem = DrawElement(
                type: .text,
                points: [origin],
                color: state.activeColor,
                strokeWidth: state.brushSize,
                isDashed: false,
                text: trimmed,
                fontSize: AppPreferences.shared.textFontSize
            )
            state.commitElement(elem, on: displayID)
        }
        needsDisplay = true
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            dismissInlineTextEditor(commit: true)
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            dismissInlineTextEditor(commit: false)
            return true
        }
        return false
    }

    // MARK: - Pixelation & Color Sampling (Pure CoreGraphics, Zero Metal)

    private func cgScreenRect(forViewRect rect: CGRect) -> CGRect? {
        let displayBounds = CGDisplayBounds(displayID)
        guard !displayBounds.isEmpty else { return nil }
        return CGRect(
            x: displayBounds.origin.x + rect.origin.x,
            y: displayBounds.origin.y + rect.origin.y,
            width: rect.width,
            height: rect.height
        )
    }

    private func makePixelatedSnapshot(inViewRect rect: CGRect) -> CGImage? {
        guard let cgRect = cgScreenRect(forViewRect: rect), let win = window else { return nil }
        guard let raw = CGWindowListCreateImage(
            cgRect,
            .optionOnScreenBelowWindow,
            CGWindowID(win.windowNumber),
            [.bestResolution]
        ) else { return nil }

        let block = max(6, AppPreferences.shared.pixelateBlockSize)
        let smallW = max(2, Int(rect.width) / block)
        let smallH = max(2, Int(rect.height) / block)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        guard let smallCtx = CGContext(
            data: nil,
            width: smallW,
            height: smallH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return raw }

        smallCtx.interpolationQuality = .low
        smallCtx.draw(raw, in: CGRect(x: 0, y: 0, width: smallW, height: smallH))
        guard let downscaled = smallCtx.makeImage() else { return raw }

        let outW = max(smallW, Int(rect.width))
        let outH = max(smallH, Int(rect.height))
        guard let upCtx = CGContext(
            data: nil,
            width: outW,
            height: outH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return downscaled }

        upCtx.interpolationQuality = .none
        upCtx.draw(downscaled, in: CGRect(x: 0, y: 0, width: outW, height: outH))
        return upCtx.makeImage() ?? downscaled
    }

    private func sampleColorAt(viewPoint: CGPoint) -> NSColor? {
        let sampleRect = CGRect(x: viewPoint.x, y: viewPoint.y, width: 1, height: 1)
        guard let cgRect = cgScreenRect(forViewRect: sampleRect), let win = window else { return nil }
        guard let img = CGWindowListCreateImage(
            cgRect,
            .optionOnScreenBelowWindow,
            CGWindowID(win.windowNumber),
            [.nominalResolution]
        ) else { return nil }

        var pixel: [UInt8] = [0, 0, 0, 255]
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return NSColor(
            srgbRed: CGFloat(pixel[0]) / 255.0,
            green: CGFloat(pixel[1]) / 255.0,
            blue: CGFloat(pixel[2]) / 255.0,
            alpha: 1.0
        )
    }

    // MARK: - Selection Hit-Testing

    private func boundingBox(of element: DrawElement) -> CGRect {
        guard !element.points.isEmpty else { return .zero }
        switch element.type {
        case .circle:
            if element.points.count >= 2 {
                let c = element.points[0]
                let r = hypot(element.points[1].x - c.x, element.points[1].y - c.y)
                return CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
            }
        case .stepStamp:
            let c = element.points[0]
            let r = max(16.0, 12.0 + element.strokeWidth * 0.7)
            return CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        case .text:
            let origin = element.points[0]
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: element.fontSize, weight: .bold)]
            let sz = ((element.text ?? "") as NSString).size(withAttributes: attrs)
            return CGRect(x: origin.x - 10, y: origin.y - sz.height * 0.5 - 6, width: sz.width + 20, height: sz.height + 12)
        default:
            break
        }
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        for p in element.points {
            minX = min(minX, p.x)
            minY = min(minY, p.y)
            maxX = max(maxX, p.x)
            maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: max(12, maxX - minX), height: max(12, maxY - minY))
    }

    private func hitTestElement(at point: CGPoint) -> Int? {
        for i in stride(from: data.drawingElements.count - 1, through: 0, by: -1) {
            let elem = data.drawingElements[i]
            if elem.type == .eraser { continue }
            let box = boundingBox(of: elem).insetBy(dx: -12, dy: -12)
            if box.contains(point) {
                return i
            }
        }
        return nil
    }

    private func constrainShapePoint(start: CGPoint, current: CGPoint, type: DrawType) -> CGPoint {
        let dx = current.x - start.x
        let dy = current.y - start.y
        switch type {
        case .line, .arrow:
            let dist = hypot(dx, dy)
            guard dist > 0 else { return current }
            let angle = atan2(dy, dx)
            let snapped = (angle / (.pi / 4.0)).rounded() * (.pi / 4.0)
            return CGPoint(x: start.x + cos(snapped) * dist, y: start.y + sin(snapped) * dist)
        case .rect, .pixelate:
            let side = max(abs(dx), abs(dy))
            return CGPoint(x: start.x + (dx >= 0 ? side : -side), y: start.y + (dy >= 0 ? side : -side))
        default:
            return current
        }
    }

    // MARK: - Laser Fade Timer

    private func ensureLaserTimerRunning() {
        guard laserTimer == nil else { return }
        laserTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tickLaserFade()
        }
    }

    private func tickLaserFade() {
        let now = CACurrentMediaTime()
        let duration = AppPreferences.shared.laserFadeDuration
        let beforeCount = data.laserStrokes.count
        data.laserStrokes.removeAll { (now - $0.lastUpdated) > duration }

        if data.laserStrokes.isEmpty {
            laserTimer?.invalidate()
            laserTimer = nil
            activeLaserStrokeIndex = nil
            if beforeCount > 0 { needsDisplay = true }
        } else {
            needsDisplay = true
        }
    }

    // MARK: - CoreGraphics Rendering Pipeline

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(dirtyRect)

        // 0. PLUS: Frozen screen snapshot background
        if state.isScreenFrozen, let frozen = data.frozenImage {
            ctx.saveGState()
            // Flip CGImage back upright inside our flipped NSView
            ctx.translateBy(x: 0, y: bounds.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(frozen, in: bounds)
            ctx.restoreGState()

            // Subtle purple frozen frame border
            ctx.saveGState()
            ctx.setStrokeColor(AppTheme.plusPurple.withAlphaComponent(0.65).cgColor)
            ctx.setLineWidth(4.0)
            ctx.stroke(bounds.insetBy(dx: 2, dy: 2))
            ctx.restoreGState()
        }

        // 1. PRO: Whiteboard / Blackboard background
        drawBoardBackgroundIfNeeded(in: ctx)

        // 2. PLUS: Live Magnifier lens (drawn below annotations so user can draw over zoomed area when pinned!)
        if state.isMagnifierVisible && displayID == state.activeDisplayID {
            drawMagnifierLens(in: ctx)
        }

        // 3. Persistent annotations (with transparency layer for eraser BlendMode.clear)
        if state.isCanvasVisible && (!data.drawingElements.isEmpty || data.currentDrawingElement != nil) {
            ctx.saveGState()
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)

            for (idx, element) in data.drawingElements.enumerated() {
                drawElement(element, in: ctx)
                if state.activeTool == .selectMove && data.selectedElementIndex == idx {
                    drawSelectionBox(for: element, in: ctx)
                }
            }
            if let current = data.currentDrawingElement {
                drawElement(current, in: ctx)
            }

            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }

        // 4. PRO: Laser fading strokes
        if !data.laserStrokes.isEmpty {
            drawLaserStrokes(in: ctx)
        }

        // 5. Spotlight ("Punto de enfoque")
        if state.isSpotlightVisible && displayID == state.activeDisplayID {
            drawSpotlightOverlay(in: ctx)
        }

        // 6. PLUS: Pixel Ruler
        if data.rulerPoints.count == 2 {
            drawPixelRuler(from: data.rulerPoints[0], to: data.rulerPoints[1], in: ctx)
        }

        // 7. PLUS: Region Capture marquee
        if let selRect = data.regionSelectionRect {
            drawRegionSelection(selRect, in: ctx)
        }

        // 8. PLUS: Eyedropper loupe
        if state.activeTool == .eyedropper && displayID == state.activeDisplayID, let ep = state.eyedropperPoint, let color = state.eyedropperPreviewColor {
            drawEyedropperPreview(at: ep, color: color, in: ctx)
        }

        // 9. PLUS: Presenter HUD (Halo + Click Ripples + Keystrokes)
        if state.isPresenterHUDEnabled {
            drawPresenterHUD(in: ctx)
        }

        // 10. PLUS: Break Timer full presentation overlay
        if state.isBreakTimerActive {
            drawBreakTimerOverlay(in: ctx)
        }

        // 11. Transient HUD toast
        if let message = state.hudMessage, (displayID == state.activeDisplayID || !AppPreferences.shared.multiMonitorEnabled) {
            drawHUDToast(message, in: ctx)
        }
    }

    private func drawBoardBackgroundIfNeeded(in ctx: CGContext) {
        guard state.boardMode != .transparent else { return }
        ctx.saveGState()
        let bgColor: NSColor
        let gridColor: NSColor
        switch state.boardMode {
        case .darkBoard:
            bgColor = NSColor(srgbRed: 0x16 / 255.0, green: 0x19 / 255.0, blue: 0x1E / 255.0, alpha: 0.96)
            gridColor = NSColor.white.withAlphaComponent(0.05)
        case .whiteBoard:
            bgColor = NSColor(srgbRed: 0xFA / 255.0, green: 0xFA / 255.0, blue: 0xFC / 255.0, alpha: 0.97)
            gridColor = NSColor.black.withAlphaComponent(0.05)
        case .transparent:
            ctx.restoreGState()
            return
        }
        ctx.setFillColor(bgColor.cgColor)
        ctx.fill(bounds)

        ctx.setStrokeColor(gridColor.cgColor)
        ctx.setLineWidth(1.0)
        let step: CGFloat = 40.0
        var x: CGFloat = step
        while x < bounds.width {
            ctx.move(to: CGPoint(x: x, y: 0))
            ctx.addLine(to: CGPoint(x: x, y: bounds.height))
            x += step
        }
        var y: CGFloat = step
        while y < bounds.height {
            ctx.move(to: CGPoint(x: 0, y: y))
            ctx.addLine(to: CGPoint(x: bounds.width, y: y))
            y += step
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawElement(_ element: DrawElement, in ctx: CGContext) {
        guard !element.points.isEmpty else { return }
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        if element.type == .eraser {
            ctx.setBlendMode(.clear)
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setLineWidth(element.strokeWidth * 3.0)
        } else if element.type == .highlighter {
            ctx.setBlendMode(.normal)
            ctx.setStrokeColor(element.color.withAlphaComponent(0.36).cgColor)
            ctx.setFillColor(element.color.withAlphaComponent(0.36).cgColor)
            ctx.setLineWidth(max(14.0, element.strokeWidth * 3.2))
        } else {
            ctx.setBlendMode(.normal)
            ctx.setStrokeColor(element.color.cgColor)
            ctx.setFillColor(element.color.cgColor)
            ctx.setLineWidth(element.strokeWidth)
            if element.isDashed && element.type != .stepStamp && element.type != .text && element.type != .pixelate {
                let pattern: [CGFloat] = (element.type == .pen) ? [10, 8] : [12, 10]
                ctx.setLineDash(phase: 0, lengths: pattern)
            }
        }

        switch element.type {
        case .pen, .eraser, .highlighter:
            if element.points.count == 1 {
                let p = element.points[0]
                let w: CGFloat = (element.type == .eraser) ? element.strokeWidth * 3.0 : (element.type == .highlighter ? max(14.0, element.strokeWidth * 3.2) : element.strokeWidth)
                let r = w * 0.5
                ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            } else {
                ctx.beginPath()
                ctx.move(to: element.points[0])
                for p in element.points.dropFirst() { ctx.addLine(to: p) }
                ctx.strokePath()
            }

        case .line:
            guard element.points.count >= 2 else { break }
            ctx.beginPath()
            ctx.move(to: element.points[0])
            ctx.addLine(to: element.points[1])
            ctx.strokePath()

        case .arrow:
            guard element.points.count >= 2 else { break }
            drawArrow(from: element.points[0], to: element.points[1], strokeWidth: element.strokeWidth, in: ctx)

        case .curvedArrow:
            guard element.points.count >= 3 else { break }
            drawCurvedArrow(start: element.points[0], control: element.points[1], end: element.points[2], strokeWidth: element.strokeWidth, in: ctx)

        case .rect:
            guard element.points.count >= 2 else { break }
            let p1 = element.points[0]
            let p2 = element.points[1]
            let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            if element.isFilled {
                ctx.setFillColor(element.color.withAlphaComponent(element.fillOpacity).cgColor)
                ctx.fill(rect)
            }
            ctx.stroke(rect)

        case .circle:
            guard element.points.count >= 2 else { break }
            let c = element.points[0]
            let r = hypot(element.points[1].x - c.x, element.points[1].y - c.y)
            let rect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
            if element.isFilled {
                ctx.setFillColor(element.color.withAlphaComponent(element.fillOpacity).cgColor)
                ctx.fillEllipse(in: rect)
            }
            ctx.strokeEllipse(in: rect)

        case .stepStamp:
            drawStepStamp(number: element.stampNumber ?? 1, at: element.points[0], color: element.color, strokeWidth: element.strokeWidth, in: ctx)

        case .text:
            drawTextBadge(element.text ?? "", at: element.points[0], color: element.color, fontSize: element.fontSize, in: ctx)

        case .pixelate:
            guard element.points.count >= 2 else { break }
            let p1 = element.points[0]
            let p2 = element.points[1]
            let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
            if let img = element.pixelatedImage {
                ctx.saveGState()
                let clip = CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil)
                ctx.addPath(clip)
                ctx.clip()
                ctx.translateBy(x: rect.minX, y: rect.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(img, in: CGRect(origin: .zero, size: rect.size))
                ctx.restoreGState()
            } else {
                // Live preview while dragging (or privacy fallback)
                ctx.setFillColor(NSColor(srgbRed: 0.12, green: 0.13, blue: 0.16, alpha: 0.85).cgColor)
                ctx.fill(rect)
                ctx.setStrokeColor(AppTheme.plusPurple.cgColor)
                ctx.setLineWidth(1.5)
                ctx.setLineDash(phase: 0, lengths: [6, 4])
                ctx.stroke(rect)
            }

        default:
            break
        }
        ctx.restoreGState()
    }

    private func drawSelectionBox(for element: DrawElement, in ctx: CGContext) {
        let box = boundingBox(of: element).insetBy(dx: -6, dy: -6)
        ctx.saveGState()
        ctx.setStrokeColor(AppTheme.accent.cgColor)
        ctx.setLineWidth(1.5)
        ctx.setLineDash(phase: 0, lengths: [5, 4])
        ctx.stroke(box)
        ctx.restoreGState()
    }

    private func drawArrow(from start: CGPoint, to end: CGPoint, strokeWidth: CGFloat, in ctx: CGContext) {
        let length = hypot(end.x - start.x, end.y - start.y)
        guard length > 2.0 else { return }
        let angle = atan2(end.y - start.y, end.x - start.x)
        let headLength = min(length * 0.45, max(14.0, strokeWidth * 3.6))
        let headAngle: CGFloat = .pi / 6.5

        let shaftEnd = CGPoint(x: end.x - cos(angle) * (headLength * 0.55), y: end.y - sin(angle) * (headLength * 0.55))
        ctx.beginPath()
        ctx.move(to: start)
        ctx.addLine(to: shaftEnd)
        ctx.strokePath()

        ctx.setLineDash(phase: 0, lengths: [])
        let w1 = CGPoint(x: end.x - headLength * cos(angle - headAngle), y: end.y - headLength * sin(angle - headAngle))
        let w2 = CGPoint(x: end.x - headLength * cos(angle + headAngle), y: end.y - headLength * sin(angle + headAngle))
        ctx.beginPath()
        ctx.move(to: end)
        ctx.addLine(to: w1)
        ctx.addLine(to: w2)
        ctx.closePath()
        ctx.fillPath()
    }

    private func drawCurvedArrow(start: CGPoint, control: CGPoint, end: CGPoint, strokeWidth: CGFloat, in ctx: CGContext) {
        let dist = hypot(end.x - start.x, end.y - start.y)
        guard dist > 4.0 else { return }

        ctx.beginPath()
        ctx.move(to: start)
        ctx.addQuadCurve(to: end, control: control)
        ctx.strokePath()

        // Tangent at t = 1 is (end - control)
        let angle = atan2(end.y - control.y, end.x - control.x)
        let headLength = min(dist * 0.42, max(14.0, strokeWidth * 3.6))
        let headAngle: CGFloat = .pi / 6.5

        ctx.setLineDash(phase: 0, lengths: [])
        let w1 = CGPoint(x: end.x - headLength * cos(angle - headAngle), y: end.y - headLength * sin(angle - headAngle))
        let w2 = CGPoint(x: end.x - headLength * cos(angle + headAngle), y: end.y - headLength * sin(angle + headAngle))
        ctx.beginPath()
        ctx.move(to: end)
        ctx.addLine(to: w1)
        ctx.addLine(to: w2)
        ctx.closePath()
        ctx.fillPath()
    }

    private func drawStepStamp(number: Int, at center: CGPoint, color: NSColor, strokeWidth: CGFloat, in ctx: CGContext) {
        let radius = max(14.0, min(28.0, 12.0 + strokeWidth * 0.7))
        let badgeRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -2), blur: 6.0, color: NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: badgeRect)

        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
        ctx.setLineWidth(2.0)
        ctx.strokeEllipse(in: badgeRect)

        let textColor: NSColor
        if let srgb = color.usingColorSpace(.sRGB) {
            let lum = 0.299 * srgb.redComponent + 0.587 * srgb.greenComponent + 0.114 * srgb.blueComponent
            textColor = (lum > 0.72) ? NSColor(srgbRed: 0.12, green: 0.14, blue: 0.18, alpha: 1.0) : .white
        } else {
            textColor = .white
        }

        let str = "\(number)" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: radius * 1.05, weight: .bold),
            .foregroundColor: textColor,
        ]
        let sz = str.size(withAttributes: attrs)
        str.draw(at: CGPoint(x: center.x - sz.width * 0.5, y: center.y - sz.height * 0.5), withAttributes: attrs)
        ctx.restoreGState()
    }

    private func drawTextBadge(_ text: String, at origin: CGPoint, color: NSColor, fontSize: CGFloat, in ctx: CGContext) {
        guard !text.isEmpty else { return }
        ctx.saveGState()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: color,
        ]
        let ns = text as NSString
        let sz = ns.size(withAttributes: attrs)
        let pillRect = CGRect(x: origin.x - 10, y: origin.y - sz.height * 0.5 - 6, width: sz.width + 20, height: sz.height + 12)

        let pill = NSBezierPath(roundedRect: pillRect, xRadius: 8, yRadius: 8)
        NSColor(srgbRed: 0.10, green: 0.11, blue: 0.14, alpha: 0.80).setFill()
        pill.fill()
        color.withAlphaComponent(0.45).setStroke()
        pill.lineWidth = 1.2
        pill.stroke()

        ns.draw(at: CGPoint(x: origin.x, y: origin.y - sz.height * 0.5), withAttributes: attrs)
        ctx.restoreGState()
    }

    private func drawLaserStrokes(in ctx: CGContext) {
        let now = CACurrentMediaTime()
        let duration = AppPreferences.shared.laserFadeDuration
        for stroke in data.laserStrokes {
            guard !stroke.points.isEmpty else { continue }
            let progress = min(1.0, max(0, now - stroke.lastUpdated) / duration)
            let alpha = CGFloat(pow(1.0 - progress, 1.5))
            guard alpha > 0.01 else { continue }

            ctx.saveGState()
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            let path = CGMutablePath()
            if stroke.points.count == 1 {
                path.move(to: stroke.points[0])
                path.addLine(to: CGPoint(x: stroke.points[0].x + 0.5, y: stroke.points[0].y + 0.5))
            } else {
                path.move(to: stroke.points[0])
                for p in stroke.points.dropFirst() { path.addLine(to: p) }
            }

            ctx.setStrokeColor(stroke.color.withAlphaComponent(alpha * 0.35).cgColor)
            ctx.setLineWidth(stroke.strokeWidth * 3.0)
            ctx.addPath(path)
            ctx.strokePath()

            ctx.setStrokeColor(stroke.color.withAlphaComponent(alpha * 0.90).cgColor)
            ctx.setLineWidth(stroke.strokeWidth * 1.35)
            ctx.addPath(path)
            ctx.strokePath()

            ctx.setStrokeColor(NSColor.white.withAlphaComponent(alpha * 0.92).cgColor)
            ctx.setLineWidth(max(1.5, stroke.strokeWidth * 0.45))
            ctx.addPath(path)
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    private func drawMagnifierLens(in ctx: CGContext) {
        let center = state.magnifierCenter ?? CGPoint(x: bounds.midX, y: bounds.midY)
        let radius = AppPreferences.shared.magnifierRadius
        let zoom = state.magnifierZoom
        let lensRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 14, color: NSColor.black.withAlphaComponent(0.45).cgColor)
        let circlePath = CGPath(ellipseIn: lensRect, transform: nil)
        ctx.addPath(circlePath)
        ctx.setFillColor(NSColor(srgbRed: 0.12, green: 0.13, blue: 0.15, alpha: 1.0).cgColor)
        ctx.fillPath()

        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.addPath(circlePath)
        ctx.clip()

        let sampleViewW = lensRect.width / zoom
        let sampleViewH = lensRect.height / zoom
        let sampleViewRect = CGRect(
            x: center.x - sampleViewW * 0.5,
            y: center.y - sampleViewH * 0.5,
            width: sampleViewW,
            height: sampleViewH
        )

        var renderedLive = false
        if !state.isMagnifierPinned, let win = window, let cgPatchRect = cgScreenRect(forViewRect: sampleViewRect) {
            if let livePatch = CGWindowListCreateImage(
                cgPatchRect,
                .optionOnScreenBelowWindow,
                CGWindowID(win.windowNumber),
                [.bestResolution]
            ) {
                ctx.saveGState()
                ctx.translateBy(x: lensRect.minX, y: lensRect.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.interpolationQuality = .high
                ctx.draw(livePatch, in: CGRect(origin: .zero, size: lensRect.size))
                ctx.restoreGState()
                renderedLive = true
            }
        }

        if !renderedLive, let snap = data.magnifierSnapshot ?? data.frozenImage {
            let scaleX = CGFloat(snap.width) / max(1, bounds.width)
            let scaleY = CGFloat(snap.height) / max(1, bounds.height)
            let srcRect = CGRect(
                x: sampleViewRect.origin.x * scaleX,
                y: sampleViewRect.origin.y * scaleY,
                width: sampleViewRect.width * scaleX,
                height: sampleViewRect.height * scaleY
            )
            if let cropped = snap.cropping(to: srcRect) {
                ctx.saveGState()
                ctx.translateBy(x: lensRect.minX, y: lensRect.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.interpolationQuality = .high
                ctx.draw(cropped, in: CGRect(origin: .zero, size: lensRect.size))
                ctx.restoreGState()
            }
        }
        ctx.restoreGState()

        // Outer ring & zoom readout pill
        ctx.saveGState()
        ctx.setStrokeColor((state.isMagnifierPinned ? AppTheme.proGold : AppTheme.plusPurple).cgColor)
        ctx.setLineWidth(3.0)
        ctx.strokeEllipse(in: lensRect)

        let zoomLabel = state.formattedMagnifierZoom as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .bold),
            .foregroundColor: NSColor.white,
        ]
        let sz = zoomLabel.size(withAttributes: attrs)
        let pill = CGRect(x: center.x - sz.width * 0.5 - 8, y: lensRect.maxY - 24, width: sz.width + 16, height: 18)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 9, yRadius: 9).fill()
        zoomLabel.draw(at: CGPoint(x: pill.minX + 8, y: pill.minY + 2), withAttributes: attrs)
        ctx.restoreGState()
    }

    private func drawSpotlightOverlay(in ctx: CGContext) {
        let center = state.spotlightCenter ?? CGPoint(x: bounds.midX, y: bounds.midY)
        let radius = state.spotlightRadius

        ctx.saveGState()
        let maskPath = CGMutablePath()
        maskPath.addRect(bounds)

        let cutoutPath: CGPath
        switch state.spotlightShape {
        case .circle:
            cutoutPath = CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2), transform: nil)
        case .roundedRect:
            let w = radius * 2.6
            let h = radius * 1.5
            cutoutPath = CGPath(roundedRect: CGRect(x: center.x - w * 0.5, y: center.y - h * 0.5, width: w, height: h), cornerWidth: 20, cornerHeight: 20, transform: nil)
        }

        maskPath.addPath(cutoutPath)
        ctx.addPath(maskPath)
        ctx.setFillColor(NSColor.black.withAlphaComponent(state.spotlightDimAlpha).cgColor)
        ctx.fillPath(using: .evenOdd)

        let ringColor = state.isSpotlightPinned ? AppTheme.proGold.withAlphaComponent(0.70) : NSColor.white.withAlphaComponent(0.32)
        ctx.addPath(cutoutPath)
        ctx.setStrokeColor(ringColor.cgColor)
        ctx.setLineWidth(state.isSpotlightPinned ? 2.0 : 1.5)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawPixelRuler(from p1: CGPoint, to p2: CGPoint, in ctx: CGContext) {
        ctx.saveGState()
        let dx = abs(p2.x - p1.x)
        let dy = abs(p2.y - p1.y)
        let dist = hypot(dx, dy)
        let angle = atan2(p2.y - p1.y, p2.x - p1.x) * 180.0 / .pi

        let box = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: dx, height: dy)
        ctx.setStrokeColor(AppTheme.accent.withAlphaComponent(0.45).cgColor)
        ctx.setLineWidth(1.0)
        ctx.setLineDash(phase: 0, lengths: [4, 4])
        ctx.stroke(box)

        ctx.setLineDash(phase: 0, lengths: [])
        ctx.setStrokeColor(AppTheme.plusPurple.cgColor)
        ctx.setLineWidth(2.0)
        ctx.beginPath()
        ctx.move(to: p1)
        ctx.addLine(to: p2)
        ctx.strokePath()

        ctx.setFillColor(AppTheme.plusPurple.cgColor)
        ctx.fillEllipse(in: CGRect(x: p1.x - 4, y: p1.y - 4, width: 8, height: 8))
        ctx.fillEllipse(in: CGRect(x: p2.x - 4, y: p2.y - 4, width: 8, height: 8))

        let label = String(format: "%d × %d px  |  %.0f px  (%.0f°)", Int(round(dx)), Int(round(dy)), dist, abs(angle)) as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .bold),
            .foregroundColor: NSColor.white,
        ]
        let sz = label.size(withAttributes: attrs)
        let mid = CGPoint(x: (p1.x + p2.x) * 0.5, y: (p1.y + p2.y) * 0.5 - 24)
        let pill = CGRect(x: mid.x - sz.width * 0.5 - 10, y: mid.y - sz.height * 0.5 - 5, width: sz.width + 20, height: sz.height + 10)
        NSColor(srgbRed: 0.12, green: 0.10, blue: 0.18, alpha: 0.92).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 8, yRadius: 8).fill()
        AppTheme.plusPurple.setStroke()
        NSBezierPath(roundedRect: pill, xRadius: 8, yRadius: 8).stroke()
        label.draw(at: CGPoint(x: pill.minX + 10, y: pill.minY + 5), withAttributes: attrs)
        ctx.restoreGState()
    }

    private func drawRegionSelection(_ rect: CGRect, in ctx: CGContext) {
        ctx.saveGState()
        let mask = CGMutablePath()
        mask.addRect(bounds)
        mask.addRect(rect)
        ctx.addPath(mask)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.45).cgColor)
        ctx.fillPath(using: .evenOdd)

        ctx.setStrokeColor(AppTheme.plusPurple.cgColor)
        ctx.setLineWidth(2.0)
        ctx.stroke(rect)

        let text = "\(Int(round(rect.width))) × \(Int(round(rect.height))) px" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .bold),
            .foregroundColor: NSColor.white,
        ]
        let sz = text.size(withAttributes: attrs)
        let pill = CGRect(x: rect.minX, y: max(8, rect.minY - 28), width: sz.width + 16, height: 22)
        NSColor.black.withAlphaComponent(0.8).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 6, yRadius: 6).fill()
        text.draw(at: CGPoint(x: pill.minX + 8, y: pill.minY + 3), withAttributes: attrs)
        ctx.restoreGState()
    }

    private func drawEyedropperPreview(at point: CGPoint, color: NSColor, in ctx: CGContext) {
        ctx.saveGState()
        let hex = AppTheme.hexString(from: color) as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .bold),
            .foregroundColor: NSColor.white,
        ]
        let sz = hex.size(withAttributes: attrs)
        let pillW = sz.width + 38
        let pillH: CGFloat = 28
        let pillX = min(bounds.width - pillW - 10, point.x + 18)
        let pillY = max(10, point.y - 36)
        let pillRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)

        NSColor(srgbRed: 0.12, green: 0.13, blue: 0.15, alpha: 0.94).setFill()
        NSBezierPath(roundedRect: pillRect, xRadius: 14, yRadius: 14).fill()
        NSColor.white.withAlphaComponent(0.25).setStroke()
        NSBezierPath(roundedRect: pillRect, xRadius: 14, yRadius: 14).stroke()

        let swatch = CGRect(x: pillRect.minX + 6, y: pillRect.minY + 5, width: 18, height: 18)
        color.setFill()
        NSBezierPath(ovalIn: swatch).fill()
        NSColor.white.setStroke()
        NSBezierPath(ovalIn: swatch).stroke()

        hex.draw(at: CGPoint(x: swatch.maxX + 8, y: pillRect.minY + 6), withAttributes: attrs)
        ctx.restoreGState()
    }

    private func drawPresenterHUD(in ctx: CGContext) {
        guard let win = window else { return }
        let prefs = AppPreferences.shared

        // 1. Cursor Halo
        if prefs.presenterCursorHalo {
            let winPt = win.convertPoint(fromScreen: state.presenterMouseScreenPoint)
            let localPt = convert(winPt, from: nil)
            if bounds.contains(localPt) {
                ctx.saveGState()
                let r: CGFloat = 22.0
                let haloRect = CGRect(x: localPt.x - r, y: localPt.y - r, width: r * 2, height: r * 2)
                ctx.setFillColor(AppTheme.proGold.withAlphaComponent(0.22).cgColor)
                ctx.fillEllipse(in: haloRect)
                ctx.setStrokeColor(AppTheme.proGold.withAlphaComponent(0.75).cgColor)
                ctx.setLineWidth(2.0)
                ctx.strokeEllipse(in: haloRect)
                ctx.restoreGState()
            }
        }

        // 2. Animated Click Ripples
        if prefs.presenterClickRipples {
            let now = CACurrentMediaTime()
            for ripple in state.presenterRipples {
                let winPt = win.convertPoint(fromScreen: ripple.screenPoint)
                let localPt = convert(winPt, from: nil)
                guard bounds.contains(localPt) else { continue }
                let progress = min(1.0, max(0, (now - ripple.startedAt) / 0.55))
                let alpha = CGFloat(1.0 - progress)
                let r = 10.0 + CGFloat(progress) * 34.0
                let color = ripple.isRightClick ? AppTheme.redAccent : AppTheme.accent
                ctx.saveGState()
                ctx.setStrokeColor(color.withAlphaComponent(alpha * 0.9).cgColor)
                ctx.setLineWidth(3.0 * alpha + 1.0)
                ctx.strokeEllipse(in: CGRect(x: localPt.x - r, y: localPt.y - r, width: r * 2, height: r * 2))
                ctx.restoreGState()
            }
        }

        // 3. Keystroke HUD badge (bottom center)
        if prefs.presenterKeystrokeHUD, let badge = state.presenterKeystroke, displayID == state.activeDisplayID {
            let now = CACurrentMediaTime()
            let elapsed = now - badge.startedAt
            let alpha: CGFloat = elapsed > 1.2 ? CGFloat(max(0, 1.0 - (elapsed - 1.2) / 0.5)) : 1.0
            guard alpha > 0.02 else { return }

            ctx.saveGState()
            let ns = badge.text as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 22, weight: .bold),
                .foregroundColor: NSColor.white.withAlphaComponent(alpha),
            ]
            let sz = ns.size(withAttributes: attrs)
            let pill = CGRect(x: (bounds.width - sz.width - 36) * 0.5, y: bounds.height - 96, width: sz.width + 36, height: sz.height + 20)
            NSColor(srgbRed: 0.11, green: 0.12, blue: 0.15, alpha: 0.90 * alpha).setFill()
            NSBezierPath(roundedRect: pill, xRadius: 14, yRadius: 14).fill()
            AppTheme.plusPurple.withAlphaComponent(0.70 * alpha).setStroke()
            let border = NSBezierPath(roundedRect: pill, xRadius: 14, yRadius: 14)
            border.lineWidth = 1.5
            border.stroke()
            ns.draw(at: CGPoint(x: pill.minX + 18, y: pill.minY + 10), withAttributes: attrs)
            ctx.restoreGState()
        }
    }

    private func drawBreakTimerOverlay(in ctx: CGContext) {
        ctx.saveGState()
        ctx.setFillColor(NSColor(srgbRed: 0.07, green: 0.08, blue: 0.11, alpha: 0.88).cgColor)
        ctx.fill(bounds)

        let cardW: CGFloat = 460
        let cardH: CGFloat = 230
        let cardRect = CGRect(x: (bounds.width - cardW) * 0.5, y: (bounds.height - cardH) * 0.5, width: cardW, height: cardH)

        let card = NSBezierPath(roundedRect: cardRect, xRadius: 24, yRadius: 24)
        NSColor(srgbRed: 0.13, green: 0.14, blue: 0.18, alpha: 0.96).setFill()
        card.fill()
        AppTheme.plusPurple.withAlphaComponent(0.65).setStroke()
        card.lineWidth = 2.0
        card.stroke()

        let title = (state.isBreakTimerPaused ? "\(AppPreferences.shared.breakTimerTitle) (Pausado)" : AppPreferences.shared.breakTimerTitle) as NSString
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 22, weight: .semibold),
            .foregroundColor: NSColor.white.withAlphaComponent(0.85),
        ]
        let tSz = title.size(withAttributes: titleAttrs)
        title.draw(at: CGPoint(x: cardRect.midX - tSz.width * 0.5, y: cardRect.minY + 32), withAttributes: titleAttrs)

        let mins = state.breakTimerRemaining / 60
        let secs = state.breakTimerRemaining % 60
        let clockText = String(format: "%02d:%02d", mins, secs) as NSString
        let clockColor = (state.breakTimerRemaining == 0) ? AppTheme.redAccent : NSColor.white
        let clockAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 82, weight: .bold),
            .foregroundColor: clockColor,
        ]
        let cSz = clockText.size(withAttributes: clockAttrs)
        clockText.draw(at: CGPoint(x: cardRect.midX - cSz.width * 0.5, y: cardRect.minY + 72), withAttributes: clockAttrs)

        let hint = "Scroll / ± : ±1 min  ·  Clic o Espacio: pausar  ·  Esc: cerrar" as NSString
        let hintAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .regular),
            .foregroundColor: NSColor.white.withAlphaComponent(0.55),
        ]
        let hSz = hint.size(withAttributes: hintAttrs)
        hint.draw(at: CGPoint(x: cardRect.midX - hSz.width * 0.5, y: cardRect.maxY - 34), withAttributes: hintAttrs)

        ctx.restoreGState()
    }

    private func drawHUDToast(_ text: String, in ctx: CGContext) {
        ctx.saveGState()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: AppTheme.hudText,
        ]
        let ns = text as NSString
        let textSize = ns.size(withAttributes: attrs)
        let pillW = textSize.width + 36
        let pillH = textSize.height + 18
        let pillRect = CGRect(x: (bounds.width - pillW) * 0.5, y: 44.0, width: pillW, height: pillH)

        ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: NSColor.black.withAlphaComponent(0.30).cgColor)
        let pill = NSBezierPath(roundedRect: pillRect, xRadius: pillH * 0.5, yRadius: pillH * 0.5)
        AppTheme.hudBg.setFill()
        pill.fill()

        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        AppTheme.hudBorder.setStroke()
        pill.lineWidth = 1.0
        pill.stroke()

        ns.draw(at: CGPoint(x: pillRect.minX + 18, y: pillRect.minY + 9), withAttributes: attrs)
        ctx.restoreGState()
    }
}
