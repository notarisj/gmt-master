import SwiftUI

/// Chooses the place whose time the green hand reads on the bezel; nil leaves the bezel at 12.
struct SecondZonePicker: View {
    @Binding var selection: String?
    /// Whether the menu's title says what it is for, where nothing beside it does.
    let showsLabel: Bool

    var body: some View {
        Menu {
            Picker("Second Time Zone", selection: $selection) {
                Text("None").tag(String?.none)
                Text(Place.greenwich.name).tag(String?.some(Place.greenwich.id))
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Divider()
            ForEach(Place.regions, id: \.name) { region in
                Menu(region.name) {
                    Picker(region.name, selection: $selection) {
                        ForEach(region.places) { place in
                            Text(place.listName).tag(String?.some(place.id))
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
            }
        } label: {
            Text(title)
        }
    }

    private var title: String {
        let place = Place(identifier: selection)?.name ?? "None"
        return showsLabel ? "Second Time Zone: \(place)" : place
    }
}
