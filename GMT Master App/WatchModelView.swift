import AppKit
import OSLog
import QuartzCore
import RealityKit

/// The watch, to turn round and look at. It keeps the time while it does.
@MainActor
final class WatchModelView: NSView {
    var settings: SaverSettings {
        didSet { if settings.version != oldValue.version, scene != nil || loading != nil { reload() } }
    }
    /// Of the bezel, and of the movement while it can be seen.
    var playsSound: Bool {
        didSet { if !playsSound { sounds?.stop() } }
    }
    /// What is to be seen of the watch. It's shown as soon as it's there: the movement is only loaded for the first look.
    var view = WatchView.outside {
        didSet {
            guard view != oldValue else { return }
            touch()
            if view != .outside, scene?.mechanism == nil { load() } else { showView() }
        }
    }
    /// Called when the view or the crown is changed from here.
    var onChange: (() -> Void)?
    var crownPosition: CrownPosition { works?.crown ?? .pushedIn }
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
    private var loadingVersion: WatchVersion?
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
    private var crown = CrownGrip()
    /// The movement, from the first look at it on.
    private var works: MovementRun?
    private var sounds: MovementSound?
    private var shownView = WatchView.outside
    /// How far the watch is apart and how much of its bracelet is there, 0 to 1.
    private var spreading = 0.0
    private var bracelet = 1.0
    /// How much space there is between the layers, 1 being the usual.
    var spacing = 1.0 {
        didSet { touch() }
    }
    private var shownSpacing = 1.0
    /// How far the dial and the plate behind it can be seen through while the movement is on show, 0 to 1. That's from the front,
    /// so the watch turns round for it.
    var clearness = 0.0 {
        didSet {
            touch()
            orbit.isThroughDial = clearness > 0
            if clearness > 0, oldValue == 0, shownView == .movement { orbit.faceFront(over: reducesMotion ? 0 : 0.9) }
        }
    }
    private var shownClearness = 0.0
    /// How far each part is from where it belongs.
    private var apart: Double { Ease.smooth(spreading) * shownSpacing }

    private let partLabel = PartLabel()
    /// Where the pointer is, and when what is there was last looked up.
    private var pointed: NSPoint?
    private var lookedUp: CFTimeInterval = 0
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
    /// How long the watch takes to come apart, in seconds.
    private static let viewDuration = 1.6
    /// How much of the studio's light is left with the lights off.
    private static let darkness = 0.02

    init(settings: SaverSettings, playsSound: Bool) {
        self.settings = settings
        self.playsSound = playsSound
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

        addSubview(partLabel)

        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(String(localized: "Watch"))
        updateActions()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// What VoiceOver offers. The crown does nothing without the movement.
    private func updateActions() {
        var actions = [
            action(String(localized: "Turn Left")) { $0.moveLeft(nil) },
            action(String(localized: "Turn Right")) { $0.moveRight(nil) },
            action(String(localized: "Turn Bezel Clockwise")) { $0.turnBezel(by: 1) },
            action(String(localized: "Turn Bezel Counterclockwise")) { $0.turnBezel(by: -1) },
            action(String(localized: "Reset View")) { $0.resetView(nil) },
        ]
        if shownView != .outside {
            actions += [
                action(String(localized: "Turn Crown Clockwise")) { $0.turnCrown(by: 36) },
                action(String(localized: "Turn Crown Counterclockwise")) { $0.turnCrown(by: -36) },
            ]
            actions += CrownPosition.allCases.map { position in action(position.command) { $0.pullCrown(to: position) } }
        }
        setAccessibilityCustomActions(actions)
    }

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
        sounds?.stop()
        works?.resume()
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
        if loading == nil || loadingVersion != version, scene == nil || view != .outside { reload() }
    }

    /// With the movement, once someone has asked for it.
    private var version: WatchVersion {
        var version = settings.version
        version.hasMovement = view != .outside || works != nil
        return version
    }

