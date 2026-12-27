import AppKit
import OSLog
import SwiftUI

/// Shows Options, and makes sure that it really appears.
///
/// System Settings shows a saver's sheet from another process. On macOS 27, once its Screen Saver panel has been closed
/// and opened again, that sheet never reaches the screen, whichever saver it belongs to, and the Options button seems
/// dead until System Settings is reopened. So if the sheet hasn't appeared after a moment, it's ended, which leaves the
/// button working, and the same content opens in a window of its own over the panel, looking just like the sheet.
@MainActor
final class OptionsPresenter {
    let sheet: NSWindow
    private let onClose: (SaverSettings?) -> Void
    private var panel: StandInPanel?
    private var isClosed = false
    private var task: Task<Void, Never>?

    var isShowing: Bool { !isClosed && (panel ?? sheet).isVisible }

    init(settings: SaverSettings, onClose: @escaping (SaverSettings?) -> Void) {
        self.onClose = onClose
        sheet = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        sheet.isReleasedWhenClosed = false
        // The view holds on to its presenter, so the buttons work even if the host has dropped everything else.
        let content = FirstClickHostingView(rootView: OptionsView(settings: settings) { self.close(saving: $0) })
        sheet.setContentSize(content.fittingSize)
        sheet.contentView = content
    }

    /// Call as the sheet is handed to the host.
    func watch() {
        task = Task { [weak self] in
            // A sheet that works is in place within a tenth of a second.
            for _ in 0..<4 {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled, let self, !isClosed else { return }
                if hasAppeared { return }
            }
            guard let self, let parent = sheet.sheetParent else { return }
            Logger.saver.notice("The Options sheet didn't appear: opening a window instead")
            // Outside the sheet nothing else ties the window to System Settings.
            let owner = Self.settingsWindow(at: parent.frame.origin)
            openPanel(over: owner.flatMap { Self.description(of: $0)?.frame }, or: parent.frame.origin)
            while let owner {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, !isClosed else { return }
                follow(owner)
            }
        }
    }

    func close(saving settings: SaverSettings? = nil) {
        guard !isClosed else { return }
        isClosed = true
        task?.cancel()
        onClose(settings)
        if let parent = sheet.sheetParent { parent.endSheet(sheet) } else { sheet.close() }
        panel?.close()
        // Breaks the circle between the view and its presenter, but not while its button is still being handled.
        DispatchQueue.main.async { [self] in
            sheet.contentView = nil
            panel?.contentView = nil
            panel = nil
        }
    }

    private var hasAppeared: Bool {
        sheet.isKeyWindow || sheet.occlusionState.contains(.visible)
            || sheet.sheetParent?.occlusionState.contains(.visible) == true
    }

    // MARK: - The window

    private func openPanel(over owner: NSRect?, or origin: NSPoint) {
        guard let content = sheet.contentView else { return }
        sheet.contentView = NSView()
        sheet.sheetParent?.endSheet(sheet)

        let panel = StandInPanel(content: content, frame: owner ?? NSRect(origin: origin, size: content.frame.size),
                                 dimsBackground: owner != nil)
        self.panel = panel
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    /// Moves and closes with the panel in System Settings, and hides while that is hidden or on another space.
    private func follow(_ owner: CGWindowID) {
        guard let description = Self.description(of: owner) else { return close() }
        guard let panel else { return }
        if description.isOnScreen {
            if panel.frame != description.frame { panel.setFrame(description.frame, display: true) }
            if !panel.isVisible { panel.orderFrontRegardless() }
        } else if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    // MARK: - The window list

    private static func description(of window: CGWindowID) -> (frame: NSRect, isOnScreen: Bool)? {
        guard let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, window) as? [[CFString: Any]],
              let entry = list.first, let bounds = bounds(of: entry), let first = NSScreen.screens.first
        else { return nil }
        // The window list measures from the top of the first display, AppKit from its bottom.
        let frame = NSRect(x: bounds.minX, y: first.frame.maxY - bounds.maxY, width: bounds.width, height: bounds.height)
        return (frame, entry[kCGWindowIsOnscreen] as? Bool ?? false)
    }

    /// The front window of System Settings with its bottom left corner at a point in AppKit's coordinates.
    private static func settingsWindow(at corner: NSPoint) -> CGWindowID? {
        guard let first = NSScreen.screens.first,
              let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[CFString: Any]]
        else { return nil }
        let settings = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences")
            .map(\.processIdentifier))
        let point = CGPoint(x: corner.x + 20, y: first.frame.maxY - corner.y - 20)
        return list.first {
            guard let owner = $0[kCGWindowOwnerPID] as? pid_t, settings.contains(owner) else { return false }
            return $0[kCGWindowLayer] as? Int == 0 && bounds(of: $0)?.contains(point) == true
        }?[kCGWindowNumber] as? CGWindowID
    }

    private static func bounds(of entry: [CFString: Any]) -> CGRect? {
        (entry[kCGWindowBounds] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
    }
}

/// The window never belongs to the active app, and its first click must count all the same.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Options on a card over a dimmed background, where and how a sheet looks.
private final class StandInPanel: NSPanel {
    init(content: NSView, frame: NSRect, dimsBackground: Bool) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = !dimsBackground
        animationBehavior = .none

        let size = content.frame.size
        let background = NSBox(frame: NSRect(origin: .zero, size: frame.size))
        background.boxType = .custom
        background.borderWidth = 0
        background.cornerRadius = 18
        background.contentViewMargins = .zero
        background.fillColor = dimsBackground ? .black.withAlphaComponent(0.2) : .clear
        let card = NSBox(frame: NSRect(x: (frame.width - size.width) / 2, y: max(0, frame.height - size.height - 28),
                                       width: size.width, height: size.height))
        card.boxType = .custom
        card.borderWidth = 0
        card.cornerRadius = 18
        card.contentViewMargins = .zero
        card.fillColor = .windowBackgroundColor
        card.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        // The content would otherwise draw over the rounded corners.
        card.wantsLayer = true
        card.layer?.cornerRadius = card.cornerRadius
        card.layer?.masksToBounds = true
        content.frame = NSRect(origin: .zero, size: size)
        card.contentView = content
        background.contentView?.addSubview(card)
        contentView = background
    }

    override var canBecomeKey: Bool { true }

    /// The system's screen saver process is never active, and switches that are on would look as if they were off.
    override var isKeyWindow: Bool { true }
}
