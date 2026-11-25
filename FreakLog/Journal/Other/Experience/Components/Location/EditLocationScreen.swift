import SwiftUI

struct EditLocationScreen: View {
    @ObservedObject var experienceLocation: ExperienceLocation
    @ObservedObject var locationManager: LocationManager

    var body: some View {
        ChooseLocationScreen(
            locationManager: locationManager,
            initialLocation: experienceLocation.asLocation,
            onDone: onDone
        )
    }

    private func onDone(_ selectedLocation: Location?) {
        if let selectedLocation {
            experienceLocation.update(from: selectedLocation)
        } else {
            PersistenceController.shared.viewContext.delete(experienceLocation)
        }
        PersistenceController.shared.saveViewContext()
    }
}
