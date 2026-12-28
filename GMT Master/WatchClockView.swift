import SwiftUI

/// The watch with the clock over it: the whole picture, for the screen saver and the wallpaper.
@MainActor
final class WatchClockView: NSView {
    var settings: SaverSettings {
        didSet { applySettings() }
    }

    private let watchView: WatchRenderView
    private let clock = ClockModel()

    init(frame: NSRect, settings: SaverSettings, targetFrameRate: Double = 60) {
        self.settings = settings
        watchView = WatchRenderView(
            frame: NSRect(origin: .zero, size: frame.size),
            targetFrameRate: targetFrameRate
        )
        super.init(frame: frame)

        let clockView = NSHostingView(rootView: ClockOverlay(model: clock))
        clockView.sizingOptions = []
        for view in [watchView, clockView] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        applySettings()
        watchView.onFrame = { [weak self] frame, content in self?.updateClock(for: frame, content: content) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func start() { watchView.start() }
    func stop() { watchView.stop() }
    /// Lets go of the model and the renderer. Starting again loads them.
    func unload() { watchView.unload() }

    private func applySettings() {
        let place = settings.secondPlace
        watchView.secondTimeZone = place.flatMap { TimeZone(identifier: $0.id) }
        clock.secondPlace = place
        watchView.showsClock = settings.showsClock
        watchView.playsBezelSound = settings.playsBezelSound
        watchView.shotDuration = Double(settings.shotDuration)
        watchView.isDetailed = settings.isDetailed
        ExactTime.shared.server = settings.timeServer.trimmingCharacters(in: .whitespaces)
    }

    private func minute(of date: Date) -> Double { (date.timeIntervalSinceReferenceDate / 60).rounded(.down) }

    private func updateClock(for frame: Frame, content: Content) {
        let isVisible = settings.showsClock && content != .watch && frame.clock > 0.02
        // These change in the dark between shots. If a display goes in the middle of one, the watch moves at once,
        // and the clock has to move with it to stay clear.
        if content != .watch {
            if clock.side != frame.side { clock.side = frame.side }
            if clock.content != content { clock.content = content }
        }
        let moment = ExactTime.shared.date()
        if minute(of: moment) != minute(of: clock.moment) { clock.moment = moment }
        if clock.isVisible != isVisible { clock.isVisible = isVisible }
    }
}
