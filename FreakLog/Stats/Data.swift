import SwiftUI

// What the statistics count: experiences, ingestions or the doses taken
enum StatsMode: String, CaseIterable, Identifiable {
  case experiences
  case ingestions
  case dosage

  var id: Self { self }

  var title: String {
    switch self {
    case .experiences: "Experiences"
    case .ingestions: "Ingestions"
    case .dosage: "Dosage"
    }
  }

  var explanation: String {
    switch self {
    case .experiences:
      "The chart splits an experience with several substances into equal parts, so each experience adds up to one. "
        + "The list counts every experience a substance was part of."
    case .ingestions:
      "Every ingestion counts once."
    case .dosage:
      "Doses are added up per unit, with custom units converted to the unit of their substance. "
        + "Ingestions without a dose aren't counted. The chart shows one unit at a time."
    }
  }
}

// The journal reduced to what the statistics count, with substances by display name.
// Built once per change of the journal, then counted for whichever range is shown.
struct StatsJournal {
  struct ExperienceEntry {
    let date: Date
    // Distinct display names of the user's own substances
    let names: [String]
  }

  struct IngestionEntry {
    let date: Date
    let name: String
    let dose: Double?
    let unit: String
  }

  // One substance's share of one bar
  struct Bar: Identifiable {
    let period: Date
    let name: String
    let value: Double

    var id: String { "\(period.timeIntervalSince1970)|\(name)" }
  }

  // A substance's count, or its total dose in one unit
  struct Total: Identifiable {
    let name: String
    let substanceName: String
    let unit: String?
    let value: Double

    var id: String { "\(name)|\(unit ?? "")" }
  }

  let experiences: [ExperienceEntry]
  let ingestions: [IngestionEntry]
  let colors: [String: Color]
  // A stored name for each display name, to open the substance's dosage chart
  let substanceNames: [String: String]

  init(
    experiences: [ExperienceEntry],
    ingestions: [IngestionEntry],
    colors: [String: Color],
    substanceNames: [String: String]
  ) {
    self.experiences = experiences
    self.ingestions = ingestions
    self.colors = colors
    self.substanceNames = substanceNames
  }

  // Only the user's own ingestions count; the fetch requests already leave out the others'
  init(
    experiences: some Sequence<Experience>,
    ingestions: some Sequence<Ingestion>,
    companions: some Sequence<SubstanceCompanion>
  ) {
    let persistence = PersistenceController.shared
    var substanceNames: [String: String] = [:]
    func displayName(for substanceName: String) -> String {
      let name = persistence.displayName(for: substanceName)
      if substanceNames[name] == nil { substanceNames[name] = substanceName }
      return name
    }
    self.ingestions = ingestions.map { ingestion in
      IngestionEntry(
        date: ingestion.timeUnwrapped,
        name: displayName(for: ingestion.substanceNameUnwrapped),
        dose: ingestion.pureSubstanceDose,
        unit: ingestion.pureUnits
      )
    }
    self.experiences = experiences.compactMap { experience in
      let names = experience.myIngestionsSorted.map { displayName(for: $0.substanceNameUnwrapped) }.uniqued()
      return names.isEmpty ? nil : ExperienceEntry(date: experience.sortDateUnwrapped, names: names)
    }
    // Charts plot the names as shown, so colors are keyed by display name
    colors = Dictionary(
      companions.map { (persistence.displayName(for: $0.substanceNameUnwrapped), $0.color.swiftUIColor) },
      uniquingKeysWith: { first, _ in first }
    )
    self.substanceNames = substanceNames
  }

  func color(for name: String) -> Color {
    colors[name] ?? SubstanceColor.fallback.swiftUIColor
  }

  func substanceName(for name: String) -> String {
    substanceNames[name] ?? name
  }

  var earliestDate: Date? {
    [experiences.map(\.date).min(), ingestions.map(\.date).min()].compactMap { $0 }.min()
  }

  // The bars of the chart: each substance's part of every period
  func bars(
    _ mode: StatsMode,
    in interval: DateInterval,
    per period: Calendar.Component,
    unit: String? = nil,
    calendar: Calendar = .current
  ) -> [Bar] {
    var sums: [BarKey: Double] = [:]
    func add(_ value: Double, for name: String, at date: Date) {
      guard interval.containsHalfOpen(date) else { return }
      let start = calendar.dateInterval(of: period, for: date)?.start ?? date
      sums[BarKey(period: start, name: name), default: 0] += value
    }
    switch mode {
    case .experiences:
      for experience in experiences {
        let share = 1 / Double(experience.names.count)
        for name in experience.names {
          add(share, for: name, at: experience.date)
        }
      }
    case .ingestions:
      for ingestion in ingestions {
        add(1, for: ingestion.name, at: ingestion.date)
      }
    case .dosage:
      for ingestion in ingestions where ingestion.unit == unit {
        if let dose = ingestion.dose {
          add(dose, for: ingestion.name, at: ingestion.date)
        }
      }
    }
    return sums.map { Bar(period: $0.key.period, name: $0.key.name, value: $0.value) }
      .sorted { ($0.period, $0.name) < ($1.period, $1.name) }
  }

