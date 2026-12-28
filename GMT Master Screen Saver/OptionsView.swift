import SwiftUI

/// The sheet behind the Options button in System Settings.
///
/// The places are in lists and the times in a row of buttons, not in menus: on macOS 27, System Settings can stop taking clicks after a menu closes there.
struct OptionsView: View {
    static let size = CGSize(width: 480, height: 640)

    @State private var settings: SaverSettings
    @State private var region: String?
    /// The place to go back to when the second time zone is turned off and on again.
    @State private var lastPlace: String
    /// Called with the new settings, or nil when cancelled.
    private let onClose: (SaverSettings?) -> Void

    private let watches = WatchModel.available(in: .main)
    private static let regions = [(name: Place.greenwich.region, places: [Place.greenwich])] + Place.regions

    init(settings: SaverSettings, onClose: @escaping (SaverSettings?) -> Void) {
        let place = settings.secondPlace ?? .greenwich
        _settings = State(initialValue: settings)
        _region = State(initialValue: place.region)
        _lastPlace = State(initialValue: place.id)
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if watches.count > 1 {
                    Picker("Watch", selection: $settings.version.watch) {
                        ForEach(watches) { Text($0.name) }
                    }
                    .pickerStyle(.segmented)
                }
                Toggle("Show time and date", isOn: $settings.showsClock)
                Toggle("Play bezel sound", isOn: $settings.playsBezelSound)
                if settings.version.hasDetail(in: .main) {
                    Toggle("High detail", isOn: $settings.version.isDetailed)
                }
                Picker("Change view every", selection: $settings.shotDuration) {
                    ForEach(SaverSettings.shotDurations, id: \.self) { seconds in
                        Text(Duration.seconds(seconds), format: .units(allowed: [.minutes, .seconds], width: .abbreviated))
                    }
                }
                .pickerStyle(.segmented)
                TimeServerField(server: $settings.timeServer)
                Toggle(isOn: hasSecondPlace) {
                    Text("Second time zone")
                    Text(settings.secondPlace?.name ?? "None")
                        .lineLimit(1)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(height: watches.count > 1 ? 360 : 319)

            HStack(spacing: 12) {
                List(Self.regions, id: \.name, selection: shownRegion) { Text($0.name).listRowSeparator(.hidden) }
                    .frame(width: 130)
                    .accessibilityLabel("Region")
                placeList
            }
            .listStyle(.bordered)
            .padding(.horizontal, 20)
            .disabled(settings.secondTimeZoneIdentifier == nil)
            .opacity(settings.secondTimeZoneIdentifier == nil ? 0.5 : 1)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { onClose(nil) }
                    .keyboardShortcut(.cancelAction)
                Button("OK") { onClose(settings) }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(20)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        // Only to say whether it answers. The picture is drawn in another process.
        .onChange(of: settings.timeServer, initial: true) {
            ExactTime.shared.server = settings.timeServer.trimmingCharacters(in: .whitespaces)
        }
    }

    private var placeList: some View {
        ScrollViewReader { scroller in
            List(Self.regions.first { $0.name == region }?.places ?? [], selection: place) { Text($0.listName).listRowSeparator(.hidden) }
                .onAppear { if let id = settings.secondTimeZoneIdentifier { scroller.scrollTo(id, anchor: .center) } }
        }
        // A new list for each region, so that it starts at the top.
        .id(region)
        .accessibilityLabel("Place")
    }

    // Clicking below the last row clears a list's selection, which here would mean nothing.

    private var shownRegion: Binding<String?> {
        Binding { region } set: { if let name = $0 { region = name } }
    }

    private var place: Binding<String?> {
        Binding {
            settings.secondTimeZoneIdentifier
        } set: { id in
            guard let id else { return }
            lastPlace = id
            settings.secondTimeZoneIdentifier = id
        }
    }

    private var hasSecondPlace: Binding<Bool> {
        Binding {
            settings.secondTimeZoneIdentifier != nil
        } set: { isOn in
            settings.secondTimeZoneIdentifier = isOn ? lastPlace : nil
        }
    }
}
