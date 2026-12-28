import AppKit
import OSLog
import QuartzCore
import RealityKit

/// Draws the watch straight to a Metal layer, in step with the display.
@MainActor
final class WatchRenderView: NSView, Performer {
    /// Called for each frame drawn, so the clock can follow the same choreography.
    var onFrame: ((Frame, Content) -> Void)?
    var showsClock = true
    var playsBezelSound = true
    /// The time zone read on the bezel; nil leaves it at 12.
    var secondTimeZone: TimeZone?

    /// Which watch is drawn, and how finely.
    var version = WatchVersion() {
        didSet { if version != oldValue, scene != nil || loading != nil { reload() } }
    }

    /// Seconds each shot lasts, on every display.
    var shotDuration: Double {
        get { stage.shotDuration }
        set { stage.shotDuration = newValue }
    }

    private let metalLayer = CAMetalLayer()
    private var choreography = Choreography()
    private let targetFrameRate: Double
    private var pacing: FramePacing
    private var renderer: RealityRenderer?
    private var scene: WatchScene?
    private var loading: Task<Void, Never>?

    private var displayLink: CADisplayLink?
    private let stage = Stage.shared
    private var elapsed = 0.0
    /// Whether the picture is black and can be left alone, while this display shows only the clock.
    private var isBlank = false
    private var bezelTurn = BezelTurn()
    private var bezelClicks = BezelClicks()
    /// Worked out once, as the shortest way changes direction at ten past four.
    private var settingOffset: TimeInterval?
    private var framings: (layout: ScreenLayout, shots: [Framing])?
    private var lastTimestamp: CFTimeInterval?
    private var framesInFlight = 0
    /// While the system has no room for another frame: when to ask again, and how long to leave it after that.
    private var pausedUntil: CFTimeInterval = 0
    private var pause = 1.0
    private var checkedMinute = 0
    /// Counts starts, so that a frame finishing late isn't taken off a newer count.
    private var run = 0

    private static let maximumFramesInFlight = 2
    /// Enough for a 4K display. Bigger ones are scaled up, rather than spending the GPU on a screen saver.
    private static let maximumPixels = 3_840.0 * 2_160