  // The list below the chart, most first; doses are grouped by unit, the most used unit first
  func totals(_ mode: StatsMode, in interval: DateInterval) -> [Total] {
    switch mode {
    case .experiences:
      let names = experiences.filter { interval.containsHalfOpen($0.date) }.flatMap(\.names)
      return counted(names)
    case .ingestions:
      return counted(ingestions.filter { interval.containsHalfOpen($0.date) }.map(\.name))
    case .dosage:
      let units = dosageUnits(in: interval)
      let doses = ingestions.filter { interval.containsHalfOpen($0.date) && $0.dose != nil }
      let sums = Dictionary(grouping: doses) { TotalKey(name: $0.name, unit: $0.unit) }
        .mapValues { $0.compactMap(\.dose).reduce(0, +) }
      return sums.map { key, value in
        Total(name: key.name, substanceName: substanceName(for: key.name), unit: key.unit, value: value)
      }
      .sorted { lhs, rhs in
        let lhsUnit = units.firstIndex(of: lhs.unit ?? "") ?? 0
        let rhsUnit = units.firstIndex(of: rhs.unit ?? "") ?? 0
        if lhsUnit != rhsUnit { return lhsUnit < rhsUnit }
        return (lhs.value, rhs.name) > (rhs.value, lhs.name)
      }
    }
  }

  // Number of experiences or ingestions in the interval
  func count(_ mode: StatsMode, in interval: DateInterval) -> Int {
    switch mode {
    case .experiences: experiences.filter { interval.containsHalfOpen($0.date) }.count
    case .ingestions, .dosage: ingestions.filter { interval.containsHalfOpen($0.date) }.count
    }
  }

  // Units of the ingestions with a dose, the most used first
  func dosageUnits(in interval: DateInterval) -> [String] {
    let doses = ingestions.filter { interval.containsHalfOpen($0.date) && $0.dose != nil }
    return Dictionary(grouping: doses, by: \.unit)
      .sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
      .map(\.key)
  }

  func ingestionsWithoutDose(in interval: DateInterval) -> Int {
    ingestions.filter { interval.containsHalfOpen($0.date) && $0.dose == nil }.count
  }

  private func counted(_ names: [String]) -> [Total] {
    Dictionary(grouping: names, by: { $0 })
      .map { Total(name: $0.key, substanceName: substanceName(for: $0.key), unit: nil, value: Double($0.value.count)) }
      .sorted { ($0.value, $1.name) > ($1.value, $0.name) }
  }

  private struct BarKey: Hashable {
    let period: Date
    let name: String
  }

  private struct TotalKey: Hashable {
    let name: String
    let unit: String
  }
}

extension DateInterval {
  // The end belongs to the next period
  func containsHalfOpen(_ date: Date) -> Bool {
    date >= start && date < end
  }
}

extension StatsJournal {
  static let mock: StatsJournal = {
    let calendar = Calendar.current
    let now = Date.now
    func daysAgo(_ days: Int) -> Date {
      calendar.date(byAdding: .day, value: -days, to: now) ?? now
    }
    let pattern: [(Int, [String])] = [
      (1, ["Caffeine"]), (3, ["Caffeine", "Tyrosine"]), (9, ["Citicoline"]), (20, ["Caffeine"]),
      (40, ["Tyrosine"]), (70, ["Caffeine", "Citicoline"]), (130, ["Caffeine"]), (200, ["Tyrosine"]),
      (300, ["Caffeine"]), (420, ["Caffeine", "Tyrosine"]), (800, ["Citicoline"]),
    ]
    let experiences = pattern.map { ExperienceEntry(date: daysAgo($0.0), names: $0.1) }
    let ingestions = pattern.flatMap { days, names in
      names.map { name in
        IngestionEntry(date: daysAgo(days), name: name, dose: name == "Tyrosine" ? 1500 : 100, unit: "mg")
      }
    }
    return StatsJournal(
      experiences: experiences,
      ingestions: ingestions,
      colors: ["Caffeine": .green, "Tyrosine": .pink, "Citicoline": .blue],
      substanceNames: [:]
    )
  }()
}
