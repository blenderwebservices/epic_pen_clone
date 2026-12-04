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
        if state.isSpotlightActive {
            self.canvasView.syncSpotlightToCurrentMouse()
        }
        self.canvasView.needsDisplay = true
        self.invalidateCursorRects(for: self.canvasView)
    }
}

final class CanvasDrawingView: NSView {
    private let state: AppState
    private var trackingArea: NSTrackingArea?

    init(state: AppState, frame: NSRect) {
        self.state = state
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool {
        return true
    }

    override var isOpaque: Bool {
        return false
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }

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
        } else if state.isSpotlightActive {
            addCursorRect(bounds, cursor: .arrow)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        guard state.isSpotlightActive else { return }
        state.spotlightCenter = convert(event.locationInWindow, from: nil)
    }

    override func scrollWheel(with event: NSEvent) {
        guard state.isSpotlightActive else {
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
        if rawDelta != 0 {
            state.adjustSpotlightRadius(by: rawDelta)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if state.isSpotlightActive {
            state.spotlightCenter = point
            return
        }
        guard state.isDrawingInteractive else { return }
        state.currentDrawingElement = DrawElement(
            type: state.activeTool,
            points: [point],
            color: state.activeColor,
            strokeWidth: state.brushSize,
            isDashed: state.isDashed
        )
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if state.isSpotlightActive {
            state.spotlightCenter = point
            return
        }
        guard var element = state.currentDrawingElement else { return }

        if element.type == .pen || element.type == .eraser {
            element.points.append(point)
        } else {
            if element.points.count < 2 {
                element.points.append(point)
            } else {
                element.points[1] = point
            }
        }
        state.currentDrawingElement = element
    }

    override func mouseUp(with event: NSEvent) {
        if state.isSpotlightActive { return }
        guard let element = state.currentDrawingElement else { return }
        state.drawingElements.append(element)
        state.currentDrawingElement = nil
    }

    override func keyDown(with event: NSEvent) {
        // Escape returns to cursor (click-through) mode
        if event.keyCode == 53 {
            state.activeTool = .cursor
            return
        }
        if state.isSpotlightActive {
            // Up arrow (126) or '+'/'=' grows spotlight; Down arrow (125) or '-' shrinks it
            if event.keyCode == 126 || event.charactersIgnoringModifiers == "+" || event.charactersIgnoringModifiers == "=" {
                state.adjustSpotlightRadius(by: 20.0)
                return
            }
            if event.keyCode == 125 || event.charactersIgnoringModifiers == "-" {
                state.adjustSpotlightRadius(by: -20.0)
                return
            }
        }
        super.keyDown(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        ctx.clear(dirtyRect)

        // 1. Draw annotations (isolated in transparency layer for eraser BlendMode.clear)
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

        // 2. Draw Spotlight ("Punto de enfoque") darkening everything outside the natural-color circle
        if state.isSpotlightActive {
            drawSpotlightOverlay(in: ctx)
        }
    }

    private func drawSpotlightOverlay(in ctx: CGContext) {
        let center = state.spotlightCenter ?? CGPoint(x: bounds.midX, y: bounds.midY)
        let radius = state.spotlightRadius
        let circleRect = CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2.0,
            height: radius * 2.0
        )

        ctx.saveGState()

        // Darken the full screen except inside the circle (even-odd fill keeps inside 100% transparent/natural)
        let maskPath = CGMutablePath()
        maskPath.addRect(bounds)
        maskPath.addEllipse(in: circleRect)
        ctx.addPath(maskPath)
        ctx.setFillColor(NSColor.black.withAlphaComponent(state.spotlightDimAlpha).cgColor)
        ctx.fillPath(using: .evenOdd)

        // Crisp subtle perimeter ring around the focus area
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.32).cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokeEllipse(in: circleRect)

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
        } else {
            ctx.setBlendMode(.normal)
            ctx.setStrokeColor(element.color.cgColor)
            ctx.setFillColor(element.color.cgColor)
            ctx.setLineWidth(element.strokeWidth)
            if element.isDashed {
                let pattern: [CGFloat] = (element.type == .pen) ? [10, 8] : [12, 10]
                ctx.setLineDash(phase: 0, lengths: pattern)
            }
        }

        switch element.type {
        case .pen, .eraser:
            if element.points.count == 1 {
                let p = element.points[0]
                let r = (element.type == .eraser ? element.strokeWidth * 1.5 : element.strokeWidth * 0.5)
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

        case .cursor, .spotlight:
            break
        }

        ctx.restoreGState()
    }
}
