import Foundation
import SwiftUI

struct TimelineModel: Hashable {
    static let combinesComparableRoutesKey = "timelineCombinesComparableRoutes"

    static func == (lhs: TimelineModel, rhs: TimelineModel) -> Bool {
        lhs.contentHash == rhs.contentHash
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(contentHash)
    }

    // Computed once in init, since equality checks happen on every navigation path diff
    private var contentHash = 0

    let startTime: Date
    let totalWidth: TimeInterval
    let groupDrawables: [GroupDrawable]
    let timeRangeDrawables: [TimeRangeDrawable]
    let ratingDrawables: [RatingDrawable]
    let timedNoteDrawables: [TimedNoteDrawable]
    let axisDrawable: AxisDrawable
    let supportsCombiningRoutes: Bool

    var timeRange: ClosedRange<Date> {
        startTime...startTime.addingTimeInterval(max(0, totalWidth))
    }

    func clampingTime(_ time: Date) -> Date {
        let range = timeRange
        return min(range.upperBound, max(range.lowerBound, time))
    }

    var isWorthDrawing: Bool {
        let allHaveMissingDuration = groupDrawables.allSatisfy { groupDrawable in
            !groupDrawable.hasDurationInfo
        }
        return !(allHaveMissingDuration && ratingDrawables.isEmpty && timedNoteDrawables.isEmpty)
    }

    struct RoaGroup {
        let color: SubstanceColor
        let roaDuration: RoaDuration?
        let weightedLines: [WeightedLine]
        let ingestionRanges: [IngestionRange]
        let canCombine: Bool
    }

