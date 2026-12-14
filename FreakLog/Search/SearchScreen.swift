import AppIntents
import CoreData
import SwiftUI
import WrappingHStack

enum UnifiedSearchScope: String, CaseIterable, Identifiable {
    case all, journal, library, anodyne

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .journal: "Journal"
        case .library: "Library"
        case .anodyne: "AnodyneWiki"
        }
    }

    var includesJournal: Bool { self == .journal || self == .all }
    var includesLibrary: Bool { self == .library || self == .all }
}

struct JournalSearchScreen: View {
    @ObservedObject private var navigator = Navigator.shared
    @State private var searchText = ""
    @State private var scope = UnifiedSearchScope.journal
    @State private var isSearchPresented = false
    @State private var focusedInitially = false

    var body: some View {
        SearchScreen(
            searchText: $searchText, scope: $scope, isSearchPresented: $isSearchPresented,
            favoritesOnly: $navigator.isFavoriteFilterEnabled, startsInJournal: true
        )
        .task {
            if !focusedInitially {
                focusedInitially = true
                await Task.yield()
                guard !Task.isCancelled else { return }
                isSearchPresented = true
            }
        }
    }
}

struct SearchScreen: View {
    @Binding var searchText: String
    @Binding var scope: UnifiedSearchScope
    @Binding var isSearchPresented: Bool
    @Binding var favoritesOnly: Bool
    var startsInJournal = false

    @AppStorage(PersistenceController.isEyeOpenKey2) private var isEyeOpen = false
    @AppStorage(PersistenceController.isSearchSubstanceSiriTipVisibleKey) private var isSiriTipVisible = false
    @AppStorage(PersistenceController.anodyneInstanceURLKey) private var anodyneInstanceURL = ""
    @State private var filters = UnifiedSearchFilters()
    @State private var isShowingFilters = false
    @State private var isShowingAddCustomSubstance = false
    @State private var ingestionToEdit: Ingestion?
    @State private var noteToEdit: TimedNote?
    @State private var appliedText = ""
    @State private var experienceLimit = 3
    @State private var ingestionLimit = 3
    @State private var noteLimit = 50
    @State private var anodyneEntries: [AnodyneIndexEntry] = []
    @State private var anodyneEntriesInstance: URL?

    @FetchRequest(fetchRequest: PersistenceController.customSubstancesRequest())
    private var customSubstances: FetchedResults<CustomSubstance>

    @FetchRequest(fetchRequest: PersistenceController.substanceOverridesRequest())
    private var overrides: FetchedResults<SubstanceOverride>

    @FetchRequest(fetchRequest: PersistenceController.recentIngestionsRequest(limit: 500))
    private var recentIngestions: FetchedResults<Ingestion>

    private var visibleScope: UnifiedSearchScope { isEyeOpen ? scope : .journal }
    private var categories: [String] { SubstanceRepo.shared.categories.map(\.name) }
    private var terms: [String] { SearchLogic.unifiedTerms(in: searchText) }
    private var journalIsFiltered: Bool {
        favoritesOnly || filters.journalType != .all || filters.ingestionKind != .any
    }
    private var filterIsActive: Bool {
        (visibleScope.includesJournal && journalIsFiltered)
            || (visibleScope.includesLibrary && filters.libraryIsFiltered)
    }

    var body: some View {
        scopedSearch
            .textInputAutocapitalization(.never)
            .disableAutocorrection(true)
            .navigationTitle(startsInJournal ? "Search" : "Substances")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { searchToolbar }
            .sheet(isPresented: $isShowingFilters) {
                UnifiedSearchFilterScreen(
                    scope: visibleScope, filters: $filters, favoritesOnly: $favoritesOnly,
                    categories: categories
                )
            }
            .sheet(isPresented: $isShowingAddCustomSubstance) {
                AddCustomSubstanceView(searchText: searchText.trimmingCharacters(in: .whitespacesAndNewlines)) { arguments in
                    if let destination = Navigator.substanceInfoDestination(for: arguments.substance.name) {
                        Navigator.shared.openInCurrentTab(destination)
                    }
                }
            }
            .sheet(item: $ingestionToEdit) { ingestion in
                EditIngestionScreen(ingestion: ingestion)
            }
            .sheet(item: $noteToEdit) { note in
                if let experience = note.experience {
                    EditTimedNoteScreen(timedNote: note, experience: experience)
                }
            }
            .task(id: searchText) {
                if !terms.isEmpty {
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    guard !Task.isCancelled else { return }
                }
                experienceLimit = 3
                ingestionLimit = 3
                noteLimit = 50
                appliedText = searchText
            }
            .task(id: anodyneInstanceURL) {
                guard isEyeOpen else { return }
                await loadAnodyneEntries()
            }
            .onChange(of: scope) { newScope in
                if isEyeOpen, newScope == .all, anodyneEntries.isEmpty {
                    Task { await loadAnodyneEntries() }
                }
            }
    }

