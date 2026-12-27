import SwiftUI

/// Options. System Settings owns the sheet, opens it and closes it; this fills it.
@objc(OptionsViewController)
final class OptionsViewController: ScreenSaverConfigurationViewController {
    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: OptionsView.size))
        preferredContentSize = OptionsView.size
        showOptions()
    }

    override func configureSheetWillPresent() {
        super.configureSheetWillPresent()
        showOptions()
    }

    /// Begins with the settings as they are now, not as an earlier, cancelled visit left them.
    private func showOptions() {
        let options = OptionsView(settings: .load(from: SaverSettings.defaults)) { [weak self] in self?.close(saving: $0) }
        let content = NSHostingView(rootView: options)
        content.frame = view.bounds
        content.autoresizingMask = [.width, .height]
        view.subviews = [content]
    }

    private func close(saving settings: SaverSettings?) {
        if let settings {
            let defaults = SaverSettings.defaults
            settings.save(to: defaults)
            // The picture is drawn in another process, which reads them next.
            defaults?.synchronize()
        }
        configureSheetDidEnd()
    }
}
