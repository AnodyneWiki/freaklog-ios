import SwiftUI
import AppIntents

// swiftlint:disable type_body_length
struct ExperienceScreen: View {
    @ObservedObject var experience: Experience

    @AppStorage(PersistenceController.timeDisplayStyleKey) private var saveableTimeDisplayStyle: SaveableTimeDisplayStyle = .auto
    @State private var isShowingDeleteConfirmation = false
    @State private var sheetToShow: SheetOption?
    @State private var hiddenIngestions: Set<ObjectIdentifier> = []
    @State private var hiddenRatings: Set<ObjectIdentifier> = []
    @AppStorage(PersistenceController.isEyeOpenKey2) var isEyeOpen: Bool = false
    @AppStorage(PersistenceController.isHidingDosageDotsKey) var isHidingDosageDots: Bool = false
    @AppStorage(PersistenceController.isHidingToleranceChartInExperienceKey) var isHidingToleranceChartInExperience: Bool = false
    @AppStorage(PersistenceController.isHidingSubstanceInfoInExperienceKey) var isHidingSubstanceInfoInExperience: Bool = false
    @AppStorage(PersistenceController.areRedosesDrawnIndividuallyKey) var areRedosesDrawnIndividually: Bool = true
    @AppStorage(PersistenceController.independentSubstanceHeightKey) var areSubstanceHeightsIndependent: Bool = true
    @AppStorage(PersistenceController.isOpenLastExperienceSiriTipVisibleKey) private var isSiriTipVisible = false
    @AppStorage(PersistenceController.fabButtonPositionKey) var fabButtonPosition: FabButtonPosition = .right
    @AppStorage(PersistenceController.isAssistantEnabledKey) private var isAssistantEnabled = false

    @State private var isShowingDeleteError = false
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject private var locationManager: LocationManager

    enum SheetOption: Identifiable, Hashable {
        case editTitle
        case editNotes
        case editLocation(experienceLocation: ExperienceLocation)
        case addLocation
        case addRating
        case addTimedNote
        case editTimedNote(timedNote: TimedNote)
        case editIngestion(ingestion: Ingestion)
        // The assistant about this experience, asking the prompt right away if there is one
        case assistant(prompt: String?)

        var id: Self {
            return self
        }
    }

    @available(iOS 16.2, *)
    private func startLiveActivity() {
        Task {
            await ActivityManager.shared.show(experience, hiddenIngestions: hiddenIngestions, hiddenRatings: hiddenRatings)
        }
    }

    // Hiding ingestions or ratings also hides them in the live activity
    private func updateLiveActivityHiddenItems() {
        guard #available(iOS 16.2, *) else { return }
        ActivityManager.shared.setHidden(ingestions: hiddenIngestions, ratings: hiddenRatings, in: experience)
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
                if !myIngestions.isEmpty || !timedNotesSorted.isEmpty {
                    let timelineModel = experience.getMyTimeLineModel(
                        hiddenIngestions: hiddenIngestions,
                        hiddenRatings: hiddenRatings,
                        areRedosesDrawnIndividually: areRedosesDrawnIndividually,
                        areSubstanceHeightsIndependent: areSubstanceHeightsIndependent
                    )
                    Section {
                        TimelineSection(
                            timelineModel: timelineModel,
                            editIngestion: { ingestionToEdit in
                                sheetToShow = .editIngestion(ingestion: ingestionToEdit)
                            },
                            ingestionsSorted: myIngestions,
                            timeDisplayStyle: timeDisplayStyle,
                            isEyeOpen: isEyeOpen,
                            isHidingDosageDots: isHidingDosageDots,
                            hiddenIngestions: hiddenIngestions,
                            isCurrentExperience: isCurrent,
                            timedNotes: timedNotesSorted,
                            firstIngestionTimeForNotes: firstIngestionTime,
                            editTimedNote: { sheetToShow = .editTimedNote(timedNote: $0) }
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
                                NavigationLink(value: GlobalNavigationDestination.timeline(
                                    timelineModel: timelineModel,
                                    timeDisplayStyle: timeDisplayStyle)) {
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
                if ExperienceHeartRateScreen.isAvailable,
                   let window = ExperienceHeartRateScreen.window(for: experience, includesRatings: isEyeOpen) {
                    Section("Measured Data") {
                        NavigationLink {
                            ExperienceHeartRateScreen(window: window)
                        } label: {
                            Label("Heart Rate", systemImage: "heart")
                        }
                    }
                }
                let notes = experience.textUnwrapped
                if !notes.isEmpty {
                    Section("Notes") {
                        Text(notes)
                            .padding(.vertical, 5)
                            .onTapGesture {
                                sheetToShow = .editNotes
                            }
                    }
                }
                if isEyeOpen && !experience.ratingsUnwrapped.isEmpty {
                    ShulginRatingSection(
                        experience: experience,
                        hiddenRatings: $hiddenRatings,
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
                ForEach(experience.getConsumers(hiddenIngestions: hiddenIngestions, areRedosesDrawnIndividually: areRedosesDrawnIndividually, areSubstanceHeightsIndependent: areSubstanceHeightsIndependent)) { consumer in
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
                            hiddenIngestions: hiddenIngestions,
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
                    case let .editTimedNote(timedNote):
                        EditTimedNoteScreen(timedNote: timedNote, experience: experience)
                    case let .editIngestion(ingestion):
                        EditIngestionScreen(
                            ingestion: ingestion,
                            isHidden: $hiddenIngestions.contains(ingestion.id))
                    case let .assistant(prompt):
                        AssistantScreen(experience: experience, initialPrompt: prompt)
                    }
                })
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
            }
        }
        .onChange(of: hiddenIngestions) { _ in updateLiveActivityHiddenItems() }
        .onChange(of: hiddenRatings) { _ in updateLiveActivityHiddenItems() }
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
