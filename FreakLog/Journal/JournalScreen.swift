import SwiftUI

struct JournalScreen: View {

    @Binding var isFavoriteFilterEnabled: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage(PersistenceController.timeDisplayStyleKey) private var timeDisplayStyle: SaveableTimeDisplayStyle = .auto
    @AppStorage(PersistenceController.isEyeOpenKey2) var isEyeOpen: Bool = false
    @AppStorage(PersistenceController.fabButtonPositionKey) var fabButtonPosition: FabButtonPosition = .right
    @AppStorage(PersistenceController.isHidingJournalTabSwitcherKey) var isHidingJournalTabSwitcher: Bool = false
    @AppStorage(PersistenceController.defaultJournalViewKey) private var defaultTab: JournalViewOption = .allIngestions
    // The tab switched to in the journal, nil while on the default. It doesn't change the default tab setting.
    @State private var switchedTab: JournalViewOption?
    @State private var isAddingTimedNote = false
    @State private var isShowingAssistant = false
    @ObservedObject private var tabManager = TabManager.shared
    @AppStorage(PersistenceController.isAssistantEnabledKey) private var isAssistantEnabled = false

    // Without the switcher there is no way to change tabs, so the default tab is shown
    private var selectedTab: JournalViewOption {
        isHidingJournalTabSwitcher ? defaultTab : switchedTab ?? defaultTab
    }

    private var selectedTabBinding: Binding<JournalViewOption> {
        Binding(get: { selectedTab }, set: { switchedTab = $0 })
    }

    var body: some View {
        FabPosition(alignment: fabButtonPosition.alignment) {
            VStack(spacing: 12) {
                if isAssistantEnabled {
                    Button {
                        isShowingAssistant = true
                    } label: {
                        Label("Assistant", systemImage: "text.bubble")
                            .labelStyle(FabLabelStyle(isSecondary: true))
                    }
                    .buttonStyle(.plain)
                }
                AddFabButton {
                    Navigator.shared.showAddIngestionFullScreenCover()
                } addTimedNote: {
                    isAddingTimedNote = true
                }
            }
        } screen: {
            Group {
                if selectedTab == .experiences {
                    ExperiencesList(
                        searchText: "",
                        isFavoriteFilterEnabled: isFavoriteFilterEnabled,
                        timeDisplayStyle: timeDisplayStyle
                    )
                } else {
                    AllIngestionsView(
                        searchText: "",
                        isFavoriteFilterEnabled: isFavoriteFilterEnabled,
                        timeDisplayStyle: timeDisplayStyle,
                        showsTimeline: !isFavoriteFilterEnabled
                    )
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .customBar(edge: .top) {
                VStack(spacing: 0) {
                    if !isHidingJournalTabSwitcher, !usesTitleMenu, dynamicTypeSize.isAccessibilitySize {
                        HStack {
                            viewPicker.pickerStyle(.menu)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                    }
                    if isFavoriteFilterEnabled {
                        HStack {
                            favoriteButton
                                .labelStyle(.titleAndIcon)
                                .frame(minHeight: 44)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
        }
        // Both tabs share one inline bar, so switching doesn't resize it. On iOS 26 the title is the switcher: it
        // names the shown tab and opens a menu of both. Before, a segmented control takes the title's place.
        .navigationTitle(usesTitleMenu ? Text(selectedTab.text) : Text("Journal"))
        .navigationBarTitleDisplayMode(.inline)
        .modifier(JournalTitleMenu(isEnabled: usesTitleMenu) { viewPicker })
        .onChange(of: defaultTab) { _ in
            switchedTab = nil
        }
        .sheet(isPresented: $isAddingTimedNote) {
            AddTimedNoteScreen(experience: nil)
        }
        .sheet(isPresented: $isShowingAssistant) {
            AssistantScreen(experience: nil, suggestsCurrentSessionSummary: selectedTab == .allIngestions)
        }
        .toolbar {
            if !isHidingJournalTabSwitcher, !usesTitleMenu, !dynamicTypeSize.isAccessibilitySize {
                ToolbarItem(placement: .principal) {
                    viewPicker
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 220)
                }
            }

            if !hasSearchTab {
                ToolbarItem(placement: .navigationBarLeading) {
                    NavigationLink(value: GlobalNavigationDestination.unifiedSearch) {
                        Label("Search", systemImage: "magnifyingglass")
                    }
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                moreMenu
            }
        }
    }

    // On iOS 26 Substances is the search tab, which searches the journal too, so the journal needs no search of its own
    private var hasSearchTab: Bool {
        guard #available(iOS 26.0, *) else { return false }
        return isEyeOpen && tabManager.enabledTabs.contains(.substances)
    }

    private var usesTitleMenu: Bool {
        guard #available(iOS 26.0, *) else { return false }
        return !isHidingJournalTabSwitcher
    }

    private var viewPicker: some View {
        Picker("Journal View", selection: selectedTabBinding) {
            ForEach(JournalViewOption.allCases) { option in
                Text(option.text).tag(option)
            }
        }
    }

    private var moreMenu: some View {
        Menu {
            Button {
                isAddingTimedNote = true
            } label: {
                Label("Add Timed Note", systemImage: "note.text")
            }
            Button {
                Navigator.shared.openInCurrentTab(.calendar)
            } label: {
                Label("Calendar", systemImage: "calendar")
            }
            favoriteButton
            timeDisplayMenu
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
    }

    private var timeDisplayMenu: some View {
        Menu {
            ForEach([SaveableTimeDisplayStyle.auto, .regular, .relativeToNow]) { style in
                Button {
                    timeDisplayStyle = style
                } label: {
                    if timeDisplayStyle == style {
                        Label(style.text, systemImage: "checkmark")
                    } else {
                        Text(style.text)
                    }
                }
            }
        } label: {
            Label("Time Display", systemImage: "timer")
        }
    }

    private var favoriteButton: some View {
        Button {
            isFavoriteFilterEnabled.toggle()
        } label: {
            Label("Favorites", systemImage: isFavoriteFilterEnabled ? "star.fill" : "star")
        }
        .accessibilityAddTraits(isFavoriteFilterEnabled ? .isSelected : [])
    }
}

struct JournalEmptyState: View {
    let message: String
    let offersLogging: Bool

    var body: some View {
        VStack(spacing: 12) {
            Text(message).foregroundStyle(.secondary)
            if offersLogging {
                Button("Log an Ingestion") {
                    Navigator.shared.showAddIngestionFullScreenCover()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }
}

extension View {
    func modify<Content>(@ViewBuilder _ transform: (Self) -> Content) -> Content {
        transform(self)
    }
}

// Tapping the title opens the switcher
private struct JournalTitleMenu<Menu: View>: ViewModifier {
    let isEnabled: Bool
    @ViewBuilder let menu: Menu

    func body(content: Content) -> some View {
        if isEnabled {
            content.toolbarTitleMenu { menu }
        } else {
            content
        }
    }
}