    init(frame: NSRect, targetFrameRate: Double) {
        self.targetFrameRate = targetFrameRate
        pacing = FramePacing(target: targetFrameRate)
        super.init(frame: frame)
        wantsLayer = true
        metalLayer.device = MTLCreateSystemDefaultDevice()
        metalLayer.pixelFormat = .bgra8Unorm_srgb
        metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        metalLayer.isOpaque = true
        metalLayer.backgroundColor = .black
        metalLayer.maximumDrawableCount = 3
        // Give up on a frame rather than block the main thread when the display has gone away.
        metalLayer.allowsNextDrawableTimeout = true
        setAccessibilityElement(false)

        updateReduceMotion()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(updateReduceMotion),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(powerStateChanged), name: .NSProcessInfoPowerStateDidChange, object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func makeBackingLayer() -> CALayer { metalLayer }

    // MARK: - Running

    func start() {
        load()
        guard displayLink == nil else { return }
        // The Mac may have travelled since.
        checkedMinute = 0
        lastTimestamp = nil
        run += 1
        framesInFlight = 0
        pausedUntil = 0
        pause = 1
        settingOffset = nil
        pacing.restart()
        let link = displayLink(target: DisplayLinkTarget(self), selector: #selector(DisplayLinkTarget.step))
        link.add(to: .main, forMode: .common)
        displayLink = link
        isBlank = false
        updateFrameRate()
        stage.join(self)
    }

    private func updateFrameRate() {
        pacing.target = ProcessInfo.processInfo.isLowPowerModeEnabled ? min(30, targetFrameRate) : targetFrameRate
        pacing.setRefreshRate(window?.screen?.maximumFramesPerSecond ?? 0)
        let rate = Float(pacing.rate)
        guard let displayLink, displayLink.preferredFrameRateRange.preferred != rate else { return }
        displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
    }

    /// Posted on any thread.
    @objc nonisolated private func powerStateChanged() {
        Task { @MainActor in self.updateFrameRate() }
    }

    @objc private func updateReduceMotion() {
        choreography.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        framings = nil
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        loading?.cancel()
        loading = nil
    }

    /// Stops, and gives back the memory the model and the renderer take.
    func unload() {
        stop()
        letGo()
        renderer = nil
        scene = nil
        metalLayer.drawableSize = CGSize(width: 1, height: 1)
    }

    /// The GPU may still be drawing with them. It also makes coming straight back quick.
    private func letGo() {
        if let scene, let renderer {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { withExtendedLifetime((scene, renderer)) {} }
        }
    }

    /// Not so for the small preview in System Settings, which is better quiet.
    private var coversDisplay: Bool {
        // The system doesn't always say which display a screen saver's window is on.
        let screens = window?.screen.map { [$0] } ?? NSScreen.screens
        return screens.contains { bounds.width >= $0.frame.width - 1 && bounds.height >= $0.frame.height * 0.9 }
    }

    var displayOrigin: CGPoint? {
        guard displayLink != nil, let window else { return nil }
        return window.screen?.frame.origin ?? window.frame.origin
    }

    private func load() {
        if scene == nil, loading == nil { reload() }
    }

    /// What there is goes on being drawn until the other is ready.
    private func reload() {
        loading?.cancel()
        loading = Task { [weak self, version] in
            do {
                let scene = try await WatchScene.load(version, from: Bundle(for: WatchRenderView.self))
                guard !Task.isCancelled, let self else { return }
                let renderer = try RealityRenderer()
                renderer.entities.append(contentsOf: [scene.root])
                renderer.activeCamera = scene.camera
                renderer.cameraSettings.colorBackground = .color(CGColor(gray: 0, alpha: 1))
                renderer.cameraSettings.antialiasing = .multisample4X
                letGo()
                self.renderer = renderer
                isBlank = false
                self.scene = scene
                // Another watch may need another place.
                self.framings = nil
                self.loading = nil
            } catch {
                // Once stopped, `loading` belongs to a later start.
                guard !Task.isCancelled else { return }
                Logger.saver.error("Couldn't load the watch: \(error.localizedDescription, privacy: .public)")
                self?.loading = nil
            }
        }
    }

    // MARK: - Drawing

    fileprivate func step(_ link: CADisplayLink) {
        guard let scene, let renderer, CACurrentMediaTime() >= pausedUntil else { return }
        let delta = min(max(link.targetTimestamp - (lastTimestamp ?? link.targetTimestamp), 0), 0.1)
        lastTimestamp = link.targetTimestamp
        pacing.advance(by: delta)
        // The view may have moved to another display, or the pace changed.
        updateFrameRate()
        // The opening waits for the model.
        elapsed = stage.elapsed(at: link.targetTimestamp)

        if choreography.shotDuration != stage.shotDuration {
            choreography.shotDuration = stage.shotDuration
            framings = nil
        }
        let role = stage.role(of: self, at: elapsed, showsClock: showsClock)
        var frame = choreography.frame(at: elapsed, shotOffset: role.shotOffset)
        onFrame?(frame, role.content)

        if updateDrawableSize() || role.content != .clock { isBlank = false }
        if isBlank {
            pacing.frameDrawn()
            return
        }
        if role.content == .clock {
            frame.light = 0
            frame.lume = 0
        }
        let size = metalLayer.drawableSize
        guard size.width >= 1, size.height >= 1, framesInFlight < Self.maximumFramesInFlight else { return }
        guard let nextDrawable = metalLayer.nextDrawable() else {
            // That took a second, on the thread every display and System Settings depend on. Ask less and less often.
            pausedUntil = CACurrentMediaTime() + pause
            pause = min(pause * 2, 8)
            return
        }
        pause = 1
        // Only handed on to be presented, which Metal allows from any thread.
        nonisolated(unsafe) let drawable = nextDrawable

        // Show the time at which this frame will be on screen.
        let date = ExactTime.shared.date(ahead: max(0, link.targetTimestamp - CACurrentMediaTime()))
        let minute = Int(date.timeIntervalSinceReferenceDate / 60)
        if minute != checkedMinute {
            checkedMinute = minute
            NSTimeZone.resetSystemTimeZone()
        }
        let home = TimeZone.current
        var setting = 0.0
        if frame.setting > 0 {
            let offset = settingOffset ?? Movement.settingOffset(at: date, home: home)
            settingOffset = offset
            setting = frame.setting * offset
        }
        var reading = Movement.reading(at: date, setting: setting, home: home, second: secondTimeZone)
        reading.bezel = bezelTurn.angle(towards: reading.bezel, delta: delta)
        if bezelClicks.hasClicked(at: reading.bezel + frame.bezel), playsBezelSound, frame.light > 0.05, coversDisplay {
            BezelSound.shared.play()
        }
        let layout = ScreenLayout(aspect: size.width / size.height, content: role.content)
        let shots = framings.flatMap { $0.layout == layout ? $0.shots : nil } ?? choreography.framings(for: layout, of: scene.model)
        framings = (layout, shots)
        scene.apply(frame, framing: shots[frame.shotIndex % shots.count], reading: reading, aspect: layout.aspect)

        framesInFlight += 1
        let run = run
        do {
            let actions = try scene.prepare()
            let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: drawable.texture))
            try renderer.updateAndRender(
                deltaTime: delta,
                cameraOutput: output,
                whenScheduled: { _ in drawable.present() },
                onComplete: { [weak self] _ in
                    Task { @MainActor in self?.frameFinished(run: run) }
                },
                actionsBeforeRender: actions
            )
            pacing.frameDrawn()
            isBlank = role.content == .clock
        } catch {
            frameFinished(run: run)
            Logger.saver.error("Couldn't draw a frame: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func frameFinished(run: Int) {
        if run == self.run { framesInFlight = max(0, framesInFlight - 1) }
    }

    /// - Returns: whether it changed.
    private func updateDrawableSize() -> Bool {
        let scale = window?.backingScaleFactor ?? 2
        var size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let excess = size.width * size.height / Self.maximumPixels
        if excess > 1 {
            size.width /= excess.squareRoot()
            size.height /= excess.squareRoot()
        }
        size = CGSize(width: size.width.rounded(.down), height: size.height.rounded(.down))
        guard metalLayer.drawableSize != size else { return false }
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = size
        return true
    }
}

/// Stands between a display link and its view. The link keeps its target alive, so aiming it at the view would keep
/// one the host dropped without stopping drawing for ever.
@MainActor
private final class DisplayLinkTarget: NSObject {
    private weak var view: WatchRenderView?

    init(_ view: WatchRenderView) { self.view = view }

    @objc func step(_ link: CADisplayLink) {
        if let view { view.step(link) } else { link.invalidate() }
    }
}

extension Logger {
    static let saver = Logger(subsystem: "com.notaris.GMT-Master", category: "Saver")
}