    /// What there is goes on being drawn until the other is ready.
    private func reload() {
        loading?.cancel()
        let version = version
        loadingVersion = version
        loading = Task { [weak self] in
            do {
                let scene = try await WatchScene.load(version, from: .main)
                guard !Task.isCancelled, let self else { return }
                let renderer = try RealityRenderer()
                renderer.entities.append(contentsOf: [scene.root])
                renderer.activeCamera = scene.camera
                renderer.cameraSettings.colorBackground = .color(CGColor(gray: 0, alpha: 1))
                renderer.cameraSettings.antialiasing = .multisample4X
                letGo()
                self.scene = scene
                self.renderer = renderer
                changeMovement(to: scene.mechanism)
            } catch {
                guard !Task.isCancelled else { return }
                Logger.saver.error("Couldn't load the watch: \(error.localizedDescription, privacy: .public)")
                self?.returnOutside()
            }
            self?.loading = nil
        }
    }

    // MARK: - Inside the watch

    /// Another scene is on show: the same watch drawn more finely, or another one, which may have no movement.
    private func changeMovement(to mechanism: Mechanism?) {
        if let mechanism {
            if works == nil { works = MovementRun(mechanism) }
            showView()
        } else {
            works = nil
            spreading = 0
            bracelet = 1
            returnOutside()
        }
    }

    /// There's nothing else to see.
    private func returnOutside() {
        guard view != .outside || shownView != .outside else { return }
        view = .outside
        showView()
        onChange?()
    }

    private func showView() {
        guard view != shownView, view == .outside || scene?.mechanism != nil else { return }
        if !isOpen { works?.resume() }
        shownView = view
        dropWatch()
        orbit.show(view, over: reducesMotion ? 0 : Self.viewDuration)
        if view == .outside {
            works?.setRight(takesTime: !reducesMotion)
            onChange?()
        }
        updateActions()
    }

    /// Whether the movement is there to be seen, also while the watch is being put together again.
    private var isOpen: Bool { works != nil && (shownView != .outside || spreading > 0 || bracelet < 1) }

    /// Runs the movement on, and lets it be heard.
    /// - Parameter time: when the frame will be seen, on the display link's clock.
    private func runWorks(at date: Date, delta: Double, time: CFTimeInterval) -> WatchInside.Look? {
        guard isOpen, var works else { return nil }
        func move(_ value: inout Double, to goal: Double, over duration: Double) {
            let step = reducesMotion ? 1 : delta / duration
            value = goal > value ? min(goal, value + step) : max(goal, value - step)
        }
        move(&spreading, to: shownView == .exploded ? 1 : 0, over: Self.viewDuration)
        move(&bracelet, to: shownView == .outside ? 1 : 0, over: Self.viewDuration / 2)
        let heard = works.advance(by: delta, to: date, home: .current, view: orbit.directions)
        self.works = works
        guard isOpen else {
            sounds?.stop()
            return nil
        }
        if playsSound {
            let sounds = sounds ?? MovementSound()
            self.sounds = sounds
            if heard.hasPulled { sounds.play(.crown, at: time) }
            if heard.hasDateJumped { sounds.play(.date, at: time) }
            if heard.winds > 0 { sounds.play(.winding, at: time) }
            if heard.pawls > 0 { sounds.play(.rotor, at: time) }
            if delta > 0, let beat = works.nextBeat { sounds.play(.beat, at: time + beat) }
        }
        return WatchInside.Look(pose: works.pose, spreading: apart, bracelet: Ease.smooth(bracelet),
                                clearness: shownClearness)
    }

    // MARK: - What the parts are

    /// The watch moves under a pointer that doesn't, so this looks again now and then.
    private func updateLabel(in scene: WatchScene) {
        guard let pointed, dragPoint == nil, shownView != .outside, works != nil, bounds.height > 0 else {
            scene.highlight(nil)
            partLabel.isHidden = true
            return
        }
        let now = CACurrentMediaTime()
        guard now - lookedUp > 0.1 else { return }
        lookedUp = now
        let place = SIMD2(pointed.x / bounds.width * 2 - 1, pointed.y / bounds.height * 2 - 1)
        let part = scene.part(at: place, aspect: aspect, reach: 5 * 2 / bounds.height)
        scene.highlight(part)
        guard let part, var name = PartName.of(part) else {
            partLabel.isHidden = true
            return
        }
        if part == "Crown" { name.about = crownPosition.help }
        partLabel.show(name, at: pointed, in: bounds.inset(by: safeAreaInsets))
    }

