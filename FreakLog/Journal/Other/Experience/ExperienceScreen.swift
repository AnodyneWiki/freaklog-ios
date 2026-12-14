import SwiftUI
import CoreData
import AppIntents

extension View {
    // Visibility is stored on entries and their companions, so a change may
    // leave the experience's own fields and relationships untouched.
    func observeExperienceTimeline(_ experience: Experience) -> some View {
        onReceive(NotificationCenter.default.publisher(
            for: .NSManagedObjectContextObjectsDidChange,
            object: experience.managedObjectContext
        )) { change in
            let keys = [NSUpdatedObjectsKey, NSRefreshedObjectsKey]
            if keys.contains(where: { key in
                let objects = change.userInfo?[key] as? Set<NSManagedObject> ?? []
                return objects.contains {
                    if let entry = $0 as? Ingestion { return entry.experience == experience }
                    if let rating = $0 as? ShulginRating { return rating.experience == experience }
                    if let companion = $0 as? SubstanceCompanion {
                        return companion.ingestionsUnwrapped.contains { $0.experience == experience }
                    }
                    return false
                }
            }) {
                experience.objectWillChange.send()
            }
        }
    }
}

private struct HiddenTimelineItemsScreen: View {
    @ObservedObject var experience: Experience
    let includesRatings: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var showsSaveError = false

    var body: some View {
        let ingestions = experience.ingestionsSorted.filter(\.isHiddenInTimeline)
        let ratings = includesRatings ? experience.ratingsWithTimeSorted.filter(\.isHiddenInTimeline) : []
        let companions = experience.ingestionsSorted.compactMap(\.substanceCompanion)
            .filter(\.isHiddenInTimeline).uniqued()
        List {
            if ingestions.isEmpty, ratings.isEmpty, companions.isEmpty {
                Text("Nothing is hidden from this timeline.")
                    .foregroundStyle(.secondary)
            }
            if !ingestions.isEmpty {
                Section("Ingestions") {
                    ForEach(ingestions) { ingestion in
                        item(ingestion.substanceDisplayName, date: ingestion.time) {
                            show(ingestion, keyPath: \.isHiddenInTimeline)
                        }
                    }
                }
            }
            if !ratings.isEmpty {
                Section("Ratings") {
                    ForEach(ratings) { rating in
                        item(rating.optionUnwrapped.stringRepresentation, date: rating.time) {
                            show(rating, keyPath: \.isHiddenInTimeline)
                        }
                    }
                }
            }
            if !companions.isEmpty {
                Section {
                    ForEach(companions) { companion in
                        item(PersistenceController.shared.displayName(for: companion.substanceNameUnwrapped)) {
                            show(companion, keyPath: \.isHiddenInTimeline)
                        }
                    }
                } header: {
                    Text("Hidden by Default")
                } footer: {
                    Text("Showing one of these substances changes its default for all timelines.")
                }
            }
        }
        .navigationTitle("Hidden Items")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .closeAction) { CloseButton { dismiss() } }
        }
        .alert("Couldn’t Update the Timeline", isPresented: $showsSaveError) {
            Button("OK", role: .cancel) {}
        }
        .observeExperienceTimeline(experience)
    }

    private func item(_ name: String, date: Date? = nil, show: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(name)
                if let date {
                    Text(date, format: .dateTime.hour().minute())
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button("Show", action: show)
                .buttonStyle(.borderless)
                .accessibilityLabel("Show \(name) in Timeline")
        }
    }

    private func show<T: NSManagedObject>(_ record: T, keyPath: ReferenceWritableKeyPath<T, Bool>) {
        do {
            let context = try PersistenceController.shared.journalEditContext()
            let editable = try PersistenceController.journalObject(record, in: context)
            editable[keyPath: keyPath] = false
            try context.save()
        } catch {
            showsSaveError = true
        }
    }
}

// swiftlint:disable type_body_length
struct ExperienceScreen: View {
    @ObservedObject var experience: Experience

