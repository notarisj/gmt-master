import AppKit
import OSLog
import QuartzCore
import RealityKit

/// The watch, to turn round and look at. It keeps the time while it does.
@MainActor
final class WatchModelView: NSView {
    var settings: SaverSettings {
        didSet { if settings.isDetailed != oldValue.isDetailed, scene != nil || loading != nil { reload() } }
    }
    var playsBezelSound: Bool
    /// Whether the studio is lit. In the dark the markers glow.
    var isLit = true {
        didSet {
            leastLight = Self.darkness
            if reducesMotion { light = isLit ? 1 : 0 }
        }
    }

    private let metalLayer = CAMetalLayer()
    private var scene: WatchScene?
    private var renderer: RealityRenderer?
    private var loading: Task<Void, Never>?
    private var displayLink: CADisplayLink?
    private var pacing = FramePacing(target: 60)
    private var lastTimestamp: CFTimeInterval?
    private var framesInFlight = 0
    /// While the system has no room for another frame: when to ask again, and how long to leave it after that.
    private var pausedUntil: CFTimeInterval = 0
    private var pause = 1.0
    /// Counts starts, so that a frame finishing late isn't taken off a newer count.
    private var run = 0
    private var checkedMinute = 0

    private let titleBar = TitleBarBackground()
    private var orbit = WatchOrbit()
    private var bezel = BezelGrip()
    private var bezelClicks = BezelClicks()
    private var secondZoneTurn = BezelTurn()
    /// 0 dark, 1 fully lit. The lights come up as the watch appears.
    private var light = 0.0
    /// Nothing as the watch first appears. After that, there's always enough to see what one is turning.
    private var leastLight = 0.0

    private var dragPoint: NSPoint?
    private var dragTime: TimeInterval = 0
    private var dragSpeed = SIMD2<Double>.zero

    /// When someone last did something, on the display link's clock.
    private var lastTouch: CFTimeInterval = 0

    private static let maximumFramesInFlight = 2
    /// Enough for a 4K display. Bigger windows are scaled up.
    private static let maximumPixels = 3_840.0 * 2_160
    private static let degreesPerPoint = 0.4
    /// How much of the studio's light is left with the lights off.
    private static let darkness = 0.02