    private func point(at event: NSEvent) {
        let point = isInTitleBar(event) ? nil : convert(event.locationInWindow, from: nil)
        if point != pointed { lookedUp = 0 }
        pointed = point
    }

    func turnCrown(by degrees: Double) {
        touch()
        if isOpen { works?.turnCrown(by: degrees) }
    }

    func pullCrown(to position: CrownPosition) {
        touch()
        guard isOpen, position != crownPosition else { return }
        works?.pullCrown(to: position)
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        onChange?()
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
            try draw(into: drawable.texture, at: ExactTime.shared.date(ahead: ahead), delta: delta, time: link.targetTimestamp,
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
    private func draw(into texture: any MTLTexture, at date: Date, delta: Double, time: CFTimeInterval,
                      whenScheduled: @escaping @Sendable () -> Void, onComplete: @escaping @Sendable () -> Void) throws {
        guard let scene, let renderer else { return }
        let aspect = Double(texture.width) / Double(texture.height)
        shownSpacing += (spacing - shownSpacing) * (reducesMotion ? 1 : 1 - exp(-14 * delta))
        if abs(spacing - shownSpacing) < 0.001 { shownSpacing = spacing }
        let clear = shownView == .movement ? clearness : 0
        shownClearness += (clear - shownClearness) * (reducesMotion ? 1 : 1 - exp(-9 * delta))
        if abs(clear - shownClearness) < 0.002 { shownClearness = clear }
        orbit.fit(aspect: aspect, spacing: shownSpacing, takesTime: !reducesMotion)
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
        let inside = runWorks(at: date, delta: delta, time: time)
        // The wheels turn the hands while they can be seen.
        if inside != nil, let works { reading = works.reading(over: reading) }
        reading.bezel = secondZoneTurn.angle(towards: reading.bezel, delta: delta)
        if bezelClicks.hasClicked(at: reading.bezel + bezel.angle), playsSound { BezelSound.shared.play() }

        let brightness = leastLight + (1 - leastLight) * Ease.smooth(light)
        let frame = Frame(shotIndex: 0, side: .left, camera: orbit.pose, light: brightness, lightAngle: orbit.light,
                          lume: pow(1 - brightness, 2), clock: 0, bezel: bezel.angle, setting: 0)
        scene.apply(frame, framing: orbit.framing(aspect: aspect), reading: reading, aspect: aspect, inside: inside)
        if isOpen { scene.prepareForPointing() }
        updateLabel(in: scene)
        let actions = try scene.prepare()
        try renderer.updateAndRender(
            deltaTime: delta, cameraOutput: .init(.singleProjection(colorTexture: texture)),
            whenScheduled: { _ in whenScheduled() }, onComplete: { _ in onComplete() }, actionsBeforeRender: actions
        )
    }

    private func updateFrameRate(of link: CADisplayLink) {
        // Half as many are enough for the hands alone.
        let isBusy = isOpen || orbit.isMoving || bezel.isMoving || light != (isLit ? 1 : 0) || CACurrentMediaTime() - lastTouch < 1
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

    /// Back to how it was at first, bezel and crown and all.
    @objc func resetView(_ sender: Any?) {
        touch()
        clearness = 0
        orbit.reset(takesTime: !reducesMotion)
        bezel.reset()
        spacing = 1
        if isOpen { works?.setRight(takesTime: !reducesMotion) }
        onChange?()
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

    /// Nil while the bezel is somewhere else, with the watch apart.
    private func placeOnBezel(of event: NSEvent) -> SIMD2<Double>? {
        apart > 0 ? nil : orbit.placeOnBezel(place(of: event), aspect: aspect)
    }

    private func point(of event: NSEvent) -> SIMD2<Double> {
        let point = convert(event.locationInWindow, from: nil)
        return [point.x, point.y]
    }

    /// Nil without the movement: only that makes it do anything.
    private var crownPlace: CrownGrip.Place? {
        guard shownView != .outside, let works, bounds.width > 0, bounds.height > 0 else { return nil }
        return CrownGrip.Place(in: orbit, size: bounds.size, spreading: apart, pulled: works.pose.out)
    }

    /// Whatever was held is let go of, without a push.
    private func dropWatch() {
        dragPoint = nil
        bezel.letGo()
        crown.letGo()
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
        let point = point(of: event)
        if crownPlace?.contains(point) == true {
            crown.take(at: point)
        } else if let place = placeOnBezel(of: event), BezelGrip.isOnRing(place) {
            bezel.take(at: place)
        }
        NSCursor.closedHand.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let last = dragPoint else { return }
        touch()
        if crown.isHeld {
            guard let crownPlace else { return }
            let (turn, pull) = crown.drag(to: point(of: event), crown: crownPlace)
            if turn != 0 { turnCrown(by: turn) }
            if pull != 0, let position = CrownPosition(rawValue: min(max(crownPosition.rawValue + pull, 0), 2)) {
                pullCrown(to: position)
            }
            return
        }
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
        if crown.isHeld {
            crown.letGo()
        } else if bezel.isHeld {
            bezel.letGo()
        } else if !reducesMotion, event.timestamp - dragTime < 0.05 {
            // Still moving when let go.
            orbit.release(at: dragSpeed)
        }
        dragPoint = nil
        point(at: event)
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
    override func mouseExited(with event: NSEvent) {
        titleBar.isShown = false
        pointed = nil
    }

    override func mouseMoved(with event: NSEvent) {
        titleBar.isShown = isInTitleBar(event)
        point(at: event)
        updateCursor(for: event)
    }

    /// The pointer isn't followed while another window is in front.
    func resignKey() {
        titleBar.isShown = false
        pointed = nil
    }

    override func cursorUpdate(with event: NSEvent) { updateCursor(for: event) }

    /// A hand over the bezel and the crown, which can be taken hold of.
    private func updateCursor(for event: NSEvent) {
        let isInView = !isInTitleBar(event)
        let isOnCrown = isInView && crownPlace?.contains(point(of: event)) ?? false
        let isOnBezel = isInView && placeOnBezel(of: event).map(BezelGrip.isOnRing) ?? false
        (isOnCrown || isOnBezel ? NSCursor.openHand : .arrow).set()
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

/// Says what the pointer is on, right beside it.
@MainActor
private final class PartLabel: NSGlassEffectView {
    private let name = NSTextField(labelWithString: "")
    private let about = NSTextField(wrappingLabelWithString: "")
    private static let margin = NSSize(width: 14, height: 9)
    private static let widest = 230.0
    private var shown: PartName?

    init() {
        super.init(frame: .zero)
        name.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        about.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        about.textColor = .secondaryLabelColor
        about.isSelectable = false
        about.preferredMaxLayoutWidth = Self.widest
        let texts = NSView()
        for text in [name, about] {
            text.translatesAutoresizingMaskIntoConstraints = false
            texts.addSubview(text)
            text.leadingAnchor.constraint(equalTo: texts.leadingAnchor, constant: Self.margin.width).isActive = true
            text.trailingAnchor.constraint(lessThanOrEqualTo: texts.trailingAnchor, constant: -Self.margin.width).isActive = true
        }
        NSLayoutConstraint.activate([
            name.topAnchor.constraint(equalTo: texts.topAnchor, constant: Self.margin.height),
            about.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 2),
            about.bottomAnchor.constraint(equalTo: texts.bottomAnchor, constant: -Self.margin.height),
        ])
        cornerRadius = 14
        contentView = texts
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The watch under it can still be turned.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ part: PartName, at point: NSPoint, in area: NSRect) {
        if part != shown {
            shown = part
            name.stringValue = part.name
            about.stringValue = part.about
            setFrameSize(contentView?.fittingSize ?? .zero)
        }
        // Above the pointer, unless there's no room.
        let above = point.y + 14
        let y = above + frame.height <= area.maxY - 6 ? above : point.y - frame.height - 24
        let x = min(max(point.x - frame.width / 2, area.minX + 8), max(area.minX + 8, area.maxX - frame.width - 8))
        setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
        isHidden = false
    }
}

private extension NSRect {
    func inset(by insets: NSEdgeInsets) -> NSRect {
        NSRect(x: minX + insets.left, y: minY + insets.bottom, width: width - insets.left - insets.right,
               height: height - insets.top - insets.bottom)
    }
}
