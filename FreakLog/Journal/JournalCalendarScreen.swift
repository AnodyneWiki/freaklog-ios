import CoreData
import SwiftUI
import HorizonCalendar
import UIKit

struct JournalDay {
    static let startHourKey = "journalDayStartHour"
    static let oneExperiencePerDayKey = "oneExperiencePerDay"

    let calendar: Calendar
    private let startHour: Int

    init(startHour: Int = 0, calendar: Calendar = .current) {
        self.calendar = calendar
        self.startHour = (0..<24).contains(startHour) ? startHour : 0
    }

    func start(of label: Date) -> Date {
        let midnight = calendar.startOfDay(for: label)
        guard startHour != 0 else { return midnight }
        let start = calendar.date(
            bySettingHour: startHour, minute: 0, second: 0, of: midnight,
            matchingPolicy: .nextTime, repeatedTimePolicy: .first
        )
        return start.flatMap { calendar.isDate($0, inSameDayAs: midnight) ? $0 : nil } ?? midnight
    }

    func label(for time: Date) -> Date {
        let today = calendar.startOfDay(for: time)
        guard time < start(of: today) else { return today }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        return calendar.startOfDay(for: yesterday)
    }

    func interval(of component: Calendar.Component, containing time: Date) -> DateInterval? {
        calendar.dateInterval(of: component, for: label(for: time)).map {
            DateInterval(start: start(of: $0.start), end: start(of: $0.end))
        }
    }
}

struct JournalCalendarScreen: View {

    @FetchRequest
    var ingestions: FetchedResults<Ingestion>

