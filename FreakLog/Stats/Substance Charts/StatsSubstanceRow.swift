import SwiftUI

// A substance in the statistics list, with a bar behind it as long as its share of the largest value
struct StatsSubstanceRow: View {
  let name: String
  let valueText: String
  let color: Color
  // 0 ... 1
  let ratio: Double

  var body: some View {
    HStack(spacing: 14) {
      RoundedRectangle(cornerRadius: 3)
        .fill(color)
        .frame(width: 6, height: 30)
      Text(name)
        .font(.headline)
        .lineLimit(1)
      Spacer(minLength: 8)
      Text(valueText)
        .monospacedDigit()
        .lineLimit(1)
    }
    .padding(.vertical, 4)
  }

  // For listRowBackground, which spans the whole row
  var background: some View {
    GeometryReader { geometry in
      color.opacity(0.2)
        .frame(width: geometry.size.width * min(1, max(0, ratio)))
        .cornerRadius(10, corners: [.topRight, .bottomRight])
        .padding(.vertical, 1)
    }
  }
}

extension View {
  func cornerRadius(_ radius: CGFloat, corners: UIRectCorner) -> some View {
    clipShape(RoundedCorner(radius: radius, corners: corners))
  }
}

struct RoundedCorner: Shape {
  var radius: CGFloat = .infinity
  var corners: UIRectCorner = .allCorners

  func path(in rect: CGRect) -> Path {
    let path = UIBezierPath(roundedRect: rect, byRoundingCorners: corners, cornerRadii: CGSize(width: radius, height: radius))
    return Path(path.cgPath)
  }
}

#Preview {
  let row = StatsSubstanceRow(name: "Caffeine", valueText: "403 experiences", color: .green, ratio: 0.7)
  List {
    row.listRowBackground(row.background)
  }
  .listStyle(.plain)
}
