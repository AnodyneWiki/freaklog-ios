import SwiftUI

struct FabLabelStyle: LabelStyle {
    // A smaller, quieter button for an action next to the main one
    var isSecondary = false

    func makeBody(configuration: Configuration) -> some View {
        let circleWidth: Double = isSecondary ? 40 : 54
        Group {
            if #available(iOS 26.0, *) {
                // Floats above the content like the tab bar, so it's glass: the main action tinted, the other plain
                FabGlassCircle(isSecondary: isSecondary, width: circleWidth) {
                    icon(configuration)
                }
            } else {
                ZStack {
                    Circle()
                        .fill(isSecondary ? Color(.secondarySystemBackground) : Color.accentColor)
                        .frame(width: circleWidth, height: circleWidth)
                        .shadow(color: Color.black.opacity(0.3), radius: 3, x: 3, y: 3)
                    icon(configuration)
                        .foregroundColor(isSecondary ? .accentColor : .white)
                }
            }
        }
        // Keeps the smaller button at the minimum tap target
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Circle())
    }

    private func icon(_ configuration: Configuration) -> some View {
        Label(configuration)
            .labelStyle(.iconOnly)
            .font(isSecondary ? .title3.weight(.semibold) : .title.weight(.semibold))
    }
}

@available(iOS 26.0, *)
private struct FabGlassCircle<Icon: View>: View {
    let isSecondary: Bool
    let width: Double
    @ViewBuilder let icon: Icon

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        icon
            .foregroundStyle(isSecondary ? Color.primary : tintedForeground)
            .frame(width: width, height: width)
            .glassEffect(isSecondary ? .regular.interactive() : .regular.tint(.accentColor).interactive(), in: .circle)
    }

    // Like the system's tinted glass buttons: white, but black on the lighter tint of dark mode with increased contrast
    private var tintedForeground: Color {
        colorScheme == .dark && contrast == .increased ? .black : .white
    }
}

// The add button of the journal: tapping adds an ingestion, holding adds a timed note
struct AddFabButton: View {
    let addIngestion: () -> Void
    let addTimedNote: () -> Void

    @State private var isPressed = false

    var body: some View {
        Label("New Ingestion", systemImage: "plus")
            .labelStyle(FabLabelStyle())
            // Interactive glass reacts to the touch itself
            .scaleEffect(isPressed && !isGlass ? 0.9 : 1)
            .animation(.easeOut(duration: 0.15), value: isPressed)
            .onTapGesture(perform: addIngestion)
            .onLongPressGesture(minimumDuration: 0.4) {
                playHapticFeedback()
                addTimedNote()
            } onPressingChanged: { isPressing in
                isPressed = isPressing
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { addIngestion() }
            .accessibilityAction(named: "Add Timed Note") { addTimedNote() }
    }

    private var isGlass: Bool {
        if #available(iOS 26.0, *) { true } else { false }
    }
}

#Preview {
    Button {
    } label: {
        Label("New Ingestion", systemImage: "plus").labelStyle(FabLabelStyle())
    }
}
