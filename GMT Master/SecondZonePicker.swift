import SwiftUI

/// The wallpaper's menu for choosing the place whose time the green hand reads on the bezel; nil leaves the bezel at 12.
struct SecondZonePicker: View {
    @Binding var selection: String?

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
            Text("Second Time Zone: \(Place(identifier: selection)?.name ?? "None")")
        }
    }
}
