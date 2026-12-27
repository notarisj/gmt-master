import OSLog
import ServiceManagement
import SwiftUI

/// Shows the watch as the desktop, behind the icons, and offers its settings in the menu bar.
/// Quitting, or turning it off, gives the ordinary wallpaper back; the system's own setting is never changed.
@main
struct WallpaperApp: App {
    @State private var wallpaper = Wallpaper()
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some Scene {
        MenuBarExtra("GMT Master Wallpaper", systemImage: "clock") {
            Toggle("Show as Wallpaper", isOn: $wallpaper.isOn)
            Divider()
            Toggle("Show Time and Date", isOn: $wallpaper.settings.showsClock)
            SecondZonePicker(selection: $wallpaper.settings.secondTimeZoneIdentifier, showsLabel: true)
            Divider()
            Toggle("Open at Login", isOn: $opensAtLogin)
                .onChange(of: opensAtLogin) { _, isOn in setOpensAtLogin(isOn) }
            Divider()
            Button("Quit GMT Master Wallpaper") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }

    private func setOpensAtLogin(_ isOn: Bool) {
        let service = SMAppService.mainApp
        guard isOn != (service.status == .enabled) else { return }
        do {
            if isOn { try service.register() } else { try service.unregister() }
        } catch {
            Logger.saver.error("Couldn't change Open at Login: \(error.localizedDescription, privacy: .public)")
        }
        opensAtLogin = service.status == .enabled
    }
}
