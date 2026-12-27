import SwiftUI

/// The sheet behind the Options button in System Settings.
struct OptionsView: View {
    @State var settings: SaverSettings
    /// Called with the new settings, or nil when cancelled.
    let onClose: (SaverSettings?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Toggle("Show time and date", isOn: $settings.showsClock)
                // Not LabeledContent, which moves a long name to a second line that the sheet has no room for.
                HStack {
                    Text("Second time zone")
                        .fixedSize()
                    Spacer(minLength: 16)
                    SecondZonePicker(selection: $settings.secondTimeZoneIdentifier, showsLabel: false)
                        .lineLimit(1)
                        .accessibilityLabel("Second time zone")
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { onClose(nil) }
                    .keyboardShortcut(.cancelAction)
                Button("OK") { onClose(settings) }
                    .keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 480, height: 160)
    }
}
