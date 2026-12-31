import Observation
import SwiftUI

/// Shows the watch in a window, to turn round and look at. It also brings the screen saver with it, for System Settings
/// to list, and can show the watch as the desktop, behind the icons; the system's own wallpaper setting is never changed.
@main
struct GMTMasterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // Only while the wallpaper is on, which can go on without the window.
        MenuBarExtra("GMT Master", systemImage: "clock", isInserted: showsMenuBarItem) {
            Button("Open GMT Master") { delegate.showWindow() }
            Divider()
            Toggle("Show as Wallpaper", isOn: Bindable(delegate.wallpaper).isOn)
            Toggle("Show Time and Date", isOn: Bindable(delegate.wallpaper).settings.showsClock)
            Divider()
            SettingsLink()
            Divider()
            Button("Quit GMT Master") { NSApplication.shared.terminate(nil) }
        }
        Settings {
            SettingsView(wallpaper: delegate.wallpaper)
        }
        .commands {
            ToolbarCommands()
            // With no window of SwiftUI's own, there would be no File menu, and no Close.
            CommandGroup(replacing: .saveItem) {
                Button("Close") { send(#selector(NSWindow.performClose)) }
                    .keyboardShortcut("w")
            }
            CommandGroup(replacing: .help) {}
            CommandGroup(before: .toolbar) {
                if delegate.windowModel.hasMovement {
                    Group {
                        Picker("View", selection: view) {
                            ForEach(Array(WatchView.allCases.enumerated()), id: \.element) { index, view in
                                Text(view.name).tag(view)
                                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                        Toggle("Transparent Dial", isOn: seesThroughDial)
                            .keyboardShortcut("d", modifiers: [.command, .shift])
                            .disabled(delegate.windowModel.view != .movement)
                        Group {
                            Button("Move Layers Apart") { send(#selector(MainWindowController.spreadLayers)) }
                                .keyboardShortcut("]", modifiers: [.command, .option])
                            Button("Move Layers Together") { send(#selector(MainWindowController.gatherLayers)) }
                                .keyboardShortcut("[", modifiers: [.command, .option])
                        }
                        .disabled(delegate.windowModel.view != .exploded)
                        Menu("Crown") {
                            Picker("Crown", selection: crown) {
                                ForEach(CrownPosition.allCases, id: \.self) { Text($0.command) }
                            }
                            .pickerStyle(.inline)
                            .labelsHidden()
                            Divider()
                            Button("Turn Clockwise") { send(#selector(MainWindowController.turnCrownClockwise)) }
                                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                            Button("Turn Counterclockwise") { send(#selector(MainWindowController.turnCrownCounterclockwise)) }
                                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                        }
                        .disabled(delegate.windowModel.view == .outside)
                    }
                    .disabled(!delegate.windowModel.isMain)
                    Divider()
                }
                Group {
                    Button("Zoom In") { send(#selector(MainWindowController.zoomIn)) }
                        .keyboardShortcut("+")
                    Button("Zoom Out") { send(#selector(MainWindowController.zoomOut)) }
                        .keyboardShortcut("-")
                    Button("Reset View") { send(#selector(MainWindowController.resetView)) }
                        .keyboardShortcut("0", modifiers: [.command, .option])
                    Divider()
                    Button("Turn Bezel Clockwise") { send(#selector(MainWindowController.turnBezelClockwise)) }
                        .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                    Button("Turn Bezel Counterclockwise") { send(#selector(MainWindowController.turnBezelCounterclockwise)) }
                        .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                    Divider()
                    Button(delegate.windowModel.lightsTitle) { send(#selector(MainWindowController.toggleLights)) }
                        .keyboardShortcut("l")
                }
                .disabled(!delegate.windowModel.isMain)
                Divider()
            }
            CommandGroup(before: .windowList) {
                Button("GMT Master") { delegate.showWindow() }
                    .keyboardShortcut("0")
            }
        }
    }

    /// Taking the item out of the menu bar leaves the wallpaper on. Settings can put it back.
    private var showsMenuBarItem: Binding<Bool> {
        let wallpaper = delegate.wallpaper
        return Binding {
            wallpaper.isOn && wallpaper.showsMenuBarItem
        } set: { isInserted in
            if wallpaper.isOn, wallpaper.showsMenuBarItem != isInserted { wallpaper.showsMenuBarItem = isInserted }
        }
    }

    private var view: Binding<WatchView> {
        Binding { delegate.windowModel.view } set: { delegate.choose($0) }
    }

    private var crown: Binding<CrownPosition> {
        Binding { delegate.windowModel.crown } set: { delegate.pullCrown(to: $0) }
    }

    private var seesThroughDial: Binding<Bool> {
        Binding { delegate.windowModel.seesThroughDial } set: { _ in send(#selector(MainWindowController.toggleDial)) }
    }

    private func send(_ action: Selector) { NSApplication.shared.sendAction(action, to: nil, from: nil) }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let wallpaper = Wallpaper()
    let windowModel = WindowModel()
    private var mainWindow: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(windowBecameKey), name: NSWindow.didBecomeKeyNotification, object: nil)
        center.addObserver(self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification, object: nil)
        // Opened at login for the wallpaper, not to be looked at.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let isLogin = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !(isLogin && wallpaper.isOn) { showWindow() }
        follow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    /// Nothing is left without the window, unless the wallpaper is on.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !wallpaper.isOn }

    func showWindow() {
        if mainWindow == nil {
            let controller = MainWindowController(model: windowModel, settings: wallpaper.settings,
                                                  playsSound: wallpaper.playsSoundInWindow)
            controller.onClose = { [weak self] in self?.mainWindow = nil }
            mainWindow = controller
        }
        mainWindow?.showWindow(nil)
        updateDock()
        NSApp.activate()
    }

    func choose(_ view: WatchView) { mainWindow?.choose(view) }
    func pullCrown(to position: CrownPosition) { mainWindow?.pullCrown(to: position) }

    // MARK: - The Dock

    // The app is in the Dock while it has a window, be it the watch's or Settings, unless that's turned off. Without a
    // window, the wallpaper goes on by itself. If there's no wallpaper either, there's nothing left to do.

    private func updateDock() {
        let isInDock = !wallpaper.isOn || (wallpaper.showsDockIcon && hasWindow)
        let policy = isInDock ? NSApplication.ActivationPolicy.regular : .accessory
        guard NSApp.activationPolicy() != policy else { return }
        let front = NSApp.keyWindow
        NSApp.setActivationPolicy(policy)
        // Leaving the Dock also sends the app to the back.
        if let front {
            NSApp.activate()
            front.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func windowBecameKey(_ notification: Notification) {
        if let window = notification.object as? NSWindow, Self.isOrdinary(window) { updateDock() }
    }

    @objc private func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, Self.isOrdinary(window), wallpaper.isOn else { return }
        // Once it has closed.
        Task { @MainActor in
            if wallpaper.isOn { updateDock() }
        }
    }

    private var hasWindow: Bool {
        NSApp.windows.contains { Self.isOrdinary($0) && ($0.isVisible || $0.isMiniaturized) }
    }

    private static func isOrdinary(_ window: NSWindow) -> Bool { window.styleMask.contains(.titled) }

    /// Passes changed settings on to the window.
    private func follow() {
        withObservationTracking {
            // Read first, so that it's followed even while there's no window.
            let settings = wallpaper.settings
            let playsSound = wallpaper.playsSoundInWindow
            mainWindow?.settings = settings
            mainWindow?.playsSound = playsSound
            _ = wallpaper.showsDockIcon
            if !wallpaper.isOn, NSApp.activationPolicy() == .accessory, !hasWindow {
                // Turned off in the menu bar, with nothing else open.
                NSApp.terminate(nil)
            } else {
                updateDock()
            }
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }
}