    init(settings: SaverSettings, playsBezelSound: Bool) {
        self.settings = settings
        self.playsBezelSound = playsBezelSound
        super.init(frame: .zero)
        wantsLayer = true
        metalLayer.device = MTLCreateSystemDefaultDevice()
        metalLayer.pixelFormat = .bgra8Unorm_srgb
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metalLayer.isOpaque = true
        metalLayer.backgroundColor = .black
        metalLayer.allowsNextDrawableTimeout = true

        titleBar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleBar)
        NSLayoutConstraint.activate([
            titleBar.topAnchor.constraint(equalTo: topAnchor),
            titleBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            titleBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            titleBar.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
        ])

        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(String(localized: "Watch"))
        setAccessibilityCustomActions([
            action(String(localized: "Turn Left")) { $0.moveLeft(nil) },
            action(String(localized: "Turn Right")) { $0.moveRight(nil) },
            action(String(localized: "Turn Bezel Clockwise")) { $0.turnBezel(by: 1) },
            action(String(localized: "Turn Bezel Counterclockwise")) { $0.turnBezel(by: -1) },
            action(String(localized: "Reset View")) { $0.resetView(nil) },
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    private func action(_ name: String, _ perform: @escaping @MainActor (WatchModelView) -> Void) -> NSAccessibilityCustomAction {
        NSAccessibilityCustomAction(name: name) { [weak self] in
            guard let self else { return false }
            perform(self)
            return true
        }
    }

    override func makeBackingLayer() -> CALayer { metalLayer }

    override func accessibilityValue() -> Any? { ExactTime.shared.date().formatted(date: .complete, time: .shortened) }

    private var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private var aspect: Double { bounds.height > 0 ? bounds.width / bounds.height : 1 }

    // MARK: - Running

    func start() {
        load()
        guard displayLink == nil else { return }
        run += 1
        framesInFlight = 0
        pausedUntil = 0
        pause = 1
        lastTimestamp = nil
        checkedMinute = 0
        pacing.restart()
        let link = displayLink(target: self, selector: #selector(step))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    /// Call before letting go of the view: the display link holds on to it.
    func stop() {
        displayLink?.invalidate()
        displayLink = nil
    }

    /// Stops for good.
    func end() {
        stop()
        loading?.cancel()
        letGo()
        scene = nil
        renderer = nil
    }

    /// The GPU may still be drawing with them.
    private func letGo() {
        if let scene, let renderer {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { withExtendedLifetime((scene, renderer)) {} }
        }
    }

    private func load() {
        if scene == nil, loading == nil { reload() }
    }

    /// What there is goes on being drawn until the other is ready.
    private func reload() {
        loading?.cancel()
        loading = Task { [weak self, isDetailed = settings.isDetailed] in
            do {
                let scene = try await WatchScene.load(from: .main, isDetailed: isDetailed)
                guard !Task.isCancelled, let self else { return }
                let renderer = try RealityRenderer()
                renderer.entities.append(contentsOf: [scene.root])
                renderer.activeCamera = scene.camera
                renderer.cameraSettings.colorBackground = .color(CGColor(gray: 0, alpha: 1))
                renderer.cameraSettings.antialiasing = .multisample4X
                letGo()
                self.scene = scene
                self.renderer = renderer
            } catch {
                guard !Task.isCancelled else { return }
                Logger.saver.error("Couldn't load the watch: \(error.localizedDescription, privacy: .public)")
            }
            self?.loading = nil
        }
    }

    // MARK: - Drawing

    @objc private func step(_ link: CADisplayLink) {
        guard renderer != nil, CACurrentMediaTime() >= pausedUntil else { return }
        let delta = min(max(link.targetTimestamp - (lastTimestamp ?? link.targetTimestamp), 0), 0.1)
        lastTimestamp = link.targetTimestamp
        pacing.advance(by: delta)
        updateFrameRate(of: link)
        updateDrawableSize()

        let size = metalLayer.drawableSize
        guard size.width >= 1, size.height >= 1, framesInFlight < Self.maximumFramesInFlight else { return }
        guard let nextDrawable = metalLayer.nextDrawable() else {
            // That took a second, on the main thread. Ask less and less often.
            pausedUntil = CACurrentMediaTime() + pause
            pause = min(pause * 2, 8)
            return
        }
        pause = 1
        // Only handed on to be presented, which Metal allows from any thread.
        nonisolated(unsafe) let drawable = nextDrawable
        let run = run
        framesInFlight += 1
        do {
            let ahead = max(0, link.targetTimestamp - CACurrentMediaTime())
            try draw(into: drawable.texture, at: ExactTime.shared.date(ahead: ahead), delta: delta,
                     whenScheduled: { drawable.present() },
                     onComplete: { [weak self] in Task { @MainActor in self?.frameFinished(run: run) } })
            pacing.frameDrawn()
        } catch {
            frameFinished(run: run)
            Logger.saver.error("Couldn't draw a frame: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func frameFinished(run: Int) {
        if run == self.run { framesInFlight = max(0, framesInFlight - 1) }
    }

    /// Moves everything on by `delta` seconds and draws it.
    private func draw(into texture: any MTLTexture, at date: Date, delta: Double,
                      whenScheduled: @escaping @Sendable () -> Void, onComplete: @escaping @Sendable () -> Void) throws {
        guard let scene, let renderer else { return }
        orbit.advance(by: delta)
        bezel.advance(by: delta)
        let change = delta / 0.9
        light = isLit ? min(1, light + change) : max(0, light - change)

        let minute = Int(date.timeIntervalSinceReferenceDate / 60)
        if minute != checkedMinute {
            checkedMinute = minute
            NSTimeZone.resetSystemTimeZone()
        }
        var reading = Movement.reading(at: date, home: .current,
                                       second: settings.secondPlace.flatMap { TimeZone(identifier: $0.id) })
        reading.bezel = secondZoneTurn.angle(towards: reading.bezel, delta: delta)
        if bezelClicks.hasClicked(at: reading.bezel + bezel.angle), playsBezelSound { BezelSound.shared.play() }

        let brightness = leastLight + (1 - leastLight) * Ease.smooth(light)
        let aspect = Double(texture.width) / Double(texture.height)
        let frame = Frame(shotIndex: 0, side: .left, camera: orbit.pose, light: brightness, lightAngle: 0,
                          lume: pow(1 - brightness, 2), clock: 0, bezel: bezel.angle, setting: 0)
        scene.apply(frame, framing: orbit.framing(aspect: aspect), reading: reading, aspect: aspect)
        let actions = try scene.prepare()
        try renderer.updateAndRender(
            deltaTime: delta, cameraOutput: .init(.singleProjection(colorTexture: texture)),
            whenScheduled: { _ in whenScheduled() }, onComplete: { _ in onComplete() }, actionsBeforeRender: actions
        )
    }

    private func updateFrameRate(of link: CADisplayLink) {
        // Half as many are enough for the hands alone.
        let isBusy = orbit.isMoving || bezel.isMoving || light != (isLit ? 1 : 0) || CACurrentMediaTime() - lastTouch < 1
        pacing.target = isBusy && !ProcessInfo.processInfo.isLowPowerModeEnabled ? 60 : 30
        pacing.setRefreshRate(window?.screen?.maximumFramesPerSecond ?? 0)
        let rate = Float(pacing.rate)
        guard link.preferredFrameRateRange.preferred != rate else { return }
        link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
    }

    private func updateDrawableSize() {
        let scale = window?.backingScaleFactor ?? 2
        let shrink = max(1, (bounds.width * bounds.height * scale * scale / Self.maximumPixels).squareRoot())
        let size = CGSize(width: (bounds.width * scale / shrink).rounded(.down),
                          height: (bounds.height * scale / shrink).rounded(.down))
        guard metalLayer.drawableSize != size else { return }
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = size
    }

    private func touch() { lastTouch = CACurrentMediaTime() }

    // MARK: - Commands

    @objc func zoomIn(_ sender: Any?) { orbit.step(by: 1.4, takesTime: !reducesMotion) }
    @objc func zoomOut(_ sender: Any?) { orbit.step(by: 1 / 1.4, takesTime: !reducesMotion) }

    /// Clockwise.
    func turnBezel(by clicks: Int) {
        touch()
        bezel.turn(by: clicks)
    }

    /// Back to how it was at first, bezel and all.
    @objc func resetView(_ sender: Any?) {
        orbit.reset(takesTime: !reducesMotion)
        bezel.reset()
    }

    // MARK: - Mouse, trackpad and keyboard

    override var acceptsFirstResponder: Bool { true }
    /// Dragging turns the watch, not the window.
    override var mouseDownCanMoveWindow: Bool { false }

    /// From -1 to 1 across and up the view.
    private func place(of event: NSEvent) -> SIMD2<Double> {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.width > 0, bounds.height > 0 else { return .zero }
        return [point.x / bounds.width * 2 - 1, point.y / bounds.height * 2 - 1]
    }

    private func placeOnBezel(of event: NSEvent) -> SIMD2<Double>? {
        orbit.placeOnBezel(place(of: event), aspect: aspect)
    }

    /// Whether it's in the strip at the top, which belongs to the window although the picture goes on under it.
    private func isInTitleBar(_ event: NSEvent) -> Bool {
        window.map { event.locationInWindow.y >= $0.contentLayoutRect.maxY } ?? false
    }

    /// What a double-click on a title bar does is chosen in System Settings, under Desktop & Dock.
    private func titleBarDoubleClicked() {
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "None": break
        case "Minimize": window?.performMiniaturize(nil)
        default: window?.performZoom(nil)
        }
    }

    override func mouseDown(with event: NSEvent) {
        if isInTitleBar(event) {
            if event.clickCount == 2 { titleBarDoubleClicked() } else { window?.performDrag(with: event) }
            return
        }
        touch()
        if event.clickCount >= 2 {
            resetView(nil)
            return
        }
        orbit.hold()
        dragSpeed = .zero
        dragTime = event.timestamp
        dragPoint = event.locationInWindow
        if let place = placeOnBezel(of: event), BezelGrip.isOnRing(place) { bezel.take(at: place) }
        NSCursor.closedHand.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let last = dragPoint else { return }
        touch()
        if bezel.isHeld {
            if let place = placeOnBezel(of: event), bezel.drag(to: place) {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            return
        }
        let point = event.locationInWindow
        let turn = SIMD2(point.x - last.x, point.y - last.y) * Self.degreesPerPoint
        orbit.turn(by: turn)
        let time = max(event.timestamp - dragTime, 1 / 240)
        dragSpeed = simd_mix(dragSpeed, turn / time, [0.4, 0.4])
        dragPoint = point
        dragTime = event.timestamp
    }

    override func mouseUp(with event: NSEvent) {
        guard dragPoint != nil else { return }
        if bezel.isHeld {
            bezel.letGo()
        } else if !reducesMotion, event.timestamp - dragTime < 0.05 {
            // Still moving when let go.
            orbit.release(at: dragSpeed)
        }
        dragPoint = nil
        updateCursor(for: event)
    }

    override func magnify(with event: NSEvent) {
        touch()
        orbit.zoom(by: 1 + event.magnification, about: place(of: event), aspect: aspect)
    }

    override func scrollWheel(with event: NSEvent) {
        touch()
        let amount = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.004 : event.scrollingDeltaY * 0.05
        orbit.zoom(by: exp(amount), about: place(of: event), aspect: aspect)
    }

    override func keyDown(with event: NSEvent) {
        touch()
        interpretKeyEvents([event])
    }

    override func moveLeft(_ sender: Any?) { orbit.turn(by: [-7.5, 0]) }
    override func moveRight(_ sender: Any?) { orbit.turn(by: [7.5, 0]) }
    override func moveUp(_ sender: Any?) { orbit.turn(by: [0, 7.5]) }
    override func moveDown(_ sender: Any?) { orbit.turn(by: [0, -7.5]) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate,
                                                             .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { titleBar.isShown = isInTitleBar(event) }
    override func mouseExited(with event: NSEvent) { titleBar.isShown = false }

    override func mouseMoved(with event: NSEvent) {
        titleBar.isShown = isInTitleBar(event)
        updateCursor(for: event)
    }

    /// The pointer isn't followed while another window is in front.
    func resignKey() { titleBar.isShown = false }

    override func cursorUpdate(with event: NSEvent) { updateCursor(for: event) }

    /// A hand over the bezel, which can be taken hold of.
    private func updateCursor(for event: NSEvent) {
        let isOnBezel = !isInTitleBar(event) && placeOnBezel(of: event).map(BezelGrip.isOnRing) ?? false
        (isOnBezel ? NSCursor.openHand : .arrow).set()
    }
}

/// The blurred background of a title bar, which appears over the picture while the pointer is there.
///
/// The window's own only appears over a scroll view.
@MainActor
private final class TitleBarBackground: NSVisualEffectView {
    var isShown = false {
        didSet {
            guard isShown != oldValue else { return }
            isHidden = false
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                animator().alphaValue = isShown ? 1 : 0
            } completionHandler: { [weak self] in
                // Out of sight it shouldn't blur every frame.
                MainActor.assumeIsolated {
                    if let self, !self.isShown { self.isHidden = true }
                }
            }
        }
    }

    init() {
        super.init(frame: .zero)
        material = .headerView
        blendingMode = .withinWindow
        alphaValue = 0
        isHidden = true
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}
