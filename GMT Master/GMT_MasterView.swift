import ScreenSaver
import SwiftUI
import CoreText

@objc(GMT_MasterView)
final class GMT_MasterView: ScreenSaverView {

    // Held for the screen saver's lifetime. ScreenSaverEngine's window never becomes key/main
    // and the process is never the "active app," so without this the system treats it as
    // background and applies App Nap-style scheduling throttling to our render-driving timers —
    // the GPU is idle, but our own update loop gets coarse, low-priority scheduling, which shows
    // up as visibly uneven frame pacing rather than a flat low cap. A standalone app window is
    // always key/active, so it never hits this path.
    private var activityToken: NSObjectProtocol?

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        // legacyScreenSaver paces the whole hosted window off this property, even though our
        // content is SwiftUI/Metal-driven and never calls animateOneFrame/draw(_:). Left unset,
        // its modern default is far below the documented 1/30s, which is the likely source of
        // the ~5fps ceiling.
        animationTimeInterval = 1.0 / 60.0
        registerFont()
        let hosting = NSHostingView(rootView: ContentView())
        hosting.frame = bounds
        hosting.autoresizingMask = [.width, .height]
        addSubview(hosting)

        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled, .automaticTerminationDisabled, .suddenTerminationDisabled],
            reason: "Screen saver rendering must not be App Nap throttled"
        )

        // legacyScreenSaver.appex on Sonoma+ never tears down the old instance when the
        // saver is dismissed — it just keeps animating it invisibly in the background and
        // spins up a fresh one on the next activation. Those orphaned instances pile up and
        // fight the live one for the GPU, which is why FPS degrades over time as a screensaver
        // (and never reproduces in a standalone app, which has no such lifecycle). Forcing the
        // process to exit on the stop notification is the documented workaround.
        if !isPreview {
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(willStop),
                name: Notification.Name("com.apple.screensaver.willstop"), object: nil
            )
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var hasConfigureSheet: Bool { false }
    override var configureSheet: NSWindow? { nil }

    @objc private func willStop(_ note: Notification) {
        // Slight delay: macOS can briefly relaunch the process mid-dismissal; exiting
        // immediately races that and the saver fails to reappear next time.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            exit(0)
        }
    }
}

private func registerFont() {
    guard let url = Bundle(for: GMT_MasterView.self)
        .url(forResource: "Egyptian 505 Regular", withExtension: "otf") else { return }
    var error: Unmanaged<CFError>?
    CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
}
