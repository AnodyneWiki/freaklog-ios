import SwiftUI
import UIKit

struct HeartRateReading: Identifiable, Hashable {
    let id: UUID
    let time: Date
    let beatsPerMinute: Double
    let source: String
}

extension [HeartRateReading] {
    func nearest(to time: Date, within maxDistance: TimeInterval = 5 * 60) -> HeartRateReading? {
        var best: HeartRateReading?
        var bestDistance = maxDistance
        for reading in self {
            let distance = abs(reading.time.timeIntervalSince(time))
            if distance <= bestDistance {
                best = reading
                bestDistance = distance
            }
        }
        return best
    }
}

struct EffectTimeline: View {
    let timelineModel: TimelineModel
    var height: Double = 200
    let timeDisplayStyle: TimeDisplayStyle
    var isShowingCurrentTime = true
    var isShowingTopLabels = true
    var spaceToLabels = 5.0
    var heartRateReadings: [HeartRateReading] = []
    private let lineWidth: Double = 5
    private var halfLineWidth: Double {
        lineWidth / 2
    }

    @State private var fingerLocation: CGPoint?
    @State private var canvasWidth: Double = 0
    @State private var scrubHaptics = TimelineScrubHaptics()

    var body: some View {
        VStack(spacing: 0) {
            if isShowingTopLabels {
                timeLabels
            }
            TimelineView(.everyMinute) { timeline in
                let timelineDate = timeline.date
                Canvas { context, size in
                    let pixelsPerSec = size.width / max(1, timelineModel.totalWidth)
                    timelineModel.groupDrawables.forEach { groupDrawable in
                        groupDrawable.draw(
                            context: context,
                            height: size.height,
                            pixelsPerSec: pixelsPerSec,
                            lineWidth: lineWidth
                        )
                    }
                    timelineModel.ratingDrawables.forEach { ratingDrawable in
                        ratingDrawable.draw(
                            context: &context,
                            height: size.height,
                            pixelsPerSec: pixelsPerSec,
                            lineWidth: 3
                        )
                    }
                    timelineModel.timedNoteDrawables.forEach { timedNoteDrawable in
                        timedNoteDrawable.draw(
                            context: context,
                            height: size.height,
                            pixelsPerSec: pixelsPerSec,
                            lineWidth: 3
                        )
                    }
                    timelineModel.timeRangeDrawables.forEach { rangeDrawable in
                        rangeDrawable.draw(
                            context: context,
                            height: size.height,
                            pixelsPerSec: pixelsPerSec
                        )
                    }
                    let fingerDate: Date? = fingerLocation.map { loc in
                        let clampedX = min(max(0, loc.x), size.width)
                        let seconds = (clampedX / max(1, size.width)) * timelineModel.totalWidth
                        return timelineModel.startTime.addingTimeInterval(seconds)
                    }
                    drawHeartRate(in: context, size: size, pixelsPerSec: pixelsPerSec, selectedTime: fingerDate)
                    let shouldDrawCurrentTime = timelineDate > timelineModel.startTime.addingTimeInterval(2 * 60) && timelineDate < timelineModel.startTime.addingTimeInterval(timelineModel.totalWidth) && isShowingCurrentTime
                    if shouldDrawCurrentTime {
                        let currentTimeX = (timelineModel.startTime.distance(to: timelineDate) * pixelsPerSec) + halfLineWidth
                        var path = Path()
                        path.move(to: CGPoint(x: currentTimeX, y: 0))
                        path.addLine(to: CGPoint(x: currentTimeX, y: size.height))
                        context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    }
                    if let fingerLocation, let fingerDate {
                        // draw vertical line
                        var path = Path()
                        path.move(to: CGPoint(x: fingerLocation.x, y: 0))
                        path.addLine(to: CGPoint(x: fingerLocation.x, y: size.height))
                        let lineWidth: CGFloat = 3
                        context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))

                        // draw time (and nearest heart rate, if overlaid)
                        let timeText = getTimeText(time: fingerDate)
                        let text: Text
                        if let nearest = heartRateReadings.nearest(to: fingerDate) {
                            text = (timeText + Text(" · \(Int(nearest.beatsPerMinute.rounded())) bpm").foregroundColor(.pink)).font(.headline)
                        } else {
                            text = timeText.font(.headline)
                        }
                        let resolvedText = context.resolve(text)
                        let textSize = resolvedText.measure(in: size)
                        let verticalDistanceFromFinger: CGFloat = 60
                        let textPaddingLeft: CGFloat = 8
                        let textPaddingTop: CGFloat = 4
                        var topTextY = fingerLocation.y - textSize.height - verticalDistanceFromFinger - 2*textPaddingTop
                        if topTextY < 0 {
                            topTextY = 0
                        }
                        if topTextY > size.height - textSize.height - 2*textPaddingTop {
                            topTextY = size.height - textSize.height - 2*textPaddingTop
                        }
                        var leftTextX = fingerLocation.x - (textSize.width/2) - textPaddingLeft
                        if leftTextX < 0 {
                            leftTextX = 0
                        }
                        if leftTextX + textSize.width + 2*textPaddingLeft > size.width {
                            leftTextX = size.width - textSize.width - 2*textPaddingLeft
                        }
                        let textCenter = CGPoint(x: leftTextX + textSize.width/2 + textPaddingLeft, y: topTextY + (textSize.height/2) + textPaddingTop)
                        let textRect = CGRect(
                            x: leftTextX,
                            y: topTextY,
                            width: textSize.width + 2*textPaddingLeft,
                            height: textSize.height + 2*textPaddingTop
                        )
                        let roundedRectanglePath = RoundedRectangle(cornerRadius: 6, style: .circular).path (in: textRect)
                        context.fill(roundedRectanglePath, with: .color(Color(uiColor: .systemGray6)))
                        context.draw(resolvedText, at: textCenter)
                    }
                }
                .background {
                    GeometryReader { geometry in
                        Color.clear
                            .onAppear { canvasWidth = geometry.size.width }
                            .onChange(of: geometry.size.width) { canvasWidth = $0 }
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: minimumDistanceForDetectingDragGesture)
                        .onChanged({ drag in
                            fingerLocation = drag.location
                            scrubHaptics.scrubbed(
                                to: scrubbedTime(atX: drag.location.x),
                                pixelsPerSec: canvasWidth / max(1, timelineModel.totalWidth)
                            )
                        })
                        .onEnded({ _ in
                            fingerLocation = nil
                            scrubHaptics.ended()
                        })
                )
            }
            .padding(.vertical, spaceToLabels)
            timeLabels
        }
        .frame(height: height)
    }

    private func scrubbedTime(atX x: Double) -> Date {
        let clampedX = min(max(0, x), canvasWidth)
        let seconds = (clampedX / max(1, canvasWidth)) * timelineModel.totalWidth
        return timelineModel.startTime.addingTimeInterval(seconds)
    }

    private func drawHeartRate(in context: GraphicsContext, size: CGSize, pixelsPerSec: Double, selectedTime: Date?) {
        let range = timelineModel.timeRange
        let visible = heartRateReadings.filter { range.contains($0.time) }
        guard !visible.isEmpty, let minBPM = visible.map(\.beatsPerMinute).min(),
              let maxBPM = visible.map(\.beatsPerMinute).max() else { return }

        let topPadding: CGFloat = 10
        let bottomPadding: CGFloat = 10
        let usableHeight = max(1, size.height - topPadding - bottomPadding)
        let span = max(10, maxBPM - minBPM)
        let lowerBound = maxBPM == minBPM ? minBPM - 5 : minBPM

        func point(for reading: HeartRateReading) -> CGPoint {
            let x = reading.time.timeIntervalSince(timelineModel.startTime) * pixelsPerSec
            let normalized = (reading.beatsPerMinute - lowerBound) / span
            let y = topPadding + (1 - normalized) * usableHeight
            return CGPoint(x: x, y: y)
        }

        // Connect consecutive samples within 15 minutes so watch-off gaps don't draw misleading lines.
        let maxGap: TimeInterval = 15 * 60
        var linePath = Path()
        var previous: HeartRateReading?
        for reading in visible {
            let pt = point(for: reading)
            if let prev = previous, reading.time.timeIntervalSince(prev.time) <= maxGap {
                linePath.addLine(to: pt)
            } else {
                linePath.move(to: pt)
            }
            previous = reading
        }
        context.stroke(
            linePath,
            with: .color(.pink.opacity(0.45)),
            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
        )

        let highlightedID = selectedTime.flatMap { visible.nearest(to: $0)?.id }
        for reading in visible {
            let pt = point(for: reading)
            let isSelected = reading.id == highlightedID
            let radius: CGFloat = isSelected ? 4.5 : 2.2
            let dot = Path(ellipseIn: CGRect(x: pt.x - radius, y: pt.y - radius, width: radius * 2, height: radius * 2))
            context.fill(dot, with: .color(.pink))
            if isSelected {
                context.stroke(dot, with: .color(.white), lineWidth: 1.5)
            }
        }

        func drawBPMPill(_ bpm: Int, atTop: Bool) {
            let resolved = context.resolve(Text("\(bpm) bpm").font(.caption2.weight(.semibold)).foregroundColor(.pink))
            let textSize = resolved.measure(in: size)
            let padX: CGFloat = 5
            let padY: CGFloat = 2
            let width = textSize.width + padX * 2
            let height = textSize.height + padY * 2
            let x = max(2, size.width - width - 2)
            let y = atTop ? 2 : max(2, size.height - height - 2)
            let rect = CGRect(x: x, y: y, width: width, height: height)
            context.fill(
                RoundedRectangle(cornerRadius: 4, style: .continuous).path(in: rect),
                with: .color(Color(uiColor: .systemBackground).opacity(0.85))
            )
            context.draw(resolved, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
        }

        let maxRounded = Int(maxBPM.rounded())
        let minRounded = Int(minBPM.rounded())
        drawBPMPill(maxRounded, atTop: true)
        if maxRounded != minRounded {
            drawBPMPill(minRounded, atTop: false)
        }
    }

    func getTimeText(time: Date) -> Text {
        if timeDisplayStyle == .relativeToNow {
            if time > .now {
                let durationText = Text(DateDifference.maxTwoUnitsBetween(.now, and: time))
                return Text("in ") + durationText
            } else {
                let durationText = Text(DateDifference.maxTwoUnitsBetween(time, and: .now))
                return durationText + Text(" ago")
            }
        } else if timeDisplayStyle == .relativeToStart {
            return Text(DateDifference.maxTwoUnitsBetween(timelineModel.startTime, and: time)) + Text(" in")
        } else {
            return Text(time, format: Date.FormatStyle().hour().minute())
        }
    }

    private var timeLabels: some View {
        Canvas { context, size in
            let widthInPixels = size.width
            let pixelsPerSec = widthInPixels / timelineModel.totalWidth
            let fullHours = timelineModel.axisDrawable.getFullHours(
                pixelsPerSec: pixelsPerSec,
                widthInPixels: widthInPixels
            )
            fullHours.forEach { fullHour in
                context.draw(
                    Text(fullHour.label).font(.caption),
                    at: CGPoint(x: fullHour.distanceFromStart, y: size.height / 2),
                    anchor: .center
                )
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// Scrubbing ticks like a dial: a light click at every step of time and a firmer one on full hours.
// The step grows with the time shown, so the clicks never come closer together than a few points.
@MainActor
private final class TimelineScrubHaptics {
    private static let stepsInMinutes: [Double] = [5, 10, 15, 30, 60, 120, 180, 360, 720]
    private static let minimumPointsBetweenTicks: Double = 12

    private var lastStepIndex: Int?
    private let selection = UISelectionFeedbackGenerator()
    private let impact = UIImpactFeedbackGenerator(style: .light)

    func scrubbed(to time: Date, pixelsPerSec: Double) {
        guard pixelsPerSec > 0 else { return }
        let step = Self.step(pixelsPerSec: pixelsPerSec)
        // Counted in local time, so full hours are the ones on the axis also in time zones with half hour offsets
        let localSeconds = time.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: time))
        let index = Int((localSeconds / step).rounded(.down))
        guard let lastStepIndex else {
            // The scrub begins
            lastStepIndex = index
            selection.prepare()
            impact.prepare()
            selection.selectionChanged()
            return
        }
        guard index != lastStepIndex else { return }
        // Moving forward ticks at the start of the new step, moving back at the end of the one left
        let crossedBoundary = Double(max(index, lastStepIndex)) * step
        self.lastStepIndex = index
        if crossedBoundary.truncatingRemainder(dividingBy: 60 * 60) == 0 {
            impact.impactOccurred(intensity: 0.8)
        } else {
            selection.selectionChanged()
        }
        selection.prepare()
        impact.prepare()
    }

    func ended() {
        lastStepIndex = nil
    }

    private static func step(pixelsPerSec: Double) -> TimeInterval {
        let seconds = stepsInMinutes.lazy.map { $0 * 60 }.first { $0 * pixelsPerSec >= minimumPointsBetweenTicks }
        return seconds ?? (stepsInMinutes.last ?? 60) * 60
    }
}

struct EffectTimeline_Previews: PreviewProvider {
    static var previews: some View {
        List {
            Section {
                EffectTimeline(
                    timelineModel: TimelineModel(
                        substanceGroups: substanceGroups,
                        everythingForEachRating: everythingForEachRating,
                        everythingForEachTimedNote: everythingForEachTimedNote,
                        areRedosesDrawnIndividually: false,
                        areSubstanceHeightsIndependent: false
                    ),
                    height: 200,
                    timeDisplayStyle: .regular
                )
            }
        }
    }

    static let everythingForEachRating: [EverythingForOneRating] = [
        EverythingForOneRating(
            time: Date().addingTimeInterval(-2 * 60 * 60),
            option: .fourPlus
        ),
        EverythingForOneRating(
            time: Date().addingTimeInterval(-1 * 60 * 60),
            option: .plus
        ),
    ]

    static let everythingForEachTimedNote: [EverythingForOneTimedNote] = [
        EverythingForOneTimedNote(
            time: Date().addingTimeInterval(-2 * 60 * 60),
            color: .blue
        ),
        EverythingForOneTimedNote(
            time: Date().addingTimeInterval(-1 * 60 * 60),
            color: .green
        ),
    ]

    static let substanceGroups: [SubstanceIngestionGroup] = rawSubstanceGroups.map { group in
        SubstanceIngestionGroup(
            substanceName: group.substanceName,
            color: group.color,
            routeMinInfos: group.routeMinInfos.map { info in
                var info = info
                info.roaDuration = SubstanceRepo.shared.getSubstance(name: group.substanceName)?.getDuration(for: info.route)
                return info
            }
        )
    }

    private static let rawSubstanceGroups: [SubstanceIngestionGroup] = [
        SubstanceIngestionGroup(
            substanceName: "MDMA",
            color: .blue,
            routeMinInfos: [
                RouteMinInfo(
                    route: .oral,
                    ingestions: [
                        IngestionMinInfo(
                            dose: 100,
                            time: .now.addingTimeInterval(-2 * 60 * 60),
                            endTime: nil,
                            onsetDelayInHours: 0
                        ),
                        IngestionMinInfo(
                            dose: 50,
                            time: .now,
                            endTime: nil,
                            onsetDelayInHours: 0
                        ),
                    ]
                ),
            ]
        ),
        SubstanceIngestionGroup(
            substanceName: "Cannabis",
            color: .green,
            routeMinInfos: [
                RouteMinInfo(
                    route: .oral,
                    ingestions: [
                        IngestionMinInfo(
                            dose: 40,
                            time: .now.addingTimeInterval(-3 * 60 * 60),
                            endTime: .now.addingTimeInterval(-0.5 * 60 * 60),
                            onsetDelayInHours: 0
                        ),
                    ]
                ),
            ]
        ),
        SubstanceIngestionGroup(
            substanceName: "Tramadol",
            color: .yellow,
            routeMinInfos: [
                RouteMinInfo(
                    route: .oral,
                    ingestions: [
                        IngestionMinInfo(
                            dose: 40,
                            time: .now.addingTimeInterval(-5 * 60 * 60),
                            endTime: .now.addingTimeInterval(-2 * 60 * 60),
                            onsetDelayInHours: 0
                        ),
                    ]
                ),
            ]
        ),
        SubstanceIngestionGroup(
            substanceName: "Tramadol",
            color: .yellow,
            routeMinInfos: [
                RouteMinInfo(
                    route: .oral,
                    ingestions: [
                        IngestionMinInfo(
                            dose: 40,
                            time: .now.addingTimeInterval(-0.2 * 60 * 60),
                            endTime: .now.addingTimeInterval(2 * 60 * 60),
                            onsetDelayInHours: 0
                        ),
                    ]
                ),
            ]
        ),
        SubstanceIngestionGroup(
            substanceName: "LSD",
            color: .pink,
            routeMinInfos: [
                RouteMinInfo(route: .sublingual, ingestions: [
                    IngestionMinInfo(
                        dose: 100,
                        time: .now.addingTimeInterval(-4 * 60 * 60),
                        endTime: nil,
                        onsetDelayInHours: 0
                    ),
                ]),
            ]
        ),
    ]
}
