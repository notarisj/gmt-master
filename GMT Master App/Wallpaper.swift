import AppKit
import Observation

/// Keeps one wallpaper window on each display.
@MainActor
@Observable
final class Wallpaper {
    var isOn: Bool {
        didSet {
            UserDefaults.standard.set(isOn, forKey: Self.isOnKey)
            rebuild()
        }
    }

    /// Whether its item is in the menu bar while it's on.
    var showsMenuBarItem: Bool {
        didSet { UserDefaults.standard.set(showsMenuBarItem, forKey: Self.showsMenuBarItemKey) }
    }

    /// Whether the app is in the Dock while the wallpaper is on and a window is open.
    var showsDockIcon: Bool {
        didSet { UserDefaults.standard.set(showsDockIcon, forKey: Self.showsDockIconKey) }
    }

    /// Whether the bezel can be heard in the app's window. The wallpaper has a setting of its own.
    var playsBezelSoundInWindow: Bool {
        didSet { UserDefaults.standard.set(playsBezelSoundInWindow, forKey: Self.playsBezelSoundInWindowKey) }
    }

    var settings: SaverSettings {
        didSet {
            settings.save(to: .standard)
            useTimeServer()
            for window in windows { window.picture.settings = settings }
        }
    }

    private static let isOnKey = "ShowsWallpaper"
    private static let showsMenuBarItemKey = "ShowsMenuBarItem"
    private static let showsDockIconKey = "ShowsDockIcon"
    private static let playsBezelSoundInWindowKey = "PlaysBezelSoundInWindow"
    @ObservationIgnored private var windows: [WallpaperWindow] = []
    @ObservationIgnored private var displaysAreAsleep = false

    init() {
        isOn = UserDefaults.standard.bool(forKey: Self.isOnKey)
        showsMenuBarItem = UserDefaults.standard.object(forKey: Self.showsMenuBarItemKey) as? Bool ?? true
        showsDockIcon = UserDefaults.standard.object(forKey: Self.showsDockIconKey) as? Bool ?? true
        playsBezelSoundInWindow = UserDefaults.standard.object(forKey: Self.playsBezelSoundInWindowKey) as? Bool ?? true
        settings = .load(from: .standard)
        useTimeServer()

        NotificationCenter.default.addObserver(
            self, selector: #selector(displaysChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(displaysSlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displaysWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        rebuild()
    }

    /// The window goes by it too, with or without the wallpaper.
    private func useTimeServer() { ExactTime.shared.server = settings.timeServer.trimmingCharacters(in: .whitespaces) }

    @objc private func displaysChanged() {
        // Sent for more than displays coming and going, so keep the windows if nothing moved.
        guard isOn, windows.map(\.frame) != NSScreen.screens.map(\.frame) else { return }
        rebuild()
    }

    @objc private func displaysSlept() {
        displaysAreAsleep = true
        for window in windows { window.updateRunning(displaysAreAsleep: true) }
    }

    @objc private func displaysWoke() {
        displaysAreAsleep = false
        for window in windows { window.updateRunning(displaysAreAsleep: false) }
    }

    private func rebuild() {
        for window in windows { window.end() }
        windows = isOn ? NSScreen.screens.map { WallpaperWindow(screen: $0, settings: settings) } : []
        for window in windows {
            window.orderBack(nil)
            window.updateRunning(displaysAreAsleep: displaysAreAsleep)
        }
    }
}

/// A window the size of a display, above the system's wallpaper and below the desktop icons.
final class WallpaperWindow: NSWindow {
    let picture: WatchClockView
    private var displaysAreAsleep = false

    init(screen: NSScreen, settings: SaverSettings) {
        // Always on, so half the screen saver's frame rate.
        picture = WatchClockView(frame: NSRect(origin: .zero, size: screen.frame.size), settings: settings,
                                 targetFrameRate: 30)
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        backgroundColor = .black
        hasShadow = false
        animationBehavior = .none
        contentView = picture
        setFrame(screen.frame, display: false)
        NotificationCenter.default.addObserver(
            self, selector: #selector(occlusionChanged), name: NSWindow.didChangeOcclusionStateNotification, object: self
        )
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Borderless windows are otherwise pushed below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    @objc private func occlusionChanged() { updateRunning(displaysAreAsleep: displaysAreAsleep) }

    /// Draws only while some of it can be seen.
    func updateRunning(displaysAreAsleep: Bool) {
        self.displaysAreAsleep = displaysAreAsleep
        if occlusionState.contains(.visible), !displaysAreAsleep { picture.start() } else { picture.stop() }
    }

    func end() {
        NotificationCenter.default.removeObserver(self)
        picture.unload()
        close()
    }
}
