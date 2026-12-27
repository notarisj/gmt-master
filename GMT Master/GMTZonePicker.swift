import SwiftUI

/// Chooses the time zone the 24-hour hand shows; nil follows the Mac.
struct GMTZonePicker: View {
    @Binding var selection: String?

    var body: some View {
        Picker("24-hour hand", selection: $selection) {
            Text("Local Time").tag(String?.none)
            Text("Greenwich Mean Time").tag(String?.some("GMT"))
            Divider()
            ForEach(Self.zones, id: \.identifier) { zone in
                Text(zone.name).tag(String?.some(zone.identifier))
            }
        }
    }

    /// One city for each zone, by name.
    private static let zones: [(identifier: String, name: String)] = TimeZone.knownTimeZoneIdentifiers
        .filter { $0.contains("/") }
        .map { identifier in
            let city = identifier.split(separator: "/").last.map(String.init) ?? identifier
            return (identifier, city.replacingOccurrences(of: "_", with: " "))
        }
        .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
}
