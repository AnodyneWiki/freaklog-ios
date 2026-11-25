import SwiftUI

struct ChooseLocationScreen: View {
    @ObservedObject var locationManager: LocationManager
    let onDone: (Location?) -> Void
    @State private var draft: LocationPickerDraft
    @Environment(\.dismiss) var dismiss

    init(locationManager: LocationManager, initialLocation: Location?, onDone: @escaping (Location?) -> Void) {
        self.locationManager = locationManager
        self.onDone = onDone
        _draft = State(initialValue: LocationPickerDraft(location: initialLocation))
    }

    var body: some View {
        NavigationStack {
            screen.toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    doneButton
                }
            }
        }
        .onReceive(locationManager.locationAfterAuthorization) { location in
            draft.suggest(location)
        }
        .task {
            if locationManager.authorizationStatus == .notDetermined {
                locationManager.requestPermission()
            }
            locationManager.maybeRequestLocation()
        }
    }

    var doneButton: some View {
        DoneButton {
            onDone(draft.location)
            dismiss()
        }
    }

    var screen: some View {
        ChooseLocationScreenContent(
            selectedLocation: draft.location,
            selectedLocationName: Binding(
                get: { draft.name },
                set: { draft.rename($0) }
            ),
            selectLocation: { draft.select($0) },
            authorizationStatus: locationManager.authorizationStatus,
            isLoadingLocationResults: locationManager.isSearchingForLocations,
            currentLocation: locationManager.currentLocation,
            searchSuggestedLocations: locationManager.searchSuggestedLocations,
            experienceLocations: locationManager.experienceLocations
        )
        .searchable(
            text: $locationManager.searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search Location"
        )
        .disableAutocorrection(true)
        .scrollDismissesKeyboard(.interactively)
        .onSubmit(of: .search) {
            locationManager.searchLocations()
        }
        .navigationTitle("Experience Location")
    }
}

// The picker owns this draft until Done, including while waiting for the first GPS fix.
struct LocationPickerDraft {
    private(set) var location: Location?
    private(set) var name: String
    private var hasEdited = false

    init(location: Location?) {
        self.location = location
        name = location?.name ?? ""
    }

    mutating func suggest(_ suggestion: Location) {
        guard !hasEdited, location == nil else { return }
        location = suggestion
        name = suggestion.name
    }

    mutating func select(_ selection: Location?) {
        hasEdited = true
        location = selection
        name = selection?.name ?? ""
    }

    mutating func rename(_ newName: String) {
        hasEdited = true
        name = newName
        if !newName.isEmpty {
            location = Location(name: newName, longitude: location?.longitude, latitude: location?.latitude)
        }
    }
}
