import AppKit
import OSLog
import QuartzCore
import RealityKit

/// Draws the watch straight to a Metal layer, in step with the display.
@MainActor
final class WatchRenderView: NSView {
    /// Called for each frame drawn, so the clock can follow the same choreography.
    var onFrame: ((Frame) -> Void)?
    /// The time zone read on the bezel; nil leaves it at 12.
    var secondTimeZone: TimeZone?

    private let metalLayer = CAMetalLayer()
    private let choreography: Choreography
    private let maximumFrameRate: Float
    private var renderer: RealityRenderer?
    private var scene: WatchScene?
    private var loading: Task<Void, Never>?

    private var displayLink: CADisplayLink?
    private var elapsed = 0.0
    private var bezelTurn = BezelTurn()
    private var lastTimestamp: CFTimeInterval?
    private var framesInFlight = 0

    private static let maximumFramesInFlight = 2
    /// Enough for a 4K display. Bigger ones are scaled up, rather than spending the GPU on a screen saver.
    private static let maximumPixels = 3_840.0 * 2_160

    init(frame: NSRect, reduceMotion: Bool, maximumFrameRate: Float) {
        self.maximumFrameRate = maximumFrameRate
        choreography = Choreography(reduceMotion: reduceMotion)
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
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func makeBackingLayer() -> CALayer { metalLayer }

    // MARK: - Running

    func start() {
        load()
        guard displayLink == nil else { return }
        lastTimestamp = nil
        let link = displayLink(target: self, selector: #selector(step))
        let rate: Float = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : maximumFrameRate
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: rate, preferred: rate)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        loading?.cancel()
        loading = nil
    }

    private func load() {
        guard scene == nil, loading == nil else { return }
        loading = Task { [weak self] in
            do {
                let scene = try await WatchScene.load(from: Bundle(for: WatchRenderView.self))
                guard !Task.isCancelled, let self else { return }
                let renderer = try RealityRenderer()
                renderer.entities.append(contentsOf: [scene.root])
                renderer.activeCamera = scene.camera
                renderer.cameraSettings.colorBackground = .color(CGColor(gray: 0, alpha: 1))
                renderer.cameraSettings.antialiasing = .multisample4X
                self.renderer = renderer
                self.scene = scene
                self.loading = nil
            } catch {
                Logger.saver.error("Couldn't load the watch: \(error.localizedDescription, privacy: .public)")
                self?.loading = nil
            }
        }
    }

    // MARK: - Drawing

    @objc private func step(_ link: CADisplayLink) {
        guard let scene, let renderer else { return }
        // The opening waits for the model. A stall, or a sleep, pauses the choreography instead of skipping ahead.
        let delta = min(max(link.targetTimestamp - (lastTimestamp ?? link.targetTimestamp), 0), 0.1)
        lastTimestamp = link.targetTimestamp
        elapsed += delta

        let frame = choreography.frame(at: elapsed)
        onFrame?(frame)

        updateDrawableSize()
        let size = metalLayer.drawableSize
        guard size.width >= 1, size.height >= 1, framesInFlight < Self.maximumFramesInFlight,
              let nextDrawable = metalLayer.nextDrawable() else { return }
        // Only handed on to be presented, which Metal allows from any thread.
        nonisolated(unsafe) let drawable = nextDrawable

        // Show the time at which this frame will be on screen.
        let date = Date(timeIntervalSinceNow: max(0, link.targetTimestamp - CACurrentMediaTime()))
        let home = TimeZone.current
        let setting = frame.setting > 0 ? frame.setting * Movement.settingOffset(at: date, home: home) : 0
        var reading = Movement.reading(at: date, setting: setting, home: home, second: secondTimeZone)
        reading.bezel = bezelTurn.angle(towards: reading.bezel, delta: delta)
        scene.apply(frame, reading: reading, aspect: size.width / size.height)

        do {
            let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: drawable.texture))
            framesInFlight += 1
            try renderer.updateAndRender(
                deltaTime: delta,
                cameraOutput: output,
                whenScheduled: { _ in drawable.present() },
                onComplete: { [weak self] _ in
                    Task { @MainActor in self?.framesInFlight -= 1 }
                }
            )
        } catch {
            framesInFlight = max(0, framesInFlight - 1)
            Logger.saver.error("Couldn't draw a frame: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func updateDrawableSize() {
        let scale = window?.backingScaleFactor ?? 2
        var size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let excess = size.width * size.height / Self.maximumPixels
        if excess > 1 {
            size.width /= excess.squareRoot()
            size.height /= excess.squareRoot()
        }
        size = CGSize(width: size.width.rounded(.down), height: size.height.rounded(.down))
        if metalLayer.drawableSize != size {
            metalLayer.contentsScale = scale
            metalLayer.drawableSize = size
        }
    }
}

extension Logger {
    static let saver = Logger(subsystem: "com.notaris.GMT-Master", category: "Saver")
}
