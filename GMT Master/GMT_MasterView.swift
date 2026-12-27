import OSLog
import ScreenSaver

/// The screen saver.
@objc(GMT_MasterView)
final class GMT_MasterView: ScreenSaverView {
    private let watchView: WatchClockView
    private var options: OptionsPresenter?
    /// The small picture in System Settings. Judged by size too, as some systems call every view a preview.
    private let isThumbnail: Bool

    private var activity: NSObjectProtocol?
    private var isRunning = false
    private var resumesInWindow = false
    /// Whether the system has started or stopped this view since it entered its window.
    private var wasToldToRun = false
    private var forgottenCheck: Task<Void, Never>?

    /// The host process can hold several of these: one for each display and the preview in System Settings.
    private static let views = NSHashTable<GMT_MasterView>.weakObjects()
    /// Whether this is the process System Settings gets Options from. It must never be ended.
    private static var hasShownOptions = false

    override init?(frame: NSRect, isPreview: Bool) {
        isThumbnail = isPreview && frame.width < 600
        watchView = WatchClockView(frame: NSRect(origin: .zero, size: frame.size), settings: .load(from: Self.defaults),
                                   isAlone: isThumbnail)
        super.init(frame: frame, isPreview: isPreview)
        // The watch draws itself with a display link; there is nothing for animateOneFrame to do.
        animationTimeInterval = 1

        watchView.autoresizingMask = [.width, .height]
        addSubview(watchView)

        Self.views.add(self)
        Stage.shared.restartsWhenJoined = true

        // From macOS 27 the system takes the views away itself. Never end its process there, however idle it looks:
        // System Settings keeps its connection to it, and without it Options no longer opens.
        if #available(macOS 27, *) { return }
        // Before that the process outlives the screen saver and keeps the old view running unseen,
        // so listen for the end ourselves.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(screenSaverWillStop),
            name: Notification.Name("com.apple.screensaver.willstop"), object: nil,
            // The host is never the active app, and notifications otherwise wait until it is.
            suspensionBehavior: .deliverImmediately
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    isolated deinit {
        DistributedNotificationCenter.default().removeObserver(self)
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
    }

    // MARK: - Running

    override func startAnimation() {
        log("started")
        wasToldToRun = true
        // If it had started by itself it just carries on: beginning again would show the clock twice.
        run(skippingOpening: false)
    }

    private func run(skippingOpening: Bool) {
        super.startAnimation()
        isRunning = true
        resumesInWindow = false
        // They may have been changed through another view.
        watchView.settings = .load(from: Self.defaults)
        if activity == nil {
            // The host is never the active app, so without this App Nap slows the drawing down.
            // The Mac may still go to sleep on its own.
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Drawing the screen saver"
            )
        }
        watchView.start(skippingOpening: skippingOpening)
    }

    override func stopAnimation() {
        log("stopped")
        super.stopAnimation()
        isRunning = false
        wasToldToRun = true
        resumesInWindow = false
        watchView.stop()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    /// The host may discard a view without stopping it, and the system's animation timer would then keep it alive.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        log(window == nil ? "left its window" : "entered a window")
        if window == nil, isRunning {
            stopAnimation()
            resumesInWindow = true
        }
        if window == nil {
            // The host may keep a discarded view, and its process, for a long time.
            watchView.unload()
            wasToldToRun = false
            // System Settings has moved on to another view, and Options with it.
            options?.close()
        } else if resumesInWindow {
            startAnimation()
        } else {
            startIfForgotten()
        }
    }

    // MARK: - Starting unasked

    /// When Options closes, macOS 27 replaces the preview in System Settings with a new one and never starts it, which
    /// would leave it black. So a view that nobody has started soon after it entered a window starts itself.
    /// The system takes it out of its window when it's done with it, and that stops it.
    private func startIfForgotten() {
        guard #available(macOS 27, *) else { return }
        forgottenCheck?.cancel()
        forgottenCheck = Task { [weak self] in
            // The system starts its full-screen views half a second after they open, so give it three times that.
            // In short steps, so that time in which the process was too busy to be told doesn't count.
            for _ in 0..<15 {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
            }
            // The process behind Options has a view as well, of no size to speak of.
            guard let self, window != nil, !wasToldToRun, !isRunning, bounds.width >= 100 else { return }
            log("starts itself")
            run(skippingOpening: true)
        }
    }

    private func log(_ event: String) {
        let size = "\(Int(bounds.width))x\(Int(bounds.height))"
        let name = String(UInt(bitPattern: ObjectIdentifier(self).hashValue), radix: 16)
        Logger.saver.notice("View \(name, privacy: .public) \(event, privacy: .public): \(size, privacy: .public), preview \(self.isPreview)")
    }

    override func draw(_ rect: NSRect) {
        NSColor.black.setFill()
        rect.fill()
    }

    @objc private func screenSaverWillStop(_ notification: Notification) {
        // The preview in System Settings lives on.
        guard !isThumbnail else { return }
        stopAnimation()
        // Without this, each activation leaves another copy of the saver in memory. The delay lets the system
        // finish dismissing it. If the screen saver has started again by then, this process is showing it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            let isNeeded = Self.views.allObjects.contains {
                $0.isRunning || $0.options?.isShowing == true
            }
            guard !isNeeded, !Self.hasShownOptions else { return }
            exit(0)
        }
    }

    // MARK: - Options

    /// Where the system's screen saver process keeps a saver's settings.
    private static var defaults: UserDefaults? { ScreenSaverDefaults(forModuleWithName: "com.notaris.GMT-Master") }

    override var hasConfigureSheet: Bool { true }

    override var configureSheet: NSWindow? {
        // Whatever an earlier click left behind.
        options?.close()
        // The host may have dropped this view by the time Options closes, and the buttons must work all the same.
        let options = OptionsPresenter(settings: .load(from: Self.defaults)) { Self.finishOptions(saving: $0) }
        self.options = options
        Self.hasShownOptions = true
        options.watch()
        return options.sheet
    }

    private static func finishOptions(saving newSettings: SaverSettings?) {
        guard let newSettings else { return }
        let defaults = defaults
        newSettings.save(to: defaults)
        // This process may be ended at any time.
        defaults?.synchronize()
        for view in views.allObjects { view.watchView.settings = newSettings }
    }
}
