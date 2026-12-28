import AppKit
import Observation

/// What the menus and the window's toolbar both show.
@MainActor
@Observable
final class WindowModel {
    /// Whether the studio is lit.
    var isLit = true
    /// Whether the window is in front, for the View menu to act on.
    var isMain = false

    var lightsTitle: String { isLit ? String(localized: "Turn Lights Off") : String(localized: "Turn Lights On") }
}

/// The window with the watch in it.
@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate {
    var onClose: (() -> Void)?
    var settings: SaverSettings {
        get { watch.settings }
        set { watch.settings = newValue }
    }
    var playsBezelSound: Bool {
        get { watch.playsBezelSound }
        set { watch.playsBezelSound = newValue }
    }

    private let model: WindowModel
    private let watch: WatchModelView
    private static let frameName = "MainWindow"
    private static let lights = NSToolbarItem.Identifier("Lights")
    private static let reset = NSToolbarItem.Identifier("Reset")

    init(model: WindowModel, settings: SaverSettings, playsBezelSound: Bool) {
        self.model = model
        model.isLit = true
        watch = WatchModelView(settings: settings, playsBezelSound: playsBezelSound)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.title = "GMT Master"
        // The app's name says nothing about what's in the window, and the menu has its own item for it.
        window.titleVisibility = .hidden
        window.isExcludedFromWindowsMenu = true
        window.toolbarStyle = .unified
        window.titlebarAppearsTransparent = true
        // The studio is black in either appearance.
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.minSize = NSSize(width: 420, height: 400)
        window.tabbingMode = .disallowed
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.isReleasedWhenClosed = false
        window.contentView = watch
        super.init(window: window)

        let toolbar = NSToolbar(identifier: "MainToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        window.toolbar = toolbar
        if !window.setFrameUsingName(Self.frameName) {
            window.setContentSize(NSSize(width: 820, height: 720))
            window.center()
        }
        window.setFrameAutosaveName(Self.frameName)
        window.initialFirstResponder = watch
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // MARK: - Commands

    @objc func toggleLights(_ sender: Any?) {
        model.isLit.toggle()
        watch.isLit = model.isLit
        for item in window?.toolbar?.items ?? [] where item.itemIdentifier == Self.lights { showLights(on: item) }
    }

    @objc func resetView(_ sender: Any?) { watch.resetView(sender) }
    @objc func zoomIn(_ sender: Any?) { watch.zoomIn(sender) }
    @objc func zoomOut(_ sender: Any?) { watch.zoomOut(sender) }
    @objc func turnBezelClockwise(_ sender: Any?) { watch.turnBezel(by: 1) }
    @objc func turnBezelCounterclockwise(_ sender: Any?) { watch.turnBezel(by: -1) }

    // MARK: - NSToolbarDelegate

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.lights, Self.reset]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.lights, Self.reset, .flexibleSpace, .space]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.isBordered = true
        item.target = self
        switch identifier {
        case Self.lights:
            item.action = #selector(toggleLights)
            item.paletteLabel = String(localized: "Lights")
            showLights(on: item)
        case Self.reset:
            item.action = #selector(resetView)
            item.label = String(localized: "Reset View")
            item.paletteLabel = item.label
            item.toolTip = String(localized: "Show the watch as it was at first")
            item.image = NSImage(systemSymbolName: "arrow.counterclockwise", accessibilityDescription: item.label)
        default: return nil
        }
        return item
    }

    private func showLights(on item: NSToolbarItem) {
        item.label = model.lightsTitle
        item.toolTip = item.label
        item.image = NSImage(systemSymbolName: model.isLit ? "lightbulb.fill" : "lightbulb",
                             accessibilityDescription: item.label)
    }

    // MARK: - NSWindowDelegate

    /// Draws only while some of it can be seen.
    func windowDidChangeOcclusionState(_ notification: Notification) {
        if window?.occlusionState.contains(.visible) == true { watch.start() } else { watch.stop() }
    }

    func windowDidBecomeMain(_ notification: Notification) { model.isMain = true }
    func windowDidResignKey(_ notification: Notification) { watch.resignKey() }
    func windowDidResignMain(_ notification: Notification) { model.isMain = false }

    func windowWillClose(_ notification: Notification) {
        model.isMain = false
        window?.delegate = nil
        watch.end()
        onClose?()
    }
}
