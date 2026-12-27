import SwiftUI

/// The watch with the clock over it: the whole picture, for the screen saver and the wallpaper.
@MainActor
final class WatchClockView: NSView {
    var settings: SaverSettings {
        didSet { applySecondPlace() }
    }

    private let watchView: WatchRenderView
    private let clock = ClockModel()

    /// - Parameter isAlone: whether to show everything, whatever other displays do, as in a preview.
    init(frame: NSRect, settings: SaverSettings, targetFrameRate: Double = 60, isAlone: Bool = false) {
        self.settings = settings
        watchView = WatchRenderView(
            frame: NSRect(origin: .zero, size: frame.size),
            targetFrameRate: targetFrameRate,
            stage: isAlone ? Stage() : .shared
        )
        super.init(frame: frame)

        let clockView = NSHostingView(rootView: ClockOverlay(model: clock))
        clockView.sizingOptions = []
        for view in [watchView, clockView] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        applySecondPlace()
        watchView.onFrame = { [weak self] frame, content in self?.updateClock(for: frame, content: content) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// - Parameter skippingOpening: whether to begin with the lights already up.
    func start(skippingOpening: Bool = false) { watchView.start(skippingOpening: skippingOpening) }
    func stop() { watchView.stop() }
    /// Lets go of the model and the renderer. Starting again loads them.
    func unload() { watchView.unload() }

    private func applySecondPlace() {
        let place = settings.secondPlace
        watchView.secondTimeZone = place.flatMap { TimeZone(identifier: $0.id) }
        clock.secondPlace = place
        watchView.showsClock = settings.showsClock
    }

    private func updateClock(for frame: Frame, content: Content) {
        let isVisible = settings.showsClock && content != .watch && frame.clock > 0.02
        // Move only while hidden.
        if !isVisible || !clock.isVisible {
            if clock.side != frame.side { clock.side = frame.side }
            if content != .watch, clock.content != content { clock.content = content }
        }
        if clock.isVisible != isVisible { clock.isVisible = isVisible }
    }
}
