import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Bindable var wallpaper: Wallpaper
    @State private var loginItem = LoginItem()
    @Environment(\.openURL) private var openURL

    private let watches = WatchModel.available(in: .main)

    var body: some View {
        Form {
            if watches.count > 1 {
                Section {
                    Picker("Watch", selection: $wallpaper.settings.version.watch) {
                        ForEach(watches) { Text($0.name) }
                    }
                } footer: {
                    if let watch = watches.first(where: { WatchVersion.hasMovement($0, in: .main) }) {
                        Text("In the window, \(watch.name) also shows its movement.")
                    }
                }
            }
            Section {
                LabeledContent("Second time zone") {
                    SecondZonePicker(selection: $wallpaper.settings.secondTimeZoneIdentifier)
                        .fixedSize()
                }
            } footer: {
                Text("The bezel turns so that the green hand shows the time there.")
            }
            Section {
                TimeServerField(server: $wallpaper.settings.timeServer)
            } footer: {
                Text("The name of an NTP server, such as time.apple.com.")
            }
            if wallpaper.settings.version.hasDetail(in: .main) {
                Section {
                    Toggle("High detail", isOn: $wallpaper.settings.version.isDetailed)
                } footer: {
                    Text("Finer edges on the metal, for looking closely. It takes more memory.")
                }
            }
            Section {
                Toggle("Play sounds", isOn: $wallpaper.playsSoundInWindow)
            } footer: {
                Text("In the window, the bezel clicks as you turn it, and the movement ticks while you look at it.")
            }
            Section("Wallpaper") {
                Toggle("Show as wallpaper", isOn: $wallpaper.isOn)
                // Not just disabled while it's off: a disabled switch hardly looks different here.
                if wallpaper.isOn {
                    Toggle("Show time and date", isOn: $wallpaper.settings.showsClock)
                    Toggle("Play bezel sound", isOn: $wallpaper.settings.playsBezelSound)
                    Picker("Change view every", selection: $wallpaper.settings.shotDuration) {
                        ForEach(SaverSettings.shotDurations, id: \.self) { seconds in
                            Text(Duration.seconds(seconds), format: .units(allowed: [.minutes, .seconds], width: .wide))
                        }
                    }
                    Toggle("Show in menu bar", isOn: $wallpaper.showsMenuBarItem)
                    Toggle("Show in Dock", isOn: $wallpaper.showsDockIcon)
                }
                Toggle("Open at login", isOn: $loginItem.isOn)
                if loginItem.needsApproval {
                    LabeledContent("GMT Master is turned off in Login Items.") {
                        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
            }
            Section("Screen Saver") {
                LabeledContent("Choose GMT Master in System Settings, under Screen Saver.") {
                    Button("Open System Settings…") { openURL(SystemSettings.screenSaver) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { loginItem.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
    }
}
