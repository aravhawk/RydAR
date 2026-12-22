import Foundation

/// Every sentence the Curve Brief and Trip Recap show or read aloud. Keys are in Localizable.xcstrings with
/// Spanish (machine-drafted, pending native review). Only String and Int are interpolated, so each key is
/// exactly the catalog key. Speeds and distances use the app's own unit formatting.
enum BriefCopy {
    static let downloadLine = String(localized: "See the tight bends before you leave. Hear them coming even when you lose signal.")

    static func speed(_ mph: Double) -> String { speedText(mph: mph) }
    static func advice(_ mph: Int) -> String { speedText(mph: Double(mph), down: true) }
    static func distance(_ meters: Double) -> String { distanceText(meters: meters) }

    static func road(_ curve: Curve) -> String {
        curve.roadName.isEmpty ? String(localized: "Unnamed road") : curve.roadName
    }

    static func summary(_ brief: CurveBrief) -> String {
        let length = distance(brief.routeMeters)
        let bends = brief.bends.count
        let cues = brief.expectedCues
        return String(localized: "\(length) · Bends: \(bends) · Cues expected: \(cues)")
    }

    static func title(_ row: BendForecast) -> String {
        let name = road(row.curve)
        let at = distance(row.bend.entryMeters)
        return String(localized: "\(name) at \(at)")
    }

    static func shape(_ row: BendForecast) -> String {
        let radius = radiusText(feet: row.curve.radiusFeet)
        let speed = advice(row.adviceMPH)
        return String(localized: "Radius \(radius) · advice \(speed)")
    }

    static func leadIn(_ row: BendForecast) -> String {
        let arrive = speed(row.arrivalMPH)
        switch row.leadIn {
        case .routeStart(let meters):
            let from = distance(meters)
            return String(localized: "First bend, \(from) from the start. You could arrive near \(arrive).")
        case .openRoad(let meters):
            let gap = distance(meters)
            return String(localized: "After \(gap) of open road you could arrive near \(arrive).")
        case .afterBend(let meters, _, let previousAdvice):
            let gap = distance(meters)
            let before = advice(previousAdvice)
            return String(localized: "Only \(gap) after a \(before) bend, so you will likely still be near \(arrive).")
        }
    }

    static func cue(_ row: BendForecast, in brief: CurveBrief) -> String {
        switch row.cue {
        case .own:
            let to = advice(row.adviceMPH)
            return String(localized: "Expect a cue: slow to \(to).")
        case .leadsGroup(let count):
            let under = advice(row.cueAdviceMPH ?? row.adviceMPH)
            return String(localized: "Expect one grouped cue for \(count) bends, under \(under).")
        case .coveredBy(let id):
            let at = brief.forecast(id: id).map { distance($0.bend.entryMeters) } ?? ""
            return String(localized: "Covered by the grouped cue at \(at).")
        case .quiet:
            let under = speed(row.warnAboveMPH.rounded(.down))
            return String(localized: "Likely quiet: you should already be under \(under).")
        }
    }

    static func why(_ row: BendForecast, in brief: CurveBrief) -> String {
        leadIn(row) + " " + cue(row, in: brief)
    }

    static func paceChange(_ row: BendForecast) -> String {
        let from = speed(row.arrivalMPH)
        let to = advice(row.adviceMPH)
        return String(localized: "About \(from) to \(to)")
    }

    static let assumptions = String(localized: "Forecasts assume you cruise at the speed above on open road, slow to each bend's advice, and speed up gently after it. They come from road shape only. Live warnings are the same with or without a brief.")

    /// The pre-departure briefing, read aloud while parked.
    static func spoken(_ brief: CurveBrief) -> String {
        let name = brief.routeName
        let count = brief.bends.count
        var parts = [String(localized: "Curve brief for \(name). Bends with curve data: \(count).")]
        let priority = brief.priority
        if priority.isEmpty {
            parts.append(String(localized: "No bends to review on this route."))
        } else {
            parts.append(String(localized: "Review first"))
            for row in priority {
                let name = road(row.curve)
                let at = distance(row.bend.entryMeters)
                let from = SpokenCopy.current.speed(mph: row.arrivalMPH, spoken: true)
                let to = SpokenCopy.current.speed(mph: Double(row.adviceMPH), down: true, spoken: true)
                parts.append(String(localized: "\(name) at \(at), slow from about \(from) to \(to)."))
            }
        }
        return parts.joined(separator: " ")
    }

    static func importError(_ error: Error) -> String {
        if let error = error as? RouteImportError, error == .tooLarge || error == .tooManyPoints {
            return String(localized: "That route is too large to import.")
        }
        return String(localized: "That file has no route RydAR can read.")
    }

    // MARK: Recap

    static func priorityReached(_ recap: TripRecap) -> String {
        let reached = recap.priorityReached
        let total = recap.priority.count
        return String(localized: "Priority bends reached: \(reached) of \(total)")
    }

    static func priorityCued(_ recap: TripRecap) -> String {
        let cued = recap.priorityCued
        let total = recap.priority.count
        return String(localized: "Priority bends cued: \(cued) of \(total)")
    }

    static func cueTotals(_ recap: TripRecap) -> String {
        let forecast = recap.forecastCues
        let cued = recap.actualCuedOnRoute
        return String(localized: "Forecast cues: \(forecast) · Cued on route: \(cued)")
    }

    static func held(_ recap: TripRecap) -> String {
        let held = recap.forecastHeldCount
        let reached = recap.reached.count
        return String(localized: "Forecast held on \(held) of \(reached) bends reached.")
    }

    static func outcome(_ outcome: RecapOutcome) -> String {
        switch outcome {
        case .cuedAsForecast: return String(localized: "Cued, as forecast")
        case .quietAsForecast: return String(localized: "Quiet, as forecast")
        case .cuedNotForecast: return String(localized: "Cued, not forecast")
        case .quietBecauseSlower(_, let threshold):
            let under = speed(threshold)
            return String(localized: "No cue: you were already under \(under)")
        case .missed(let pass, let threshold, _):
            let reached = speed(pass)
            let over = speed(threshold)
            return String(localized: "Missed: no cue, though you reached \(reached) near it (over \(over))")
        case .notReached: return String(localized: "Not reached")
        }
    }

    static func missContext(_ outcome: RecapOutcome) -> String? {
        if case .missed(_, _, let previous) = outcome, previous != nil {
            return String(localized: "The bend just before it was cued.")
        }
        return nil
    }

    static func offRoute(_ count: Int) -> String {
        String(localized: "Cues for bends off the briefed route: \(count)")
    }

    static func audioProblems(_ count: Int) -> String {
        String(localized: "Audio problems on this trip: \(count)")
    }

    static func sharpTurns(_ count: Int) -> String {
        String(localized: "Sharp-turn cautions: \(count)")
    }
}
