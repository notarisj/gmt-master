import SwiftUI

/// The watch with the clock over it: the whole picture, for the screen saver and the wallpaper.
@MainActor
final class WatchClockView: NSView {
    var settings: SaverSettings {
        didSet { applySecondPlace() }
    }

    private let watchView: WatchRenderView
    private let clock = ClockModel()

    init(frame: NSRect, settings: SaverSettings, maximumFrameRate: Float = 60) {
        self.settings = settings
        watchView = WatchRenderView(
            frame: NSRect(origin: .zero, size: frame.size),
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            maximumFrameRate: maximumFrameRate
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
        watchView.onFrame = { [weak self] frame in self?.updateClock(for: frame) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func start() { watchView.start() }
    func stop() { watchView.stop() }

    private func applySecondPlace() {
        let place = settings.secondPlace
        watchView.secondTimeZone = place.flatMap { TimeZone(identifier: $0.id) }
        clock.secondPlace = place
    }

    private func updateClock(for frame: Frame) {
        let isVisible = settings.showsClock && frame.clock > 0.02
        // Change sides only while hidden.
        if !isVisible || !clock.isVisible, clock.side != frame.side { clock.side = frame.side }
        if clock.isVisible != isVisible { clock.isVisible = isVisible }
    }
}
