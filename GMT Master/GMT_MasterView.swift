import ScreenSaver
import SwiftUI

/// The screen saver.
@objc(GMT_MasterView)
final class GMT_MasterView: ScreenSaverView {
    private let watchView: WatchClockView
    private var optionsWindow: NSWindow?

    private var activity: NSObjectProtocol?
    private var pendingExit: DispatchWorkItem?

    override init?(frame: NSRect, isPreview: Bool) {
        watchView = WatchClockView(frame: NSRect(origin: .zero, size: frame.size), settings: .load(from: Self.defaults))
        super.init(frame: frame, isPreview: isPreview)
        // The watch draws itself with a display link; there is nothing for animateOneFrame to do.
        animationTimeInterval = 1

        watchView.autoresizingMask = [.width, .height]
        addSubview(watchView)

        // The system's host process outlives the screen saver and keeps the old view running unseen,
        // so listen for the end ourselves.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(screenSaverWillStop),
            name: Notification.Name("com.apple.screensaver.willstop"), object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
    }

    // MARK: - Running

    override func startAnimation() {
        super.startAnimation()
        pendingExit?.cancel()
        pendingExit = nil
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
        watchView.stop()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    override func draw(_ rect: NSRect) {
        NSColor.black.setFill()
        rect.fill()
    }

    @objc private func screenSaverWillStop(_ notification: Notification) {
        // The preview in System Settings lives on.
        guard !isPreview else { return }
        stopAnimation()
        // Without this, each activation leaves another copy of the saver in memory. The delay lets the system
        // finish dismissing it, and starting again in the meantime cancels it.
        let exitHost = DispatchWorkItem { exit(0) }
        pendingExit = exitHost
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: exitHost)
    }

    // MARK: - Options

    /// Where the system's screen saver process keeps a saver's settings.
    private static var defaults: UserDefaults? { ScreenSaverDefaults(forModuleWithName: "com.notaris.GMT-Master") }

    override var hasConfigureSheet: Bool { true }

    override var configureSheet: NSWindow? {
        let options = OptionsView(settings: .load(from: Self.defaults)) { [weak self] newSettings in
            self?.closeOptions(saving: newSettings)
        }
        let content = NSHostingView(rootView: options)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: content.fittingSize), styleMask: [.titled],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = content
        optionsWindow = window
        return window
    }

    private func closeOptions(saving newSettings: SaverSettings?) {
        if let newSettings {
            newSettings.save(to: Self.defaults)
            watchView.settings = newSettings
        }
        guard let window = optionsWindow else { return }
        if let parent = window.sheetParent { parent.endSheet(window) } else { window.close() }
        optionsWindow = nil
    }
}
