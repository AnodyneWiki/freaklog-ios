import Charts
import SwiftUI

extension View {
  // Scrolls through a time axis showing `length` at a time, starting at `position`.
  // Before iOS 17 charts can't scroll, so they show everything.
  // No snapping: value-aligned scroll targets make the chart ignore the starting position.
  @ViewBuilder
  func scrollableTimeAxis(length: TimeInterval, position: Binding<Date>) -> some View {
    if #available(iOS 17.0, *) {
      chartScrollableAxes(.horizontal)
        .chartXVisibleDomain(length: length)
        .chartScrollPosition(x: position)
    } else {
      self
    }
  }
}

enum ChartScrolling {
  static var isAvailable: Bool {
    if #available(iOS 17.0, *) { true } else { false }
  }
}
