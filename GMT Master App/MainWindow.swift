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
    var view = WatchView.outside
    var crown = CrownPosition.pushedIn
    /// Whether the chosen watch has a movement to look at.
    var hasMovement = false

    var lightsTitle: String { isLit ? String(localized: "Turn Lights Off") : String(localized: "Turn Lights On") }
}

/// The window with the watch in it.
@MainActor
final class MainWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate {
    var onClose: (() -> Void)?
    var settings: SaverSettings {
        get { watch.settings }
        set {
            watch.settings = newValue
            showViews()
        }
    }
    var playsSound: Bool {
        get { watch.playsSound }
        set { watch.playsSound = newValue }
    }

    private let model: WindowModel
    private let watch: WatchModelView
    private static let frameName = "MainWindow"
    private static let lights = NSToolbarItem.Identifier("Lights")
    private static let reset = NSToolbarItem.Identifier("Reset")
    private static let views = NSToolbarItem.Identifier("Views")
    private static let spacing = NSToolbarItem.Identifier("Spacing")
    /// From all together to twice the usual.
    private static let spacings = 0.0...2.0

    init(model: WindowModel, settings: SaverSettings, playsSound: Bool) {
        self.model = model
        model.isLit = true
        watch = WatchModelView(settings: settings, playsSound: playsSound)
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

        let toolbar = NSToolbar(identifier: "MainToolbar3")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        toolbar.centeredItemIdentifiers = [Self.views]
        window.toolbar = toolbar
        watch.onChange = { [weak self] in self?.showViews() }
        showViews()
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

    @objc func turnCrownClockwise(_ sender: Any?) { watch.turnCrown(by: 36) }
    @objc func turnCrownCounterclockwise(_ sender: Any?) { watch.turnCrown(by: -36) }

    @objc func spreadLayers(_ sender: Any?) { space(by: 0.2) }
    @objc func gatherLayers(_ sender: Any?) { space(by: -0.2) }

    private func space(by amount: Double) {
        watch.spacing = min(max(watch.spacing + amount, Self.spacings.lowerBound), Self.spacings.upperBound)
        showViews()
    }

    @objc private func changeSpacing(_ sender: NSSlider) { watch.spacing = sender.doubleValue }

    // MARK: - Views

    func choose(_ view: WatchView) {
        watch.view = view
        showViews()
    }

    func pullCrown(to position: CrownPosition) { watch.pullCrown(to: position) }

    @objc private func chooseView(_ sender: NSToolbarItemGroup) {
        if WatchView.allCases.indices.contains(sender.selectedIndex) { choose(WatchView.allCases[sender.selectedIndex]) }
    }

    /// Brings the menus and the toolbar up to date.
    private func showViews() {
        let version = watch.settings.version.available(in: .main)
        let hasMovement = WatchVersion.hasMovement(version.watch, in: .main)
        if model.hasMovement != hasMovement { model.hasMovement = hasMovement }
        if model.view != watch.view { model.view = watch.view }
        if model.crown != watch.crownPosition { model.crown = watch.crownPosition }
        for item in window?.toolbar?.items ?? [] {
            if item.itemIdentifier == Self.views { showViews(on: item) }
            if item.itemIdentifier == Self.spacing { showSpacing(on: item) }
        }
    }

    /// Only while the layers are apart.
    private func showSpacing(on item: NSToolbarItem) {
        item.isHidden = !model.hasMovement || model.view != .exploded
        (item.view as? NSSlider)?.doubleValue = watch.spacing
    }

    private func showViews(on item: NSToolbarItem) {
        item.isHidden = !model.hasMovement
        (item as? NSToolbarItemGroup)?.selectedIndex = WatchView.allCases.firstIndex(of: model.view) ?? 0
    }

    // MARK: - NSToolbarDelegate

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.views, .flexibleSpace, Self.spacing, .space, Self.lights, Self.reset]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.views, Self.spacing, Self.lights, Self.reset, .flexibleSpace, .space]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        if identifier == Self.views {
            let names = WatchView.allCases.map(\.name)
            let group = NSToolbarItemGroup(itemIdentifier: identifier, titles: names, selectionMode: .selectOne, labels: names,
                                           target: self, action: #selector(chooseView))
            group.label = String(localized: "View")
            group.paletteLabel = group.label
            group.toolTip = String(localized: "Show the watch from outside, its movement, or all of it apart")
            showViews(on: group)
            return group
        }
        if identifier == Self.spacing {
            let slider = NSSlider(value: watch.spacing, minValue: Self.spacings.lowerBound, maxValue: Self.spacings.upperBound,
                                  target: self, action: #selector(changeSpacing))
            slider.controlSize = .small
            slider.widthAnchor.constraint(equalToConstant: 110).isActive = true
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.view = slider
            item.label = String(localized: "Spacing")
            item.paletteLabel = item.label
            item.toolTip = String(localized: "Bring the layers closer together or further apart")
            slider.setAccessibilityLabel(item.toolTip)
            showSpacing(on: item)
            return item
        }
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
        model.view = .outside
        model.crown = .pushedIn
        window?.delegate = nil
        watch.end()
        onClose?()
    }
}
