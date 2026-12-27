import ServiceManagement
import SwiftUI

/// The app that brings the screen saver on its own. macOS finds a screen saver of this kind only inside an app, so all
/// this one does is say where to choose it.
@main
struct ScreenSaverOnlyApp: App {
    init() {
        // If this has replaced the app with the wallpaper, that may have been set to open at login.
        if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
    }

    var body: some Scene {
        // The app quits with its only window.
        Window("GMT Master", id: "main") {
            WelcomeView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .commands {
            CommandGroup(replacing: .help) {}
        }
    }
}

struct WelcomeView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("The Screen Saver Is Ready")
                    .font(.title2.bold())
                Text("In System Settings, click Screen Saver and choose GMT Master, under Other. Keep this app in your Applications folder. It doesn’t need to be open.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            Button("Open System Settings…") { openURL(SystemSettings.screenSaver) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
        .padding(28)
        .frame(width: 380)
    }
}
