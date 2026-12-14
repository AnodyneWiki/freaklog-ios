import CoreHaptics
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
    @State private var haptics = HoldHaptics()

    private static let holdDuration = 0.4
    // Taps don't rumble: the ramp only starts once the touch lasts longer than one
    private static let rampDelay = 0.12

    var body: some View {
        Label("New Ingestion", systemImage: "plus")
            .labelStyle(FabLabelStyle())
            // Interactive glass reacts to the touch itself
            .scaleEffect(isPressed && !isGlass ? 0.9 : 1)
            .animation(.easeOut(duration: 0.15), value: isPressed)
            .onTapGesture(perform: addIngestion)
            .onLongPressGesture(minimumDuration: Self.holdDuration) {
                haptics.stopRamp()
                haptics.playClick()
                addTimedNote()
            } onPressingChanged: { isPressing in
                isPressed = isPressing
                if isPressing {
                    haptics.startRamp(after: Self.rampDelay, duration: Self.holdDuration - Self.rampDelay)
                } else {
                    haptics.stopRamp()
                }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { addIngestion() }
            .accessibilityAction(named: "Add Timed Note") { addTimedNote() }
    }

    private var isGlass: Bool {
        if #available(iOS 26.0, *) { true } else { false }
    }
}

// Holding the add button: a rumble that grows until the hold adds a timed note, which clicks
@MainActor
private final class HoldHaptics {
    private var engine: CHHapticEngine?
    private var rampPlayer: CHHapticAdvancedPatternPlayer?

    func startRamp(after delay: TimeInterval, duration: TimeInterval) {
        stopRamp()
        guard let engine = runningEngine() else { return }
        let rumble = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.5),
            ],
            relativeTime: delay,
            duration: duration
        )
        // Starts faint and dull, ends strong and crisp
        let intensity = CHHapticParameterCurve(
            parameterID: .hapticIntensityControl,
            controlPoints: [
                .init(relativeTime: 0, value: 0.15),
                .init(relativeTime: duration, value: 1),
            ],
            relativeTime: delay
        )
        let sharpness = CHHapticParameterCurve(
            parameterID: .hapticSharpnessControl,
            controlPoints: [
                .init(relativeTime: 0, value: -0.3),
                .init(relativeTime: duration, value: 0.3),
            ],
            relativeTime: delay
        )
        do {
            let pattern = try CHHapticPattern(events: [rumble], parameterCurves: [intensity, sharpness])
            let player = try engine.makeAdvancedPlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            rampPlayer = player
        } catch {
            print("Failed to play the hold haptic: \(error)")
        }
    }

    func stopRamp() {
        try? rampPlayer?.stop(atTime: CHHapticTimeImmediate)
        rampPlayer = nil
    }

    func playClick() {
        guard let engine = runningEngine() else {
            playHapticFeedback()
            return
        }
        let click = CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.9),
            ],
            relativeTime: 0
        )
        do {
            let pattern = try CHHapticPattern(events: [click], parameters: [])
            try engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
        } catch {
            playHapticFeedback()
        }
    }

    // Started on every use: the system stops an idle engine and after interruptions
    private func runningEngine() -> CHHapticEngine? {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return nil }
        do {
            if engine == nil {
                let newEngine = try CHHapticEngine()
                newEngine.playsHapticsOnly = true
                newEngine.isAutoShutdownEnabled = true
                engine = newEngine
            }
            try engine?.start()
            return engine
        } catch {
            engine = nil
            return nil
        }
    }
}

#Preview {
    Button {
    } label: {
        Label("New Ingestion", systemImage: "plus").labelStyle(FabLabelStyle())
    }
}