    @ViewBuilder private var scopedSearch: some View {
        if #available(iOS 26, *), !startsInJournal {
            // iOS 26 doesn't show the scopes of a search tab again once its search was dismissed (FB19587916), so the
            // search tab shows its own scope picker at the top, all the time, to browse a scope without searching
            // TODO: Try the system's searchScopes again on newer iOS versions once FB19587916 is fixed.
            searchableResults
                .customBar(edge: .top) {
                    if isEyeOpen {
                        Picker("Search Scope", selection: $scope) { scopeOptions }
                            .pickerStyle(.segmented)
                            .padding(.horizontal)
                            .padding(.bottom, 8)
                    }
                }
        } else if isEyeOpen {
            if #available(iOS 16.4, *) {
                searchableResults.searchScopes($scope, activation: .onSearchPresentation) { scopeOptions }
            } else {
                searchableResults.searchScopes($scope) { scopeOptions }
            }
        } else {
            searchableResults
        }
    }

    private var scopeOptions: some View {
        ForEach(UnifiedSearchScope.allCases) { scope in
            Text(scope.title).tag(scope)
        }
    }

    @ViewBuilder private var searchableResults: some View {
        if #available(iOS 26, *), !startsInJournal {
            // The Substances tab is the search tab, which places its field where the tab bar is
            results.searchable(text: $searchText, isPresented: $isSearchPresented, prompt: searchPrompt)
        } else if #available(iOS 17, *) {
            results.searchable(
                text: $searchText, isPresented: $isSearchPresented,
                placement: .navigationBarDrawer(displayMode: .always), prompt: searchPrompt
            )
        } else {
            results.searchable(
                text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: searchPrompt
            )
        }
    }

    @ToolbarContentBuilder private var searchToolbar: some ToolbarContent {
        if visibleScope != .anodyne {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                filterButton
                if visibleScope.includesLibrary || (visibleScope.includesJournal && !terms.isEmpty) {
                    searchActions
                }
            }
        }
    }

    private var filterButton: some View {
        Button {
            isShowingFilters = true
        } label: {
            Label("Search Filters", systemImage: filterIsActive
                  ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .accessibilityAddTraits(filterIsActive ? .isSelected : [])
    }

    private var searchActions: some View {
        Menu {
            if visibleScope.includesJournal && !terms.isEmpty {
                Section {
                    calendarLink
                }
            }
            if visibleScope.includesLibrary {
                Section {
                    createSubstanceButton
                    if customSubstances.count > 1 {
                        NavigationLink {
                            SimilarCustomSubstancesScreen()
                        } label: {
                            Label("Review Similar Names", systemImage: "rectangle.on.rectangle")
                        }
                    }
                }
            }
        } label: {
            Label("Search Actions", systemImage: "ellipsis.circle")
        }
    }

    private var calendarLink: some View {
        NavigationLink(value: GlobalNavigationDestination.calendar) {
            Label("Open Calendar", systemImage: "calendar")
        }
    }

    @ViewBuilder private var results: some View {
        if visibleScope == .anodyne {
            AnodyneSearchResults(searchText: searchText)
        } else {
            localResults
        }
    }

    private var searchPrompt: Text {
        switch visibleScope {
        case .all: Text("Substances or journal entries")
        case .journal: Text("Journal entries or notes")
        case .library: Text("Substances")
        case .anodyne: Text("AnodyneWiki")
        }
    }

    private var localResults: some View {
        List {
            if terms.isEmpty && visibleScope.includesJournal {
                Section {
                    calendarLink
                }
            }
            if filterIsActive {
                Section {
                    Button {
                        isShowingFilters = true
                    } label: {
                        Label(filterSummary, systemImage: "line.3.horizontal.decrease.circle")
                    }
                    Button("Clear Filters", action: clearVisibleFilters)
                }
            }
            if visibleScope.includesJournal {
                if terms.isEmpty && !journalIsFiltered {
                    if visibleScope == .journal {
                        Text("Search by substance, person, or note. Use quotes to match a phrase.")
                            .foregroundStyle(.secondary)
                    }
                } else if appliedText != searchText {
                    ProgressView().frame(maxWidth: .infinity)
                } else if filters.journalType == .notes {
                    UnifiedTimedNoteResults(
                        terms: terms, details: filters.noteDetails, favoritesOnly: favoritesOnly,
                        limit: noteLimit, edit: { noteToEdit = $0 }, showMore: { noteLimit += 50 }
                    )
                } else {
                    UnifiedJournalResults(
                        terms: terms, customSubstances: Array(customSubstances), type: filters.journalType,
                        ingestionKind: filters.ingestionKind,
                        favoritesOnly: favoritesOnly,
                        experienceLimit: experienceLimit, ingestionLimit: ingestionLimit,
                        isEyeOpen: isEyeOpen,
                        showsEmptyState: visibleScope == .journal,
                        edit: { ingestionToEdit = $0 },
                        showMoreExperiences: { experienceLimit += 25 },
                        showMoreIngestions: { ingestionLimit += 25 }
                    )
                }
            }
            if visibleScope == .library || (visibleScope == .all && (!terms.isEmpty || !journalIsFiltered)) {
                libraryResults
            }
            if visibleScope == .all, !terms.isEmpty, !filters.libraryIsFiltered {
                anodyneInlineResults
            }
        }
        .listStyle(.plain)
        .pinnedHeadersAttachToTopBar()
        .scrollDismissesKeyboard(.interactively)
    }

    private var eligibleCustomSubstances: [CustomSubstance] {
        guard filters.libraryType != .bundled else { return [] }
        return customSubstances.filter { custom in
            libraryFiltersMatch(custom.nameUnwrapped)
                && terms.allSatisfy { term in
                    SearchLogic.substanceName(custom.nameUnwrapped, matches: term)
                        || custom.explanationUnwrapped.localizedStandardContains(term)
                }
        }
    }

    private var eligibleBundledSubstances: [Substance] {
        guard filters.libraryType != .custom else { return [] }
        let candidates = SubstanceRepo.shared.substances.filter { substance in
            let names = [substance.name, substance.displayName] + substance.commonNames
            return libraryFiltersMatch(substance.name)
                && terms.allSatisfy { term in names.contains { SearchLogic.substanceName($0, matches: term) } }
        }
        let ranks = Dictionary(
            recentIngestions.map(\.substanceNameUnwrapped).uniqued().enumerated().map { ($1, $0) },
            uniquingKeysWith: min
        )
        let term = terms.first ?? ""
        return candidates.map { substance in
            let names = [substance.displayName, substance.name] + substance.commonNames
            let prefix = !term.isEmpty && names.contains { $0.cleanSearch.hasPrefix(term.cleanSearch) }
            let common = PersistenceController.shared.categories(for: substance.name).contains("common")
            return (substance, prefix, ranks[substance.name] ?? Int.max, common)
        }.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 }
            if lhs.2 != rhs.2 { return lhs.2 < rhs.2 }
            if lhs.3 != rhs.3 { return lhs.3 }
            return lhs.0.displayName.localizedStandardCompare(rhs.0.displayName) == .orderedAscending
        }.map(\.0)
    }

    private func libraryFiltersMatch(_ name: String) -> Bool {
        if !filters.categories.isEmpty {
            let categories = PersistenceController.shared.categories(for: name)
            guard filters.categories.allSatisfy(categories.contains) else { return false }
        }
        return true
    }

    @ViewBuilder private var libraryResults: some View {
        let bundled = eligibleBundledSubstances
        let custom = eligibleCustomSubstances
        if visibleScope == .library, terms.isEmpty, isSiriTipVisible {
            SiriTipView(intent: SearchSubstancesIntent(), isVisible: $isSiriTipVisible)
        }
        if !bundled.isEmpty {
            Section("Substances") {
                ForEach(bundled) { substance in
                    SearchSubstanceRow(substance: substance)
                        .contextMenu { historyLink(substance.name) }
                }
            }
        }
        if !custom.isEmpty {
            Section("Custom Substances") {
                ForEach(custom) { substance in
                    NavigationLink(value: GlobalNavigationDestination.customSubstance(customSubstance: substance)) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(substance.nameUnwrapped).font(.headline)
                            if !substance.explanationUnwrapped.isEmpty {
                                Text(substance.explanationUnwrapped).font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            WrappingHStack(alignment: .leading, horizontalSpacing: 3, verticalSpacing: 3) {
                                ForEach(PersistenceController.shared.categories(for: substance.nameUnwrapped), id: \.self) {
                                    Chip(name: $0)
                                }
                            }
                        }
                    }
                    .contextMenu { historyLink(substance.nameUnwrapped) }
                }
            }
        }
        if visibleScope == .library && bundled.isEmpty && custom.isEmpty {
            Section("Library") {
                Text("No matching substances").foregroundStyle(.secondary)
                createSubstanceButton
            }
        }
    }

    private var matchingAnodyneEntries: [AnodyneIndexEntry] {
        guard anodyneEntriesInstance == AnodyneSubstance.baseURL, !terms.isEmpty else { return [] }
        let matches = anodyneEntries.filter { entry in
            let fields = [entry.title] + entry.abbreviations + entry.classes
            return terms.allSatisfy { term in
                fields.contains { SearchLogic.substanceName($0, matches: term) }
            }
        }
        let first = terms.first ?? ""
        let prefix = matches.filter { entry in
            ([entry.title] + entry.abbreviations).contains { $0.cleanSearch.hasPrefix(first.cleanSearch) }
        }
        let rest = matches.filter { entry in
            !([entry.title] + entry.abbreviations).contains { $0.cleanSearch.hasPrefix(first.cleanSearch) }
        }
        return prefix + rest
    }

    @ViewBuilder private var anodyneInlineResults: some View {
        let matches = matchingAnodyneEntries
        if !matches.isEmpty {
            Section("AnodyneWiki") {
                ForEach(matches) { entry in
                    NavigationLink(value: GlobalNavigationDestination.anodyneSubstance(title: entry.title)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.title).font(.headline)
                            if !entry.abbreviations.isEmpty {
                                Text(entry.abbreviations.joined(separator: ", "))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            if !entry.classes.isEmpty {
                                WrappingHStack(alignment: .leading, horizontalSpacing: 3, verticalSpacing: 3) {
                                    ForEach(entry.classes, id: \.self) { Chip(name: $0) }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func loadAnodyneEntries() async {
        let instance = AnodyneSubstance.baseURL
        let client = AnodyneClient.shared
        let context = await client.requestContext()
        guard !Task.isCancelled, context.baseURL == instance else { return }
        if AnodyneClient.isAutomaticLoadingEnabled {
            if let loaded = try? await client.indexEntries(using: context),
               await client.isCurrent(context), !Task.isCancelled, instance == AnodyneSubstance.baseURL {
                anodyneEntriesInstance = instance
                anodyneEntries = loaded
            }
        } else {
            let cached = await client.cachedIndexEntries(using: context)
            if !Task.isCancelled, instance == AnodyneSubstance.baseURL {
                anodyneEntriesInstance = instance
                anodyneEntries = cached
            }
        }
    }

    private var createSubstanceButton: some View {
        Button {
            isShowingAddCustomSubstance = true
        } label: {
            Label("New Custom Substance", systemImage: "plus")
        }
    }

    private func historyLink(_ name: String) -> some View {
        Button {
            Navigator.shared.openInCurrentTab(.substanceHistory(name: name))
        } label: {
            Label("Open History", systemImage: "chart.bar")
        }
    }

    private var filterSummary: String {
        var labels: [String] = []
        if visibleScope.includesJournal {
            if favoritesOnly { labels.append(String(localized: "Favorites")) }
            if filters.journalType != .all { labels.append(filters.journalType.title) }
            if filters.journalType == .notes {
                if let mood = filters.noteDetails.mood {
                    labels.append(String(localized: "Mood \(mood.title)"))
                }
                if let energy = filters.noteDetails.energy {
                    labels.append(String(localized: "Energy \(energy.title)"))
                }
            } else if filters.ingestionKind != .any {
                labels.append(filters.ingestionKind.title)
            }
        }
        if visibleScope.includesLibrary {
            if filters.libraryType != .all { labels.append(filters.libraryType.title) }
            labels.append(contentsOf: filters.categories.sorted().map(\.localizedCapitalized))
        }
        return labels.formatted(.list(type: .and))
    }

    private func clearVisibleFilters() {
        if visibleScope.includesJournal {
            filters.clearJournal()
            favoritesOnly = false
        }
        if visibleScope.includesLibrary { filters.clearLibrary() }
    }
}

private struct UnifiedTimedNoteResults: View {
    let limit: Int
    let edit: (TimedNote) -> Void
    let showMore: () -> Void

    @FetchRequest private var notes: FetchedResults<TimedNote>

    init(
        terms: [String], details: TimedNoteDetails, favoritesOnly: Bool, limit: Int,
        edit: @escaping (TimedNote) -> Void, showMore: @escaping () -> Void
    ) {
        self.limit = limit
        self.edit = edit
        self.showMore = showMore
        let query = UnifiedJournalQuery(terms: terms, customSubstances: [], favoritesOnly: favoritesOnly)
        _notes = FetchRequest(fetchRequest: query.timedNotesRequest(limit: limit + 1, details: details))
    }

    var body: some View {
        Section("Timed Notes") {
            if notes.isEmpty {
                Text("No matching notes").foregroundStyle(.secondary)
            }
            ForEach(notes.prefix(limit)) { note in
                Button {
                    edit(note)
                } label: {
                    TimedNoteRow(timedNote: note) {
                        Text(note.timeUnwrapped.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                .buttonStyle(.plain)
                .disabled(note.experience == nil)
            }
            if notes.count > limit {
                Button("Show More Timed Notes", action: showMore)
            }
        }
    }
}

private struct UnifiedJournalResults: View {
    let type: UnifiedSearchFilters.JournalType
    let experienceLimit: Int
    let ingestionLimit: Int
    let isEyeOpen: Bool
    let showsEmptyState: Bool
    let edit: (Ingestion) -> Void
    let showMoreExperiences: () -> Void
    let showMoreIngestions: () -> Void

    @FetchRequest private var experiences: FetchedResults<Experience>
    @FetchRequest private var ingestions: FetchedResults<Ingestion>
    @AppStorage(PersistenceController.isHidingDosageDotsKey) private var hidesDosageDots = false

    init(
        terms: [String], customSubstances: [CustomSubstance], type: UnifiedSearchFilters.JournalType,
        ingestionKind: UnifiedJournalQuery.IngestionKind,
        favoritesOnly: Bool, experienceLimit: Int, ingestionLimit: Int, isEyeOpen: Bool,
        showsEmptyState: Bool,
        edit: @escaping (Ingestion) -> Void,
        showMoreExperiences: @escaping () -> Void,
        showMoreIngestions: @escaping () -> Void
    ) {
        self.type = type
        self.experienceLimit = experienceLimit
        self.ingestionLimit = ingestionLimit
        self.isEyeOpen = isEyeOpen
        self.showsEmptyState = showsEmptyState
        self.edit = edit
        self.showMoreExperiences = showMoreExperiences
        self.showMoreIngestions = showMoreIngestions
        let query = UnifiedJournalQuery(
            terms: terms, customSubstances: customSubstances, favoritesOnly: favoritesOnly,
            ingestionKind: ingestionKind
        )
        let experienceRequest = query.experiencesRequest(limit: experienceLimit + 1)
        if type == .ingestions { experienceRequest.predicate = NSPredicate(value: false) }
        let ingestionRequest = query.ingestionsRequest(limit: ingestionLimit + 1)
        if type == .experiences { ingestionRequest.predicate = NSPredicate(value: false) }
        _experiences = FetchRequest(fetchRequest: experienceRequest)
        _ingestions = FetchRequest(fetchRequest: ingestionRequest)
    }

    var body: some View {
        if showsEmptyState && experiences.isEmpty && ingestions.isEmpty {
            Section("Journal") {
                Text("No matching entries").foregroundStyle(.secondary)
            }
        }
        if !experiences.isEmpty {
            Section("Experiences") {
                ForEach(experiences.prefix(experienceLimit)) { experience in
                    NavigationLink(value: GlobalNavigationDestination.experience(experience: experience)) {
                        ExperienceRowContent(
                            experience: experience, timeDisplayStyle: .regular, locationName: experience.location?.name
                        )
                    }
                }
                if experiences.count > experienceLimit {
                    Button("Show More", action: showMoreExperiences)
                }
            }
        }
        if !ingestions.isEmpty {
            Section("Ingestions") {
                ForEach(ingestions.prefix(ingestionLimit)) { ingestion in
                    Button {
                        edit(ingestion)
                    } label: {
                        IngestionRow(ingestion: ingestion, isEyeOpen: isEyeOpen, isHidingDosageDots: hidesDosageDots) {
                            Text(ingestion.timeUnwrapped.formatted(date: .abbreviated, time: .shortened))
                        }
                    }
                    .contextMenu {
                        Button {
                            edit(ingestion)
                        } label: {
                            Label("Edit Ingestion", systemImage: "pencil")
                        }
                        if let start = ingestion.time {
                            Button {
                                Navigator.shared.showAddIngestionFullScreenCover(startingAt: start)
                            } label: {
                                Label("Add at Same Time", systemImage: "clock.badge.plus")
                            }
                        }
                    }
                    .swipeActions(allowsFullSwipe: false) {
                        if let start = ingestion.time {
                            Button {
                                Navigator.shared.showAddIngestionFullScreenCover(startingAt: start)
                            } label: {
                                Label("Add at Same Time", systemImage: "clock.badge.plus")
                            }
                        }
                    }
                }
                if ingestions.count > ingestionLimit {
                    Button("Show More", action: showMoreIngestions)
                }
            }
        }
    }
}
