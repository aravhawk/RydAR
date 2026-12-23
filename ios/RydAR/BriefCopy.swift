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

    static func importError(_ error: Error) -> String {
        if let storageError = error as? RouteLibraryError { return storageError.localizedDescription }
        guard let error = error as? RouteImportError else {
            return String(localized: "That file has no route RydAR can read.")
        }
        switch error {
        case .tooLarge, .tooManyPoints:
            return String(localized: "That route is too large to import.")
        case .disconnected:
            return String(localized: "This route file has separate pieces. Export one continuous route and import it again.")
        case .oversparse:
            return String(localized: "This route file has too few points to follow the road. Export it again as a GPX track with more points.")
        case .tooLong, .tooComplex:
            return String(localized: "This route is too long or complex to preview. Split it into shorter routes and import them separately.")
        case .unreadable, .noPoints, .tooShort:
            return String(localized: "That file has no route RydAR can read.")
        }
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
        return String(localized: "Forecast cues: \(forecast) · Issued on route: \(cued)")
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

/// Plain-language help for Curve Brief's optional route file. A GPX file is only the format; drivers never need one to drive.
enum RouteHelpCopy {
    static let importButton = String(localized: "Import a route file")
    static let importHint = String(localized: "Opens Files to pick a GPX route file saved on this iPhone.")
    static let footer = String(localized: "Optional. Preview the tight bends on a drive you plan before you leave. Import a route file (a GPX file is a saved path from a route-planning app), open a saved route, or try the demo route. You don't need a route file to get warnings while driving. Routes stay on this iPhone, and the preview works offline.")
    static let question = String(localized: "How do I get a route file?")
    static let steps = [
        String(localized: "While parked, plan the drive in a route planner that exports GPX, such as Ride with GPS."),
        String(localized: "Export or share the route as a GPX file, then choose Save to Files."),
        String(localized: "Come back here, tap Import a route file, and pick the file."),
    ]
    static let notNavigation = String(localized: "The preview is a forecast of the bends on that route. RydAR does not give turn-by-turn directions.")
}
