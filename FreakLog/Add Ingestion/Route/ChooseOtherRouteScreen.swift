import SwiftUI

struct ChooseOtherRouteScreen: View {
    let arguments: ChooseOtherRouteScreenArguments
    let dismiss: () -> Void

    var body: some View {
        screen
    }

    var screen: some View {
        VStack(alignment: .leading) {
            RouteGrid(routes: arguments.otherRoutes) { route in
                SubstanceAndRoute(substance: arguments.substance, administrationRoute: route)
            }
        }
        .padding(.horizontal)
        .navigationBarTitle("Other Routes")
    }
}

#Preview {
    ChooseOtherRouteScreen(
        arguments: .init(substance: .psychonautWiki(SubstanceRepo.shared.getSubstance(name: "MDMA")!),
                         otherRoutes: [.inhaled, .intravenous, .intramuscular, .smoked]),
        dismiss: {}
    )
}
