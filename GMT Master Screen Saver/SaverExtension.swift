import AppKit

/// The screen saver, built as macOS's own are: an extension that WallpaperAgent runs to draw it, and that
/// System Settings runs, in a process of its own, for Options. Info.plist names these classes.
@objc(SaverExtension)
final class SaverExtension: ScreenSaverExtension {}

@objc(SaverViewController)
final class SaverViewController: ScreenSaverViewController {
    override func loadView() {
        // The system gives the view its size once it's in a window.
        view = SaverView()
        view.autoresizingMask = [.width, .height]
    }

    override func invalidate() {
        super.invalidate()
        (viewIfLoaded as? SaverView)?.finish()
    }
}

extension SaverSettings {
    /// Shared by the extension's processes.
    static var defaults: UserDefaults? {
        Bundle(for: SaverExtension.self).bundleIdentifier.flatMap { ScreenSaverDefaults(forModuleWithName: $0) }
    }
}
