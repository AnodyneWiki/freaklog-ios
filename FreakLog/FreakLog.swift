import SwiftUI
import AlertToast

@main
struct FreakLog: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @StateObject private var toastViewModel = ToastViewModel()
    @StateObject private var locationManager = LocationManager()
    @StateObject private var authenticator = Authenticator()
    @State private var storeReloadID = UUID()
    @State private var pendingJournalURL: URL?
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Reads AnodyneWiki's cached data before the first timeline or dose display asks for it
        Task.detached(priority: .utility) {
            AnodyneCacheFiles.discardLegacyCache()
            AnodyneFallbackStore.shared.preload()
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if appDelegate.isJournalReady {
                    AuthenticatorWrapper(authenticator: authenticator) {
                        LaunchAnimationWrapper {
                            ContentView()
                                .id(storeReloadID)
                                .environment(\.managedObjectContext, PersistenceController.shared.viewContext)
                                .environmentObject(toastViewModel)
                                .environmentObject(authenticator)
                                .environmentObject(locationManager)
                                .accentColor(Color.blue)
                                .task(id: scenePhase) {
                                    if scenePhase == .active { await JournalAutomaticBackups.shared.save() }
                                }
                                .onReceive(NotificationCenter.default.publisher(for: PersistenceController.storeDidReloadNotification)) { _ in
                                    Navigator.shared.resetPaths()
                                    storeReloadID = UUID()
                                }
                                .onReceive(NotificationCenter.default.publisher(for: IngestionDeletion.failureNotification)) { notification in
                                    if let message = notification.object as? String {
                                        toastViewModel.showErrorToast(message: message)
                                    }
                                }
                                .onReceive(NotificationCenter.default.publisher(for: WebhookManager.failureNotification)) { notification in
                                    if let message = notification.object as? String {
                                        toastViewModel.showErrorToast(message: message)
                                    }
                                }
                                .toast(isPresenting: $toastViewModel.isShowingToast, duration: 1) {
                                    AlertToast(
                                        displayMode: .alert,
                                        type: toastViewModel.isSuccessToast ? .complete(.green) : .error(.red),
                                        title: toastViewModel.toastMessage)
                                }
                        }
                    }
                } else {
                    VStack(spacing: 16) {
                        Text("Couldn't open the journal")
                        Button("Retry", action: appDelegate.prepareJournal)
                    }
                }
            }
            .onOpenURL { url in
                guard url == continueJournalURL || url.absoluteString == openLatestExperience else { return }
                pendingJournalURL = url
                openPendingJournalURL()
            }
            .onChange(of: authenticator.isLocked) { _ in openPendingJournalURL() }
            .onChange(of: authenticator.isStartingUp) { _ in openPendingJournalURL() }
            .onChange(of: appDelegate.isJournalReady) { ready in
                if ready { openPendingJournalURL() }
            }
        }
        .onChange(of: scenePhase) { phase in
            authenticator.onChange(of: phase)
        }
    }

    @MainActor
    private func openPendingJournalURL() {
        guard pendingJournalURL != nil, appDelegate.isJournalReady,
              !authenticator.isStartingUp, !authenticator.isLocked else { return }
        pendingJournalURL = nil
        Navigator.shared.openLatestActiveExperience()
    }
}
