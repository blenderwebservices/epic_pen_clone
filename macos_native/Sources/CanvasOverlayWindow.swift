import Cocoa

final class CanvasOverlayWindow: NSWindow {
    let canvasView: CanvasDrawingView

    init(state: AppState, screen: NSScreen) {
        self.canvasView = CanvasDrawingView(state: state, frame: NSRect(origin: .zero, size: screen.frame.size))
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.level = .statusBar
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
            self.setFrame(screen.frame, display: true)
            self.canvasView.frame = NSRect(origin: .zero, size: screen.frame.size)
        }
        let capture = state.shouldCaptureCanvasEvents
        self.ignoresMouseEvents = !capture
        if state.isSpotlightTrackingMouse {
            self.canvasView.syncSpotlightToCurrentMouse()
        }
        self.canvasView.needsDisplay = true
        self.invalidateCursorRects(for: self.canvasView)
    }
}

final class CanvasDrawingView: NSView {
    private let state: AppState
    private var trackingArea: NSTrackingArea?
    private var laserTimer: Timer?
    private var activeLaserStrokeIndex: Int?

    init(state: AppState, frame: NSRect) {
        self.state = state
        super.init(frame: frame)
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
            options: [.mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    func syncSpotlightToCurrentMouse() {
        guard let win = self.window else { return }
        let screenPoint = NSEvent.mouseLocation
        let windowPoint = win.convertPoint(fromScreen: screenPoint)
        let viewPoint = convert(windowPoint, from: nil)
        if bounds.contains(viewPoint) {
            state.spotlightCenter = viewPoint
        } else if state.spotlightCenter == nil {
            state.spotlightCenter = CGPoint(x: bounds.midX, y: bounds.midY)
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if state.isDrawingInteractive {
            addCursorRect(bounds, cursor: .crosshair)
        } else if state.activeTool == .spotlight {
            addCursorRect(bounds, cursor: .arrow)
        }
    }

    // MARK: - Pointer & Scroll Events

    override func mouseMoved(with event: NSEvent) {
        guard state.isSpotlightTrackingMouse else { return }
        state.spotlightCenter = convert(event.locationInWindow, from: nil)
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
        guard state.isSpotlightVisible else {
            super.scrollWheel(with: event)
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

        if event.modifierFlags.contains(.option) {
            // PRO: Option + Scroll adjusts dimming opacity
            state.adjustSpotlightDim(by: rawDelta * 0.0025)
            state.showHUD("Oscurecimiento: \(Int(round(state.spotlightDimAlpha * 100))) %", duration: 1.0)
        } else {
            state.adjustSpotlightRadius(by: rawDelta)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        if state.activeTool == .spotlight {
            state.spotlightCenter = point
            state.isSpotlightPinned.toggle()
            if state.isSpotlightPinned {
                state.showHUD("Foco fijado — selecciona cualquier lápiz o flecha para dibujar dentro")
            } else {
                state.showHUD("Foco liberado — sigue al cursor")
            }
            return
        }

        guard state.isDrawingInteractive else { return }

        // PRO: Step Stamp stamps immediately on click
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
            state.commitElement(stamp)
            return
        }

        // PRO: Ephemeral Laser stroke
        if state.activeTool == .laser {
            let now = CACurrentMediaTime()
            let stroke = LaserStroke(
                points: [point],
                color: state.activeColor,
                strokeWidth: max(4.0, state.brushSize),
                lastUpdated: now
            )
            state.laserStrokes.append(stroke)
            activeLaserStrokeIndex = state.laserStrokes.count - 1
            ensureLaserTimerRunning()
            return
        }

        state.currentDrawingElement = DrawElement(
            type: state.activeTool,
            points: [point],
            color: state.activeColor,
            strokeWidth: state.brushSize,
            isDashed: state.isDashed
        )
    }

    override func mouseDragged(with event: NSEvent) {
        let rawPoint = convert(event.locationInWindow, from: nil)

        if state.activeTool == .spotlight {
            if !state.isSpotlightPinned {
                state.spotlightCenter = rawPoint
            }
            return
        }

        if state.activeTool == .laser {
            if let idx = activeLaserStrokeIndex, idx < state.laserStrokes.count {
                state.laserStrokes[idx].points.append(rawPoint)
                state.laserStrokes[idx].lastUpdated = CACurrentMediaTime()
                ensureLaserTimerRunning()
            }
            return
        }

        guard var element = state.currentDrawingElement else { return }
        let shiftPressed = event.modifierFlags.contains(.shift)

        if element.type == .pen || element.type == .eraser || element.type == .highlighter {
            element.points.append(rawPoint)
        } else {
            let constrained = shiftPressed ? constrainShapePoint(start: element.points[0], current: rawPoint, type: element.type) : rawPoint
            if element.points.count < 2 {
                element.points.append(constrained)
            } else {
                element.points[1] = constrained
            }
        }
        state.currentDrawingElement = element
    }

    override func mouseUp(with event: NSEvent) {
        if state.activeTool == .spotlight || state.activeTool == .stepStamp { return }
        if state.activeTool == .laser {
            activeLaserStrokeIndex = nil
            return
        }
        guard let element = state.currentDrawingElement else { return }
        state.commitElement(element)
        state.currentDrawingElement = nil
    }

    override func keyDown(with event: NSEvent) {
        // Escape returns to cursor (click-through) mode and releases spotlight
        if event.keyCode == 53 {
            state.isSpotlightPinned = false
            state.activeTool = .cursor
            return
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
                let label = (state.spotlightShape == .circle) ? "Círculo" : "Rectángulo"
                state.showHUD("Forma de enfoque: \(label)")
                return
            }
        }
        super.keyDown(with: event)
    }

    private func constrainShapePoint(start: CGPoint, current: CGPoint, type: DrawType) -> CGPoint {
        let dx = current.x - start.x
        let dy = current.y - start.y
        switch type {
        case .line, .arrow:
            // Snap to nearest 45-degree angle
            let dist = hypot(dx, dy)
            guard dist > 0 else { return current }
            let angle = atan2(dy, dx)
            let snapped = (angle / (.pi / 4.0)).rounded() * (.pi / 4.0)
            return CGPoint(x: start.x + cos(snapped) * dist, y: start.y + sin(snapped) * dist)
        case .rect:
            // Constrain to perfect square
            let side = max(abs(dx), abs(dy))
            return CGPoint(
                x: start.x + (dx >= 0 ? side : -side),
                y: start.y + (dy >= 0 ? side : -side)
            )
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

        let beforeCount = state.laserStrokes.count
        state.laserStrokes.removeAll { stroke in
            (now - stroke.lastUpdated) > duration
        }

        if state.laserStrokes.isEmpty {
            laserTimer?.invalidate()
            laserTimer = nil
            activeLaserStrokeIndex = nil
            if beforeCount > 0 {
                needsDisplay = true
            }
        } else {
            needsDisplay = true
        }
    }

    // MARK: - CoreGraphics Rendering

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        ctx.clear(dirtyRect)

        // 0. PRO: Instant Whiteboard / Blackboard background
        drawBoardBackgroundIfNeeded(in: ctx)

        // 1. Draw persistent annotations (isolated in transparency layer for eraser BlendMode.clear)
        if state.isCanvasVisible && (!state.drawingElements.isEmpty || state.currentDrawingElement != nil) {
            ctx.saveGState()
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)

            for element in state.drawingElements {
                drawElement(element, in: ctx)
            }
            if let current = state.currentDrawingElement {
                drawElement(current, in: ctx)
            }

            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }

        // 2. PRO: Draw fading laser strokes
        if !state.laserStrokes.isEmpty {
            drawLaserStrokes(in: ctx)
        }

        // 3. Draw Spotlight ("Punto de enfoque") darkening everything outside the natural-color cutout
        if state.isSpotlightVisible {
            drawSpotlightOverlay(in: ctx)
        }

        // 4. Draw transient HUD toast pill if active
        if let message = state.hudMessage {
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

        // Subtle presentation grid (40pt spacing)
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
            if element.isDashed && element.type != .stepStamp {
                let pattern: [CGFloat] = (element.type == .pen) ? [10, 8] : [12, 10]
                ctx.setLineDash(phase: 0, lengths: pattern)
            }
        }

        switch element.type {
        case .pen, .eraser, .highlighter:
            if element.points.count == 1 {
                let p = element.points[0]
                let width: CGFloat
                if element.type == .eraser {
                    width = element.strokeWidth * 3.0
                } else if element.type == .highlighter {
                    width = max(14.0, element.strokeWidth * 3.2)
                } else {
                    width = element.strokeWidth
                }
                let r = width * 0.5
                ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            } else {
                ctx.beginPath()
                ctx.move(to: element.points[0])
                for p in element.points.dropFirst() {
                    ctx.addLine(to: p)
                }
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

        case .rect:
            guard element.points.count >= 2 else { break }
            let p1 = element.points[0]
            let p2 = element.points[1]
            let rect = CGRect(
                x: min(p1.x, p2.x),
                y: min(p1.y, p2.y),
                width: abs(p2.x - p1.x),
                height: abs(p2.y - p1.y)
            )
            ctx.stroke(rect)

        case .circle:
            guard element.points.count >= 2 else { break }
            let center = element.points[0]
            let edge = element.points[1]
            let radius = hypot(edge.x - center.x, edge.y - center.y)
            let rect = CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            ctx.strokeEllipse(in: rect)

        case .stepStamp:
            let center = element.points[0]
            let num = element.stampNumber ?? 1
            drawStepStamp(number: num, at: center, color: element.color, strokeWidth: element.strokeWidth, in: ctx)

        case .cursor, .spotlight, .laser:
            break
        }

        ctx.restoreGState()
    }

    private func drawArrow(from start: CGPoint, to end: CGPoint, strokeWidth: CGFloat, in ctx: CGContext) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 2.0 else { return }

        let angle = atan2(dy, dx)
        let headLength = min(length * 0.45, max(14.0, strokeWidth * 3.6))
        let headAngle: CGFloat = .pi / 6.5

        // Shorten shaft slightly so rounded cap stays cleanly inside triangular head
        let shaftEnd = CGPoint(
            x: end.x - cos(angle) * (headLength * 0.55),
            y: end.y - sin(angle) * (headLength * 0.55)
        )

        ctx.beginPath()
        ctx.move(to: start)
        ctx.addLine(to: shaftEnd)
        ctx.strokePath()

        // Solid arrowhead (reset dash)
        ctx.setLineDash(phase: 0, lengths: [])
        let wing1 = CGPoint(
            x: end.x - headLength * cos(angle - headAngle),
            y: end.y - headLength * sin(angle - headAngle)
        )
        let wing2 = CGPoint(
            x: end.x - headLength * cos(angle + headAngle),
            y: end.y - headLength * sin(angle + headAngle)
        )

        ctx.beginPath()
        ctx.move(to: end)
        ctx.addLine(to: wing1)
        ctx.addLine(to: wing2)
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

        // Crisp white ring
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
        ctx.setLineWidth(2.0)
        ctx.strokeEllipse(in: badgeRect)

        // Contrasting label color (dark text for very bright swatches, white otherwise)
        let textColor: NSColor
        if let srgb = color.usingColorSpace(.sRGB) {
            let luminance = 0.299 * srgb.redComponent + 0.587 * srgb.greenComponent + 0.114 * srgb.blueComponent
            textColor = (luminance > 0.72) ? NSColor(srgbRed: 0.12, green: 0.14, blue: 0.18, alpha: 1.0) : NSColor.white
        } else {
            textColor = NSColor.white
        }

        let str = "\(number)" as NSString
        let fontSize = radius * 1.05
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: textColor,
        ]
        let textSize = str.size(withAttributes: attrs)
        let textOrigin = CGPoint(
            x: center.x - textSize.width * 0.5,
            y: center.y - textSize.height * 0.5
        )
        str.draw(at: textOrigin, withAttributes: attrs)
        ctx.restoreGState()
    }

    private func drawLaserStrokes(in ctx: CGContext) {
        let now = CACurrentMediaTime()
        let duration = AppPreferences.shared.laserFadeDuration

        for stroke in state.laserStrokes {
            guard !stroke.points.isEmpty else { continue }
            let elapsed = max(0, now - stroke.lastUpdated)
            let progress = min(1.0, elapsed / duration)
            let alpha = CGFloat(pow(1.0 - progress, 1.5))
            guard alpha > 0.01 else { continue }

            ctx.saveGState()
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            let path = CGMutablePath()
            if stroke.points.count == 1 {
                let p = stroke.points[0]
                path.move(to: p)
                path.addLine(to: CGPoint(x: p.x + 0.5, y: p.y + 0.5))
            } else {
                path.move(to: stroke.points[0])
                for p in stroke.points.dropFirst() {
                    path.addLine(to: p)
                }
            }

            // Outer neon glow
            ctx.setStrokeColor(stroke.color.withAlphaComponent(alpha * 0.35).cgColor)
            ctx.setLineWidth(stroke.strokeWidth * 3.0)
            ctx.addPath(path)
            ctx.strokePath()

            // Mid color body
            ctx.setStrokeColor(stroke.color.withAlphaComponent(alpha * 0.90).cgColor)
            ctx.setLineWidth(stroke.strokeWidth * 1.35)
            ctx.addPath(path)
            ctx.strokePath()

            // Bright hot core
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(alpha * 0.92).cgColor)
            ctx.setLineWidth(max(1.5, stroke.strokeWidth * 0.45))
            ctx.addPath(path)
            ctx.strokePath()

            ctx.restoreGState()
        }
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
            let circleRect = CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2.0,
                height: radius * 2.0
            )
            cutoutPath = CGPath(ellipseIn: circleRect, transform: nil)
        case .roundedRect:
            let rectW = radius * 2.6
            let rectH = radius * 1.5
            let focusRect = CGRect(
                x: center.x - rectW * 0.5,
                y: center.y - rectH * 0.5,
                width: rectW,
                height: rectH
            )
            cutoutPath = CGPath(roundedRect: focusRect, cornerWidth: 20.0, cornerHeight: 20.0, transform: nil)
        }

        maskPath.addPath(cutoutPath)
        ctx.addPath(maskPath)
        ctx.setFillColor(NSColor.black.withAlphaComponent(state.spotlightDimAlpha).cgColor)
        ctx.fillPath(using: .evenOdd)

        // Crisp subtle perimeter ring (gold-tinted when pinned, soft white when following cursor)
        let ringColor = state.isSpotlightPinned
            ? AppTheme.proGold.withAlphaComponent(0.70)
            : NSColor.white.withAlphaComponent(0.32)
        ctx.addPath(cutoutPath)
        ctx.setStrokeColor(ringColor.cgColor)
        ctx.setLineWidth(state.isSpotlightPinned ? 2.0 : 1.5)
        ctx.strokePath()

        ctx.restoreGState()
    }

    private func drawHUDToast(_ text: String, in ctx: CGContext) {
        ctx.saveGState()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        let ns = text as NSString
        let textSize = ns.size(withAttributes: attrs)
        let padX: CGFloat = 18
        let padY: CGFloat = 9
        let pillW = textSize.width + padX * 2
        let pillH = textSize.height + padY * 2
        let pillRect = CGRect(
            x: (bounds.width - pillW) * 0.5,
            y: 44.0,
            width: pillW,
            height: pillH
        )

        ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: NSColor.black.withAlphaComponent(0.4).cgColor)
        let pill = NSBezierPath(roundedRect: pillRect, xRadius: pillH * 0.5, yRadius: pillH * 0.5)
        NSColor(srgbRed: 0x18 / 255.0, green: 0x1A / 255.0, blue: 0x1E / 255.0, alpha: 0.92).setFill()
        pill.fill()

        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        NSColor.white.withAlphaComponent(0.18).setStroke()
        pill.lineWidth = 1.0
        pill.stroke()

        ns.draw(at: CGPoint(x: pillRect.minX + padX, y: pillRect.minY + padY), withAttributes: attrs)
        ctx.restoreGState()
    }
}
