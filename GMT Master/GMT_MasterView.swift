import ScreenSaver
import SwiftUI

/// The screen saver.
@objc(GMT_MasterView)
final class GMT_MasterView: ScreenSaverView {
    private let watchView: WatchClockView
    private var optionsWindow: NSWindow?
    /// The small picture in System Settings. Judged by size too, as some systems call every view a preview.
    private let isThumbnail: Bool

    private var activity: NSObjectProtocol?
    private var isRunning = false
    private var resumesInWindow = false

    /// The host process can hold several of these: one for each display and the preview in System Settings.
    private static let views = NSHashTable<GMT_MasterView>.weakObjects()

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

        // From macOS 27 the system takes the views away itself, and its process also holds the preview in
        // System Settings, which must live on.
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
        Self.endIdleHost()
    }

    /// The system keeps its screen saver process, and all the memory the renderer took, for some time after the last
    /// view has gone. End it, but never while anything is left: a preview, another display or a sheet.
    private static func endIdleHost() {
        guard ProcessInfo.processInfo.processName.hasPrefix("legacyScreenSaver") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            // A view may be let go some time after it has left its window.
            if views.allObjects.allSatisfy({ $0.window == nil && $0.optionsWindow?.isVisible != true }) { exit(0) }
        }
    }

    // MARK: - Running

    override func startAnimation() {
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
        watchView.start()
    }

    override func stopAnimation() {
        super.stopAnimation()
        isRunning = false
        resumesInWindow = false
        watchView.stop()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    /// The host may discard a view without stopping it, and the system's animation timer would then keep it alive.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil, isRunning {
            stopAnimation()
            resumesInWindow = true
        }
        if window == nil {
            Self.endIdleHost()
        } else if resumesInWindow {
            startAnimation()
        }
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
                ($0.isRunning && !$0.isThumbnail) || $0.optionsWindow?.isVisible == true
            }
            guard !isNeeded else { return }
            exit(0)
        }
    }

    // MARK: - Options

    /// Where the system's screen saver process keeps a saver's settings.
    private static var defaults: UserDefaults? { ScreenSaverDefaults(forModuleWithName: "com.notaris.GMT-Master") }

    override var hasConfigureSheet: Bool { true }

    override var configureSheet: NSWindow? {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        // Each sheet closes itself, however many the host asks for.
        let options = OptionsView(settings: .load(from: Self.defaults)) { [weak self, weak window] newSettings in
            self?.close(window, saving: newSettings)
        }
        let content = NSHostingView(rootView: options)
        window.setContentSize(content.fittingSize)
        window.contentView = content
        optionsWindow = window
        return window
    }

    private func close(_ window: NSWindow?, saving newSettings: SaverSettings?) {
        if let newSettings {
            let defaults = Self.defaults
            newSettings.save(to: defaults)
            // This process may be ended at any time.
            defaults?.synchronize()
            for view in Self.views.allObjects { view.watchView.settings = newSettings }
        }
        guard let window else { return }
        if let parent = window.sheetParent { parent.endSheet(window) } else { window.close() }
        if optionsWindow === window { optionsWindow = nil }
    }
}
