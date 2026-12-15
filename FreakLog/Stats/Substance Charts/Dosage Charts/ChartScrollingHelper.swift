import Charts
import SwiftUI

extension View {
  // Scrolls through a time axis showing `length` at a time, starting at `position`.
  // No snapping: value-aligned scroll targets make the chart ignore the starting position.
  func scrollableTimeAxis(length: TimeInterval, position: Binding<Date>) -> some View {
    chartScrollableAxes(.horizontal)
      .chartXVisibleDomain(length: length)
      .chartScrollPosition(x: position)
  }
}