    @AppStorage(PersistenceController.timeDisplayStyleKey) private var saveableTimeDisplayStyle: SaveableTimeDisplayStyle = .auto
    @State private var isShowingDeleteConfirmation = false
    @State private var sheetToShow: SheetOption?
    @State private var showsHiddenItems = false
    @AppStorage(PersistenceController.isShowingHeartRateOnTimelineKey) private var isShowingHeartRate = false
    @State private var heartRatePhase: HeartRatePhase = .idle
    @State private var heartRateReloadCount = 0
    @AppStorage(PersistenceController.isEyeOpenKey2) var isEyeOpen: Bool = false
    @AppStorage(PersistenceController.isHidingDosageDotsKey) var isHidingDosageDots: Bool = false
    @AppStorage(PersistenceController.isHidingToleranceChartInExperienceKey) var isHidingToleranceChartInExperience: Bool = false
    @AppStorage(PersistenceController.isHidingSubstanceInfoInExperienceKey) var isHidingSubstanceInfoInExperience: Bool = false
    @AppStorage(PersistenceController.areRedosesDrawnIndividuallyKey) var areRedosesDrawnIndividually: Bool = true
    @AppStorage(PersistenceController.independentSubstanceHeightKey) var areSubstanceHeightsIndependent: Bool = true
    @AppStorage(TimelineModel.combinesComparableRoutesKey) private var combinesRoutes = false
    @State private var noteReminder: JournalReminderDraft?
    @State private var pendingIngestionMove: IngestionMove.Receipt?
    @AppStorage(PersistenceController.isOpenLastExperienceSiriTipVisibleKey) private var isSiriTipVisible = false
    @AppStorage(PersistenceController.fabButtonPositionKey) var fabButtonPosition: FabButtonPosition = .right
    @AppStorage(PersistenceController.isAssistantEnabledKey) private var isAssistantEnabled = false

    @State private var isShowingDeleteError = false
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject private var locationManager: LocationManager
    @EnvironmentObject private var toastViewModel: ToastViewModel

    enum SheetOption: Identifiable, Hashable {
        case editTitle
        case editNotes
        case editLocation(experienceLocation: ExperienceLocation)
        case addLocation
        case addRating
        case addTimedNote
        case reminder
        case editTimedNote(timedNote: TimedNote)
        case editIngestion(ingestion: Ingestion)
        case moveIngestions
        // The assistant about this experience, asking the prompt right away if there is one
        case assistant(prompt: String?)

        var id: Self {
            return self
        }
    }

    @available(iOS 16.2, *)
    private func startLiveActivity() {
        Task {
            await ActivityManager.shared.show(experience)
        }
    }

    private func addIngestion() {
        // can't use Navigator as environment object because for some reason this messes up the layout of this screen
        Navigator.shared.showAddIngestionFullScreenCover(startingAt: experience.startTimeForAddedIngestion)
    }