    @State private var isFirstAppear = true
    @State private var selectedDay: Date?
    @State private var pendingIngestionDeletion: IngestionDeletion.Request?
    @AppStorage(JournalDay.startHourKey) private var dayStartHour = 0
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title2) private var monthHeaderAllowance: CGFloat = 104

    private let substanceName: String?

    init(substanceName: String? = nil) {
        self.substanceName = substanceName
        _ingestions = FetchRequest(fetchRequest: PersistenceController.historyIngestionsRequest(for: substanceName))
        self.monthsLayout = MonthsLayout.vertical

        let thirtyYears: TimeInterval = 30*12*30*24*60*60
        let startDate = Date.now.addingTimeInterval(-thirtyYears)
        let halfYear: TimeInterval = 6*30*24*60*60
        let endDate = Date.now.addingTimeInterval(halfYear)
        visibleDateRange = startDate...endDate
    }

    var body: some View {
        // Grouped once here instead of a fetch request per visible day cell
        let ingestionsByDay = Dictionary(grouping: ingestions) { journalDay.label(for: $0.timeUnwrapped) }
        let range = historyDateRange(days: ingestionsByDay.keys)
        let today = journalDay.label(for: .now)
        let day = min(max(selectedDay ?? today, range.lowerBound), range.upperBound)
        GeometryReader { geometry in
            let size = geometry.size
            let sideBySide = size.width >= 740
                || (size.width >= 610 && size.height < 430 && !dynamicTypeSize.isAccessibilitySize)
            let layout = sideBySide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            let calendarWidth = min(sideBySide ? size.width * 0.47 : size.width, 460)
            let dayMargin: CGFloat = calendarWidth < 345 ? 2 : 6
            let dayAspectRatio: CGFloat = dynamicTypeSize.isAccessibilitySize ? 1.3 : 1
            let dayWidth = max(0, calendarWidth - 6 * dayMargin) / 7
            let monthHeight = 6 * dayWidth * dayAspectRatio + 5 * 8 + monthHeaderAllowance

            layout {
                calendarPanel(
                    ingestionsByDay, range: range, activeDay: day, dayMargin: dayMargin, dayAspectRatio: dayAspectRatio
                )
                .frame(
                    width: calendarWidth,
                    height: sideBySide ? nil : min(monthHeight, size.height * 0.6)
                )
                Divider()
                dayEntries(ingestionsByDay[day] ?? [], on: day)
            }
        }
        .navigationTitle("Calendar")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if range.contains(today) {
                    Button("Today") {
                        selectedDay = today
                        calendarViewProxy.scrollToDay(
                            containing: today,
                            scrollPosition: .centered,
                            animated: true)
                    }
                }
            }
        }
    }

    private func calendarPanel(
        _ ingestionsByDay: [Date: [Ingestion]],
        range: ClosedRange<Date>,
        activeDay: Date,
        dayMargin: CGFloat,
        dayAspectRatio: CGFloat
    ) -> some View {
        CalendarViewRepresentable(
            calendar: calendar,
            visibleDateRange: range,
            monthsLayout: monthsLayout,
            dataDependency: (ingestionsByDay, activeDay),
            proxy: calendarViewProxy
        )
        .interMonthSpacing(24)
        .verticalDayMargin(8)
        .horizontalDayMargin(dayMargin)
        .dayAspectRatio(dayAspectRatio)
        .monthHeaders { month in
            if let date = calendar.date(from: month.components) {
                Text(date, format: .dateTime.month(.wide).year())
                    .font(.title2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .days { dayComponents in
            if let date = calendar.date(from: dayComponents.components) {
                let day = calendar.startOfDay(for: date)
                DayView(date: day, ingestions: ingestionsByDay[day] ?? [], isSelected: day == activeDay) {
                    selectedDay = day
                }
            }
        }
        .task {
            guard isFirstAppear else { return }
            let initialDay = if substanceName != nil {
                ingestionsByDay.keys.max() ?? range.upperBound
            } else {
                journalDay.label(for: .now)
            }
            selectedDay = min(max(initialDay, range.lowerBound), range.upperBound)
            await Task.yield()
            guard !Task.isCancelled, let selectedDay else { return }
            calendarViewProxy.scrollToDay(containing: selectedDay, scrollPosition: .centered, animated: false)
            isFirstAppear = false
        }
    }

    private func dayEntries(_ entries: [Ingestion], on day: Date) -> some View {
        List {
            Section {
                if entries.isEmpty {
                    Text("No ingestions").foregroundStyle(.secondary)
                }
                ForEach(entries, id: \.objectID) { ingestion in
                    JournalEntryLink(ingestion: ingestion, timeFormat: .dateTime.hour().minute())
                        .confirmIngestionDeletion($pendingIngestionDeletion, of: ingestion)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button {
                                requestIngestionDeletion(ingestion, confirmation: $pendingIngestionDeletion)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            .tint(.red)
                        }
                }
            } header: {
                Text(day, format: .dateTime.weekday(.wide).month().day().year())
            }
        }
        .listStyle(.insetGrouped)
    }

    // MARK: Private

    private let monthsLayout: MonthsLayout
    private let visibleDateRange: ClosedRange<Date>

    @StateObject private var calendarViewProxy = CalendarViewProxy()

    private var journalDay: JournalDay { JournalDay(startHour: dayStartHour, calendar: calendar) }

    private func historyDateRange(days: Dictionary<Date, [Ingestion]>.Keys) -> ClosedRange<Date> {
        guard substanceName != nil,
              let first = days.min(), let last = days.max()
        else { return calendar.startOfDay(for: visibleDateRange.lowerBound)...calendar.startOfDay(for: visibleDateRange.upperBound) }
        let today = journalDay.label(for: .now)
        return min(first, today)...max(last, today)
    }
}

extension PersistenceController {
    static func historyIngestionsRequest(for substanceName: String?) -> NSFetchRequest<Ingestion> {
        let request = ingestionsRequest()
        if let substanceName {
            request.predicate = NSPredicate(format: "substanceName == %@", substanceName)
        }
        return request
    }
}

struct SubstanceHistoryScreen: View {
    let substanceName: String
    @FetchRequest private var ingestions: FetchedResults<Ingestion>

    init(substanceName: String) {
        self.substanceName = substanceName
        _ingestions = FetchRequest(fetchRequest: PersistenceController.historyIngestionsRequest(for: substanceName))
    }

    var body: some View {
        List {
            if ingestions.isEmpty {
                Text("No journal entries yet").foregroundStyle(.secondary)
            } else {
                ForEach(ingestions) { ingestion in
                    JournalEntryLink(ingestion: ingestion, timeFormat: .dateTime.month().day().year().hour().minute())
                }
            }
        }
        .navigationTitle(PersistenceController.shared.displayName(for: substanceName))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    JournalCalendarScreen(substanceName: substanceName)
                } label: {
                    Label("Calendar", systemImage: "calendar")
                }
            }
        }
    }
}

struct JournalEntryLink: View {
    @ObservedObject var ingestion: Ingestion
    let timeFormat: Date.FormatStyle

    @AppStorage(PersistenceController.isEyeOpenKey2) private var isEyeOpen = false
    @AppStorage(PersistenceController.isHidingDosageDotsKey) private var isHidingDosageDots = false

    var body: some View {
        if let experience = ingestion.experience {
            NavigationLink(value: GlobalNavigationDestination.experience(experience: experience)) {
                row
            }
        } else {
            row
        }
    }

    private var row: some View {
        IngestionRow(ingestion: ingestion, isEyeOpen: isEyeOpen, isHidingDosageDots: isHidingDosageDots) {
            Text(ingestion.timeUnwrapped, format: timeFormat)
        }
    }
}

#Preview {
    NavigationStack {
        JournalCalendarScreen()
    }
}

