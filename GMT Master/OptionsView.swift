import SwiftUI

/// The sheet behind the Options button in System Settings.
///
/// It has no menus, on purpose. System Settings shows this sheet from another process, and once a menu has closed there
/// macOS can stop passing clicks on, which leaves the sheet, and System Settings with it, stuck.
/// Nor does it use List: the sheet's window can't become key there, and a list's rows then ignore clicks.
struct OptionsView: View {
    @State private var settings: SaverSettings
    @State private var region: String?
    /// The place to go back to when the second time zone is turned off and on again.
    @State private var lastPlace: String
    /// Called with the new settings, or nil when cancelled.
    private let onClose: (SaverSettings?) -> Void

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
                Toggle("Show time and date", isOn: $settings.showsClock)
                Toggle(isOn: hasSecondPlace) {
                    Text("Second time zone")
                    Text(settings.secondPlace?.name ?? "None")
                        .lineLimit(1)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .frame(height: 122)

            HStack(spacing: 0) {
                ChoiceList(choices: Self.regions.map { ($0.name, $0.name) }, selection: region) { region = $0 }
                    .frame(width: 130)
                    .accessibilityLabel("Region")
                Divider()
                placeList
            }
            .clipShape(.rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.separator) }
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
        .frame(width: 480, height: 420)
    }

    private var placeList: some View {
        let places = Self.regions.first { $0.name == region }?.places ?? []
        return ChoiceList(choices: places.map { ($0.id, $0.listName) }, selection: settings.secondTimeZoneIdentifier) {
            lastPlace = $0
            settings.secondTimeZoneIdentifier = $0
        }
        // A new list for each region, so that it starts at the top.
        .id(region)
        .accessibilityLabel("Place")
    }

    private var hasSecondPlace: Binding<Bool> {
        Binding {
            settings.secondTimeZoneIdentifier != nil
        } set: { isOn in
            settings.secondTimeZoneIdentifier = isOn ? lastPlace : nil
        }
    }
}

/// A scrolling list of which one can be chosen, made of buttons.
private struct ChoiceList: View {
    let choices: [(id: String, name: String)]
    let selection: String?
    let onChoose: (String) -> Void

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(choices, id: \.id) { choice in
                        let isSelected = choice.id == selection
                        Button { onChoose(choice.id) } label: {
                            Text(choice.name)
                                .lineLimit(1)
                                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                                .padding(.horizontal, 8)
                                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                                .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 6))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(8)
            }
            .onAppear { if let selection { scroller.scrollTo(selection, anchor: .center) } }
        }
        .accessibilityElement(children: .contain)
    }
}