    // swiftlint:disable function_body_length
    init(
        substanceGroups: [SubstanceIngestionGroup],
        everythingForEachRating: [EverythingForOneRating],
        everythingForEachTimedNote: [EverythingForOneTimedNote],
        areRedosesDrawnIndividually: Bool,
        areSubstanceHeightsIndependent: Bool,
        visibleTimeRange: ClosedRange<Date>? = nil,
        alignedTimeRange: ClosedRange<Date>? = nil,
        combinesComparableRoutes: Bool = false
    ) {

        let startTime: Date
        let contentStartTime = Self.getStartTime(
            substanceGroups: substanceGroups,
            everythingForEachRating: everythingForEachRating,
            everythingForEachTimedNote: everythingForEachTimedNote
        )
        
        if let alignedTimeRange {
            startTime = alignedTimeRange.lowerBound
        } else if let visibleTimeRange {
            startTime = max(visibleTimeRange.lowerBound, contentStartTime)
        } else {
            startTime = contentStartTime
        }
        self.startTime = startTime

        let substanceGroupsWithRepoInfo = getSubstanceGroupWithRepoInfo(substanceIngestionGroups: substanceGroups)
        var canCombineRoutes = false
        var groupDrawables: [GroupDrawable] = []
        let roaGroups = zip(substanceGroups, substanceGroupsWithRepoInfo).flatMap { substance, resolvedSubstance in
            let routes = zip(substance.routeMinInfos, resolvedSubstance.routeGroups).map { route, routeGroup in
                let ingestionRanges = routeGroup.ingestions.compactMap { ingestion in
                    if let endTime = ingestion.endTime {
                        IngestionRange(startTime: ingestion.time, endTime: endTime)
                    } else {
                        nil
                    }
                }
                return RoaGroup(
                    color: resolvedSubstance.color,
                    roaDuration: routeGroup.roaDuration,
                    weightedLines: routeGroup.ingestions.map { ingestion in
                        WeightedLine(
                            startTime: ingestion.time,
                            endTime: ingestion.endTime,
                            horizontalWeight: ingestion.horizontalWeight,
                            strengthRelativeToCommonDose: ingestion.strengthRelativeToCommonDose,
                            onsetDelayInHours: ingestion.onsetDelayInHours
                        )
                    },
                    ingestionRanges: ingestionRanges,
                    canCombine: route.canCombine
                )
            }
            let comparable = routes.filter(\.canCombine)
            let references = substance.routeMinInfos.filter(\.canCombine)
            let referenceUnits = Set(references.compactMap(\.commonDoseUnits))
            let referenceDoses = Set(references.compactMap(\.commonDose))
            let canCombine = comparable.count > 1 && referenceUnits.count == 1 && referenceDoses.count == 1
            canCombineRoutes = canCombineRoutes || canCombine
            let combines = combinesComparableRoutes && canCombine
            if combines {
                groupDrawables.append(GroupDrawable(
                    startGraph: startTime,
                    color: resolvedSubstance.color,
                    combinedRoutes: comparable,
                    areSubstanceHeightsIndependent: areSubstanceHeightsIndependent
                ))
            }
            for group in routes where !combines || !group.canCombine {
                groupDrawables.append(GroupDrawable(
                    startGraph: startTime,
                    color: group.color,
                    roaDuration: group.roaDuration,
                    weightedLines: group.weightedLines,
                    areRedosesDrawnIndividually: areRedosesDrawnIndividually,
                    areSubstanceHeightsIndependent: areSubstanceHeightsIndependent
                ))
            }
            return routes
        }
        supportsCombiningRoutes = canCombineRoutes
        // Later ingestion curves are drawn on top.
        groupDrawables.sort { $0.startInSeconds < $1.startInSeconds }
        let maxHeight = groupDrawables.map { group in
            group.nonNormalizedHeight
        }.max() ?? 1
        for (index, _) in groupDrawables.enumerated() {
            groupDrawables[index].normalize(maxHeight: maxHeight)
        }
        self.groupDrawables = groupDrawables
        let intermediateRange = roaGroups.flatMap({ group in
            group.ingestionRanges.map { range in
                let startInSeconds = startTime.distance(to: range.startTime)
                let endInSeconds = startTime.distance(to: range.endTime)
                return TimeRangeDrawable.IntermediateRepresentation(color: group.color, startInSeconds: startInSeconds, endInSeconds: endInSeconds)
            }
        }).sorted { lhs, rhs in
            lhs.rangeInSeconds.lowerBound < rhs.rangeInSeconds.lowerBound
        }
        let timeRangeDrawables = intermediateRange.enumerated().map { index, currentRange in
            let intersectionCount = intermediateRange[..<index].filter {
                $0.rangeInSeconds.overlaps(currentRange.rangeInSeconds)
            }.count
            return TimeRangeDrawable(
                color: currentRange.color,
                startInSeconds: currentRange.rangeInSeconds.lowerBound,
                endInSeconds: currentRange.rangeInSeconds.upperBound,
                intersectionCountWithPreviousRanges: intersectionCount
            )
        }
        self.timeRangeDrawables = timeRangeDrawables
        let ratingDrawables = everythingForEachRating.map { rating in
            RatingDrawable(startGraph: startTime, time: rating.time, option: rating.option)
        }
        self.ratingDrawables = ratingDrawables
        let timedNoteDrawables = everythingForEachTimedNote.map { timedNote in
            TimedNoteDrawable(startGraph: startTime, time: timedNote.time, color: timedNote.color)
        }
        self.timedNoteDrawables = timedNoteDrawables
        let sixHours: TimeInterval = 6 * 60 * 60
        let widthOfTimelinesAndRatings = groupDrawables.map { group in
            group.endRelativeToStartInSeconds
        } + ratingDrawables.map { $0.distanceFromStart } + timedNoteDrawables.map { $0.distanceFromStart } + timeRangeDrawables.map { $0.endInSeconds }
        let calculatedMaxWidth: TimeInterval = (widthOfTimelinesAndRatings.max() ?? sixHours)
        
        let finalWidth: TimeInterval
        if let alignedTimeRange {
            finalWidth = alignedTimeRange.upperBound.timeIntervalSince(startTime)
        } else if let visibleTimeRange {
            let currentTime = visibleTimeRange.upperBound
            let windowDurationFromStart = currentTime.timeIntervalSince(startTime)
            
            let allEndDates = groupDrawables.map {
                startTime.addingTimeInterval($0.endRelativeToStartInSeconds)
            } + ratingDrawables.map {
                startTime.addingTimeInterval($0.distanceFromStart)
            } + timedNoteDrawables.map {
                startTime.addingTimeInterval($0.distanceFromStart)
            } + timeRangeDrawables.map {
                startTime.addingTimeInterval($0.endInSeconds)
            }
            
            let maxEndDate = allEndDates.max()
            let calculatedWidthFromCurrentTime = maxEndDate?.timeIntervalSince(currentTime) ?? sixHours
            
            finalWidth = windowDurationFromStart + max(0, calculatedWidthFromCurrentTime)
        } else {
            finalWidth = calculatedMaxWidth
        }
        
        self.totalWidth = finalWidth
        
        axisDrawable = AxisDrawable(startTime: startTime, widthInSeconds: finalWidth)

        // The drawables follow from these inputs plus the start and width, so hash them instead of the drawables
        var hasher = Hasher()
        hasher.combine(startTime)
        hasher.combine(finalWidth)
        hasher.combine(substanceGroups)
        for rating in everythingForEachRating {
            hasher.combine(rating.time)
            hasher.combine(rating.option)
        }
        for timedNote in everythingForEachTimedNote {
            hasher.combine(timedNote.time)
            hasher.combine(timedNote.color)
        }
        hasher.combine(areRedosesDrawnIndividually)
        hasher.combine(areSubstanceHeightsIndependent)
        hasher.combine(combinesComparableRoutes)
        contentHash = hasher.finalize()
    }
    // swiftlint:enable function_body_length

    private static func getStartTime(
        substanceGroups: [SubstanceIngestionGroup],
        everythingForEachRating: [EverythingForOneRating],
        everythingForEachTimedNote: [EverythingForOneTimedNote]
    ) -> Date {
        let ingestionTimes = substanceGroups.flatMap { group in
            group.routeMinInfos.flatMap { route in
                route.ingestions.map { $0.time }
            }
        }
        let potentialStartTimes = ingestionTimes + everythingForEachRating.map { $0.time } + everythingForEachTimedNote.map { $0.time }
        return potentialStartTimes.min() ?? Date()
    }
}
