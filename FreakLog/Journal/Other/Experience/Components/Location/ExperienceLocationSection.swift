import SwiftUI

// Where the experience took place, named from its ingestions' locations, with a map of them that opens in full
struct ExperienceLocationSection: View {
    let experience: Experience
    let locationPlaces: [LocationSummary.Place]

    var body: some View {
        let mapPlaces = IngestionMapPlace.places(from: experience.ingestionsSorted)
        let destination = GlobalNavigationDestination.ingestionMap(scope: .experience(experience))
        Section {
            if mapPlaces.isEmpty {
                label
            } else {
                NavigationLink(value: destination) {
                    label
                }
                // Can't be a NavigationLink, which would put its chevron over the map
                Button {
                    Navigator.shared.openInCurrentTab(destination)
                } label: {
                    IngestionMapPreview(places: mapPlaces)
                        .frame(height: 200)
                }
                .listRowInsets(EdgeInsets())
                .accessibilityLabel("Map")
            }
        } header: {
            Text("Location")
        }
    }

    private var label: some View {
        LocationSummaryReader(places: locationPlaces) { name in
            Label(name ?? "", systemImage: "mappin.and.ellipse")
        }
    }
}
