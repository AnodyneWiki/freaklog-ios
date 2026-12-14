import SwiftUI

// The preset ranges, and a calendar button that chooses dates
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
      Label("Choose Dates", systemImage: "calendar")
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

private struct ChooseDatesScreen: View {
  let apply: (TimeRange) -> Void

  @State private var start: Date
  @State private var end: Date
  @Environment(\.dismiss) private var dismiss

  init(interval: DateInterval, apply: @escaping (TimeRange) -> Void) {
    self.apply = apply
    _start = State(initialValue: interval.start)
    // The interval ends at the start of the day after the last one
    let lastDay = Calendar.current.date(byAdding: .second, value: -1, to: interval.end) ?? interval.end
    _end = State(initialValue: min(lastDay, .now))
  }

  var body: some View {
    NavigationStack {
      Form {
        DatePicker("Start", selection: $start, in: ...end, displayedComponents: .date)
        DatePicker("End", selection: $end, in: start..., displayedComponents: .date)
      }
      .navigationTitle("Choose Dates")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          CancelButton { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          DoneButton {
            apply(.days(from: start, to: end))
            dismiss()
          }
        }
      }
    }
    .presentationDetents([.medium])
  }
}

#Preview {
  TimeRangePicker(value: .constant(.last12Months), interval: TimeRange.last12Months.interval(earliest: nil))
    .padding()
}
