import AlertToast
import SwiftUI
import StoreKit
import CoreData

struct ContentView: View {
    @AppStorage(PersistenceController.needsToSeeWelcomeKey) var needsToSeeWelcome: Bool = true
    @AppStorage(PersistenceController.isEyeOpenKey2) var isEyeOpen2: Bool = false

    var body: some View {
        ContentScreen(isEyeOpen: isEyeOpen2)
            .sheet(isPresented: $needsToSeeWelcome) {
                WelcomeScreen(isShowingWelcome: $needsToSeeWelcome)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.hidden)
                    .interactiveDismissDisabled()
            }
    }
}

struct ContentScreen: View {
    let isEyeOpen: Bool

    @ObservedObject var navigator = Navigator.shared
    @ObservedObject var tabManager = TabManager.shared
    @EnvironmentObject var authenticator: Authenticator

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                // Substances is the search tab: its field takes the place of the tab bar, and it shows the search symbol
                TabView(selection: navigator.binding) {
                    ForEach(filteredTabs) { tab in
                        let isSearch = tab == .substances
                        SwiftUI.Tab(
                            tab.title, systemImage: isSearch ? "magnifyingglass" : tab.icon, value: tab, role: isSearch ? .search : nil
                        ) {
                            stack(for: tab)
                        }
                    }
                }
            } else {
                TabView(selection: navigator.binding) {
                    ForEach(filteredTabs) { tab in
                        view(for: tab)
                    }
                }
            }
        }
        .onChange(of: filteredTabs) { _ in
            if !filteredTabs.contains(navigator.selectedTab) {
                if let firstTab = filteredTabs.first {
                    navigator.selectedTab = firstTab
                }
            }
        }
        .fullScreenCover(isPresented: $navigator.isShowingAddIngestionSheet, onDismiss: {
            maybeRequestAppRating()
        }) {
            AuthenticatorWrapper(authenticator: authenticator) {
                ChooseSubstanceScreen()
            }
            .environment(\.addIngestionStartTime, navigator.addIngestionStartTime)
        }
    }

    var filteredTabs: [Tab] {
        tabManager.enabledTabs.filter { isEyeOpen || !$0.requiresOpenEye }
    }

    func view(for tab: Tab) -> some View {
        stack(for: tab)
            .tabItem {
                Label(tab.title, systemImage: tab.icon)
            }
            .tag(tab)
    }

    private func stack(for tab: Tab) -> some View {
        NavigationStack(path: $navigator[dynamicMember: Navigator.pathKeyPath(for: tab)]) {
            rootScreen(for: tab)
                .navigationDestination(for: GlobalNavigationDestination.self) { destination in
                    getScreen(from: destination)
                }
        }
    }

    @ViewBuilder
    private func rootScreen(for tab: Tab) -> some View {
        switch tab {
        case .stats:
            StatsScreen()
        case .journal:
            JournalScreen(isFavoriteFilterEnabled: $navigator.isFavoriteFilterEnabled)
        case .substances:
            SearchScreen(
                searchText: $navigator.substanceSearchText,
                scope: $navigator.substanceSearchScope,
                isSearchPresented: $navigator.isSubstanceSearchFocused,
                favoritesOnly: $navigator.isFavoriteFilterEnabled
            )
        case .tools:
            ToolsScreen()
        case .settings:
            SettingsScreen()
        }
    }

    @AppStorage(PersistenceController.openUntilRatedCountKey) var openUntilRatedCount: Int = 0

    private func maybeRequestAppRating() {
        if #available(iOS 16.2, *) {
            if openUntilRatedCount < 10 {
                openUntilRatedCount += 1
            } else if openUntilRatedCount == 10 {
                if isEyeOpen && PersistenceController.shared.getIngestionCount() > 10 {
                    if let windowScene = UIApplication.shared.currentWindow?.windowScene {
                        SKStoreReviewController.requestReview(in: windowScene)
                    }
                    openUntilRatedCount += 1
                }
            }
        }
    }

}