    var body: some View {
        let isCurrent = experience.isCurrent
        let threeHours: TimeInterval = 3*60*60
        let showsAddFab = isCurrent || experience.creationDateUnwrapped.distance(to: .now) < threeHours
        let timeDisplayStyle = saveableTimeDisplayStyle.resolved(isCurrent: isCurrent)
        let myIngestions = experience.myIngestionsSorted
        let timedNotesSorted = experience.timedNotesSorted
        let firstIngestionTime = experience.ingestionsSorted.first?.time
        let myTimelineModel: TimelineModel? = (!myIngestions.isEmpty || !timedNotesSorted.isEmpty)
            ? experience.getMyTimeLineModel(
                areRedosesDrawnIndividually: areRedosesDrawnIndividually,
                areSubstanceHeightsIndependent: areSubstanceHeightsIndependent,
                combinesComparableRoutes: combinesRoutes
            )
            : nil
        FabPosition(alignment: fabButtonPosition.alignment) {
            VStack(spacing: 12) {
                if isAssistantEnabled {
                    Button {
                        sheetToShow = .assistant(prompt: nil)
                    } label: {
                        Label("Assistant", systemImage: "text.bubble")
                            .labelStyle(FabLabelStyle(isSecondary: true))
                    }
                    .buttonStyle(.plain)
                }
                if showsAddFab {
                    AddFabButton(addIngestion: addIngestion) {
                        sheetToShow = .addTimedNote
                    }
                }
            }
        } screen: {
            List {
                if let timelineModel = myTimelineModel {
                    Section {
                        if experience.ingestionsSorted.contains(where: \.isHiddenFromTimeline)
                            || (isEyeOpen && experience.ratingsWithTimeSorted.contains(where: \.isHiddenInTimeline)) {
                            Button { showsHiddenItems = true } label: {
                                Label("Hidden Items", systemImage: "eye.slash")
                            }
                        }
                        TimelineSection(
                            timelineModel: timelineModel,
                            editIngestion: { ingestionToEdit in
                                sheetToShow = .editIngestion(ingestion: ingestionToEdit)
                            },
                            ingestionsSorted: myIngestions,
                            timeDisplayStyle: timeDisplayStyle,
                            isEyeOpen: isEyeOpen,
                            isHidingDosageDots: isHidingDosageDots,
                            isCurrentExperience: isCurrent,
                            timedNotes: timedNotesSorted,
                            firstIngestionTimeForNotes: firstIngestionTime,
                            editTimedNote: { sheetToShow = .editTimedNote(timedNote: $0) },
                            remindAboutTimedNote: { note in
                                let date = note.timeUnwrapped > .now ? note.timeUnwrapped : Date.now.addingTimeInterval(3600)
                                noteReminder = JournalReminderDraft(date: date, source: .timedNote)
                            },
                            heartRateReadings: isShowingHeartRate ? heartRatePhase.readings : [],
                            isShowingHeartRate: $isShowingHeartRate,
                            heartRatePhase: heartRatePhase,
                            onRetryHeartRate: { heartRateReloadCount += 1 }
                        )
                        if #available(iOS 16.2, *) {
                            // The button itself follows whether the user allows live activities
                            if !ProcessInfo.processInfo.isiOSAppOnMac, isCurrent && timelineModel.isWorthDrawing {
                                LiveActivityButton(experience: experience, startLiveActivity: startLiveActivity)
                            }
                        }
                    } header: {
                        HStack {
                            Text(experience.sortDateUnwrapped, format: Date.FormatStyle().day().month().year().weekday(.abbreviated))
                            Spacer()
                            timeDisplayMenu
                            if !myIngestions.isEmpty {
                                NavigationLink {
                                    TimelineScreen(
                                        timelineModel: timelineModel,
                                        timeDisplayStyle: timeDisplayStyle,
                                        heartRateReadings: isShowingHeartRate ? heartRatePhase.readings : []
                                    )
                                } label: {
                                    Label("Timeline screen", systemImage: "arrow.down.left.and.arrow.up.right.square").labelStyle(.iconOnly)
                                }
                            }
                        }
                    }
                    if isEyeOpen && !myIngestions.isEmpty {
                        let cumulativeDoses = ExperienceLogic.myCumulativeDoses(from: myIngestions)
                        if !cumulativeDoses.isEmpty {
                            CumulativeDoseSection(
                                title: "Your Cumulative Dose",
                                cumulativeDoses: cumulativeDoses.sorted { $0.substanceName < $1.substanceName },
                                isHidingDosageDots: isHidingDosageDots,
                                isEyeOpen: isEyeOpen
                            )
                        }
                    }
                }
                let notes = experience.textUnwrapped
                if !notes.isEmpty {
                    Section("Notes") {
                        Button {
                            sheetToShow = .editNotes
                        } label: {
                            Text(notes)
                                .foregroundStyle(.primary)
                                .padding(.vertical, 5)
                        }
                        .accessibilityHint("Edit notes")
                    }
                }
                if isEyeOpen && !experience.ratingsUnwrapped.isEmpty {
                    ShulginRatingSection(
                        experience: experience,
                        timeDisplayStyle: timeDisplayStyle,
                        firstIngestionTime: firstIngestionTime
                    )
                }
                if isEyeOpen && !isHidingToleranceChartInExperience {
                    let chartData = experience.chartData
                    if !chartData.toleranceWindows.isEmpty {
                        ToleranceChartSection(
                            chartData: chartData,
                            experienceStartDate: experience.sortDateUnwrapped,
                            isTimeRelative: timeDisplayStyle == .relativeToNow
                        )
                    }
                }
                if Set(experience.ingestionsSorted.map({ $0.isMine ? "" : $0.consumerNameUnwrapped })).count > 1 {
                    Section {
                        NavigationLink(value: GlobalNavigationDestination.compareExperienceTimelines(experience: experience)) {
                            Label("Compare Timelines", systemImage: "chart.xyaxis.line")
                        }
                    }
                }
                ForEach(experience.getConsumers(areRedosesDrawnIndividually: areRedosesDrawnIndividually, areSubstanceHeightsIndependent: areSubstanceHeightsIndependent)) { consumer in
                    let consumerTimelineModel = consumer.timelineModel
                    Section {
                        TimelineSection(
                            timelineModel: consumerTimelineModel,
                            editIngestion: { ingestionToEdit in
                                sheetToShow = .editIngestion(ingestion: ingestionToEdit)
                            },
                            ingestionsSorted: consumer.ingestionsSorted,
                            timeDisplayStyle: timeDisplayStyle,
                            isEyeOpen: isEyeOpen,
                            isHidingDosageDots: isHidingDosageDots,
                            isCurrentExperience: isCurrent
                        )
                    } header: {
                        HStack {
                            Text(consumer.consumerName)
                            Spacer()
                            NavigationLink(value: GlobalNavigationDestination.timeline(
                                timelineModel: consumerTimelineModel,
                                timeDisplayStyle: timeDisplayStyle)) {
                                    Label("Timeline screen", systemImage: "arrow.down.left.and.arrow.up.right.square").labelStyle(.iconOnly)
                                }
                        }
                    }
                }
                if isEyeOpen && !isHidingSubstanceInfoInExperience {
                    SubstanceInfoSections(substancesUsed: experience.substancesUsed, interactions: experience.interactions) {
                        if isCurrent {
                            SiriTipView(intent: OpenLastExperienceIntent(), isVisible: $isSiriTipVisible)
                        }
                    }
                }
                if let location = experience.location {
                    Section {
                        EditLocationLinkAndMap(experienceLocation: location)
                    } header: {
                        HStack {
                            Text("Location")
                            Spacer()
                            Button {
                                sheetToShow = .editLocation(experienceLocation: location)
                            } label: {
                                Label("Edit Location", systemImage: "pencil")
                                    .labelStyle(.iconOnly)
                            }
                        }
                    }
                }
            }
            .sheet(
                item: $sheetToShow,
                content: { sheet in
                    switch sheet {
                    case .addLocation:
                        AddLocationScreen(locationManager: locationManager, experience: experience)
                    case let .editLocation(experienceLocation):
                        EditLocationScreen(experienceLocation: experienceLocation, locationManager: locationManager)
                    case .editNotes:
                        EditNotesScreen(experience: experience)
                    case .editTitle:
                        EditTitleScreen(experience: experience)
                    case .addRating:
                        AddRatingScreen(experience: experience, canDefineOverall: experience.overallRating == nil)
                    case .addTimedNote:
                        AddTimedNoteScreen(experience: experience)
                    case .reminder:
                        JournalReminderEditor(draft: JournalReminderDraft())
                    case let .editTimedNote(timedNote):
                        EditTimedNoteScreen(timedNote: timedNote, experience: experience)
                    case let .editIngestion(ingestion):
                        EditIngestionScreen(ingestion: ingestion)
                    case .moveIngestions:
                        MoveIngestionsScreen(source: experience) { receipt in withAnimation { pendingIngestionMove = receipt } }
                    case let .assistant(prompt):
                        AssistantScreen(experience: experience, initialPrompt: prompt)
                    }
                })
        }
        .sheet(isPresented: $showsHiddenItems) {
            NavigationStack {
                HiddenTimelineItemsScreen(experience: experience, includesRatings: isEyeOpen)
            }
        }
        .sheet(item: $noteReminder) { JournalReminderEditor(draft: $0) }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // The glass of the bar materializes as it appears and goes
            GlassGroup { moveUndoBar }
        }
        .alert("Couldn’t delete this experience", isPresented: $isShowingDeleteError) {
            Button("OK", role: .cancel) {}
        }
        .navigationTitle(experience.titleUnwrapped)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                ExperienceToolbarContent(
                    experience: experience,
                    sheetToShow: $sheetToShow,
                    isShowingDeleteConfirmation: $isShowingDeleteConfirmation,
                    showsAddIngestion: !showsAddFab,
                    addIngestion: addIngestion
                )
                // Asks from the menu it was chosen in
                .confirmationDialog(
                    "Delete Experience?",
                    isPresented: $isShowingDeleteConfirmation,
                    titleVisibility: .visible,
                    actions: {
                        Button("Delete", role: .destructive) {
                            delete()
                        }
                        Button("Cancel", role: .cancel) {}
                    },
                    message: {
                        Text("This will also delete all of its ingestions.")
                    }
                )
            }
        }
        .observeExperienceTimeline(experience)
        .loadHeartRateOverlay(
            for: myTimelineModel,
            isEnabled: isShowingHeartRate,
            phase: $heartRatePhase,
            reloadCount: heartRateReloadCount
        )
    }

    @ViewBuilder
    private var moveUndoBar: some View {
        if let pendingIngestionMove {
            HStack {
                Text("Ingestions Moved")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button("Undo") { undo(pendingIngestionMove) }
                    .buttonStyle(.bordered)
                Button {
                    withAnimation { self.pendingIngestionMove = nil }
                } label: {
                    Label("Dismiss", systemImage: "xmark")
                        .labelStyle(.iconOnly)
                }
                .frame(minWidth: 44, minHeight: 44)
            }
            .modifier(UndoBarBackground())
        }
    }

    private func undo(_ receipt: IngestionMove.Receipt) {
        do {
            let context = try PersistenceController.shared.journalEditContext()
            let restored = try IngestionMove.undo(receipt, in: context)
            IngestionSaving.didSave(restored, newIngestions: [])
            withAnimation { pendingIngestionMove = nil }
            toastViewModel.showSuccessToast(message: String(localized: "Move Undone"))
        } catch {
            toastViewModel.showErrorToast(message: error.localizedDescription)
        }
    }

    private var timeDisplayMenu: some View {
        Menu {
            Picker("Time Display", selection: $saveableTimeDisplayStyle) {
                ForEach(SaveableTimeDisplayStyle.allCases) { style in
                    Text(style.text).tag(style)
                }
            }
        } label: {
            Label("Time Display", systemImage: "timer")
                .labelStyle(.iconOnly)
        }
    }

    private func delete() {
        Task {
            if await IngestionDeletion.delete(experience: experience) {
                dismiss()
            } else {
                isShowingDeleteError = true
            }
        }
    }
}
// swiftlint:enable type_body_length

// Floats above the content in glass on iOS 26, a material strip along the bottom before
private struct UndoBarBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .padding(.leading, 20)
                .padding(.trailing, 6)
                .padding(.vertical, 4)
                .glassEffect(.regular, in: .capsule)
                .glassEffectTransition(.materialize)
                .padding(.horizontal)
                .padding(.bottom, 8)
        } else {
            content
                .padding(.leading)
                .padding(.trailing, 6)
                .background(.regularMaterial)
        }
    }
}
