import OSLog
import ScreenSaver

/// The picture on one display.
final class SaverView: ScreenSaverView {
    private let watchView: WatchClockView
    private var activity: NSObjectProtocol?
    private var isRunning = false
    /// Whether the system has stopped this view and not started it since.
    private var isStopped = false
    private var unloading: Task<Void, Never>?
    /// Whether the system has let go of this view for good.
    private var isFinished = false
    private var resuming: Task<Void, Never>?
    /// When the system last let go of any of the views.
    private static var lastFinish: ContinuousClock.Instant?

    init() {
        watchView = WatchClockView(frame: .zero, settings: .load(from: SaverSettings.defaults))
        // It never fails; the initializer only allows for it.
        super.init(frame: .zero, isPreview: false)!
        watchView.autoresizingMask = [.width, .height]
        addSubview(watchView)
        Stage.shared.restartsWhenJoined = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    isolated deinit {
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
    }

    // MARK: - Running

    // The system doesn't always start a view it has put in a window, nor stop one it takes out. So being in a window,
    // with a size, is what counts. System Settings' own process never gives its view a size, and so never draws.

    override func startAnimation() {
        super.startAnimation()
        resuming?.cancel()
        isStopped = false
        update()
    }

    override func stopAnimation() {
        super.stopAnimation()
        isStopped = true
        update()
        resumeIfStillShown()
    }

    /// The system has finished with this view.
    func finish() {
        isFinished = true
        Self.lastFinish = .now
        update()
    }

    /// Stopping one view stops every view in the process, and the system doesn't start the others again: the preview in
    /// System Settings when the screen saver ends, or the other displays when one is unplugged. So if a view was let go
    /// at about the same time, the stop was meant for that one, and this one carries on.
    private func resumeIfStillShown() {
        resuming?.cancel()
        resuming = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.5))
            guard !Task.isCancelled, let self, isStopped, !isFinished, window != nil,
                  let lastFinish = Self.lastFinish, lastFinish.duration(to: .now) < .seconds(2) else { return }
            startAnimation()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        update()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        update()
    }

    private func update() {
        let shouldRun = window != nil && !bounds.isEmpty && !isStopped && !isFinished
        guard shouldRun != isRunning else { return }
        isRunning = shouldRun
        Logger.saver.notice("\(shouldRun ? "Runs" : "Stops", privacy: .public) at \(Int(self.bounds.width))x\(Int(self.bounds.height))")
        if shouldRun {
            let defaults = SaverSettings.defaults
            // Options may have changed them in its own process.
            defaults?.synchronize()
            watchView.settings = .load(from: defaults)
            // The process is never the active app, so without this App Nap slows the drawing down.
            // The Mac may still go to sleep on its own.
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Drawing the screen saver"
            )
            unloading?.cancel()
            watchView.start()
        } else {
            watchView.stop()
            unloadSoon()
            if let activity { ProcessInfo.processInfo.endActivity(activity) }
            activity = nil
        }
    }

    /// The system keeps the view, and the process, for next time. So give back the memory, unless it starts again at once.
    private func unloadSoon() {
        unloading?.cancel()
        unloading = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, let self, !isRunning else { return }
            watchView.unload()
        }
    }

    override func draw(_ rect: NSRect) {
        NSColor.black.setFill()
        rect.fill()
    }
}
