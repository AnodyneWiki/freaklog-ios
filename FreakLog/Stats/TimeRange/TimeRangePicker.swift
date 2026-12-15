import SwiftUI

// The preset ranges, and a calendar button that chooses months
struct TimeRangePicker: View {
  @Binding var value: TimeRange
  // What is shown now, to start choosing dates from
  let interval: DateInterval

  @State private var isChoosingDates = false

  var body: some View {
    HStack(spacing: 8) {
      Picker("Time Range", selection: presetSelection) {
        ForEach(TimeRange.presets, id: \.self) { range in
          Text(range.label).tag(Optional(range))
        }
      }
      .pickerStyle(.segmented)
      // Filled while chosen dates are shown, like the selected segment
      if value.isCustom {
        chooseDatesButton.buttonStyle(.borderedProminent)
      } else {
        chooseDatesButton.buttonStyle(.bordered)
      }
    }
    .sheet(isPresented: $isChoosingDates) {
      ChooseDatesScreen(interval: interval) { range in
        withAnimation { value = range }
      }
    }
  }

  private var chooseDatesButton: some View {
    Button {
      isChoosingDates = true
    } label: {
      Label("Choose Months", systemImage: "calendar")
        .labelStyle(.iconOnly)
        .frame(minWidth: 28)
    }
    .buttonBorderShape(.capsule)
    .tint(.accentColor)
  }

  // Chosen dates select no preset
  private var presetSelection: Binding<TimeRange?> {
    Binding {
      value.isCustom ? nil : value
    } set: { range in
      if let range {
        withAnimation(.easeInOut) { value = range }
      }
    }
  }
}

// Chooses whole months: rows for the first and the last, each opening the system's month and year wheel
struct ChooseDatesScreen: View {
  let apply: (TimeRange) -> Void

  @State private var start: Date
  @State private var end: Date
  @State private var editing: Edge? = .start
  @Environment(\.dismiss) private var dismiss

  private enum Edge { case start, end }

  init(interval: DateInterval, apply: @escaping (TimeRange) -> Void) {
    self.apply = apply
    // The interval ends at the start of the day after the last one
    let lastDay = Calendar.current.date(byAdding: .second, value: -1, to: interval.end) ?? interval.end
    _start = State(initialValue: min(interval.start, .now))
    _end = State(initialValue: min(lastDay, .now))
  }

  var body: some View {
    NavigationStack {
      Form {
        row("From", date: $start, edge: .start, minimum: nil, maximum: end)
        row("To", date: $end, edge: .end, minimum: start, maximum: .now)
      }
      .navigationTitle("Choose Months")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          CancelButton { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          DoneButton {
            apply(.months(from: start, to: end))
            dismiss()
          }
        }
      }
    }
    .presentationDetents([.medium])
  }

  // Its wheel opens below it, and can't pass the other month or the current one
  @ViewBuilder
  private func row(_ title: String, date: Binding<Date>, edge: Edge, minimum: Date?, maximum: Date) -> some View {
    monthRow(title, date: date.wrappedValue, edge: edge)
    if editing == edge {
      MonthYearPicker(date: date, minimum: minimum, maximum: maximum)
    }
  }

  // Shows the month like the date pickers of Calendar, tinted while its wheel is open
  private func monthRow(_ title: String, date: Date, edge: Edge) -> some View {
    Button {
      withAnimation { editing = editing == edge ? nil : edge }
    } label: {
      LabeledContent(title) {
        Text(date, format: .dateTime.month(.wide).year())
          .foregroundStyle(editing == edge ? Color.accentColor : .primary)
      }
    }
    .foregroundStyle(.primary)
  }
}

// The system's month and year wheel, or a date picker before iOS 17.4
private struct MonthYearPicker: View {
  @Binding var date: Date
  let minimum: Date?
  let maximum: Date

  var body: some View {
    if #available(iOS 17.4, *) {
      MonthYearWheel(date: $date, minimum: minimum, maximum: maximum)
    } else {
      DatePicker("Month", selection: $date, in: (minimum ?? .distantPast) ... max(maximum, minimum ?? maximum), displayedComponents: .date)
        .datePickerStyle(.wheel)
        .labelsHidden()
    }
  }
}

@available(iOS 17.4, *)
private struct MonthYearWheel: UIViewRepresentable {
  @Binding var date: Date
  let minimum: Date?
  let maximum: Date?

  func makeUIView(context: Context) -> UIDatePicker {
    let picker = UIDatePicker()
    picker.datePickerMode = .yearAndMonth
    picker.preferredDatePickerStyle = .wheels
    picker.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
    return picker
  }

  func updateUIView(_ picker: UIDatePicker, context: Context) {
    context.coordinator.date = $date
    picker.minimumDate = minimum
    picker.maximumDate = maximum
    if picker.date != date { picker.setDate(date, animated: false) }
  }

  func makeCoordinator() -> Coordinator { Coordinator(date: $date) }

  final class Coordinator: NSObject {
    var date: Binding<Date>
    init(date: Binding<Date>) { self.date = date }
    @objc func changed(_ picker: UIDatePicker) { date.wrappedValue = picker.date }
  }
}

#Preview {
  TimeRangePicker(value: .constant(.last12Months), interval: TimeRange.last12Months.interval(earliest: nil))
    .padding()
}
