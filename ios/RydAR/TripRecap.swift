import Foundation

/// One bend the trip actually passed, from the pass log the v2 engine already writes.
struct RecapPass: Equatable {
    var curveID: String
    /// The engine marked this bend's own approach as spoken.
    var spoke: Bool
    var effectiveMPH: Double
    /// The low end of the range the engine used on this pass. The engine speaks above it.
    var rangeLowMPH: Double
}

/// What the engine issued, collected after it requested playback. This is not a receipt of
/// audible delivery. Reading it cannot delay, change or silence a warning.
struct CueLog: Equatable {
    /// Every bend a played cue covered, including the later members of a grouped cue.
    var cuedCurveIDs: Set<String> = []
    var cueCount = 0
    var sharpTurnCautions = 0
    /// The phone reported it could not play audio at least this many times.
    var audioProblems = 0

    mutating func reset() { self = CueLog() }

    /// Called with each update after the engine issued it. `played` is false for a paused or passenger
    /// trip, where the engine issues nothing. It does not attest that sound was heard.
    mutating func note(prompt: DrivePrompt?, spokenLine: String?, warned: [String], played: Bool) {
        guard played, prompt == .speak, spokenLine != nil else { return }
        cueCount += 1
        if warned.isEmpty {
            sharpTurnCautions += 1
        } else {
            cuedCurveIDs.formUnion(warned)
        }
    }
}

enum RecapOutcome: Equatable {
    /// A cue was forecast (its own, or inside a group) and one was spoken.
    case cuedAsForecast
    /// No cue was forecast and none came.
    case quietAsForecast
    /// A cue came that the brief did not forecast.
    case cuedNotForecast
    /// A cue was forecast, none came, and the driver was already under the speed that triggers one.
    case quietBecauseSlower(passMPH: Double, thresholdMPH: Double)
    /// A cue was forecast, none came, and the pass record shows the driver above the trigger speed inside
    /// the bend's warning range. Always shown as a miss. `previousCuedID` names the bend just before it on
    /// the route if that one was cued, which is often why this one stayed quiet, but it stays a miss.
    case missed(passMPH: Double, thresholdMPH: Double, previousCuedID: String?)
    /// The trip never came within pass range of this bend.
    case notReached

    var isMiss: Bool {
        if case .missed = self { return true }
        return false
    }

    var forecastHeld: Bool {
        switch self {
        case .cuedAsForecast, .quietAsForecast: return true
        default: return false
        }
    }
}

struct RecapBend: Equatable, Identifiable {
    var forecast: BendForecast
    var reached: Bool
    var cued: Bool
    var outcome: RecapOutcome
    var id: String { forecast.id }
}

struct TripRecap: Equatable {
    var routeName: String
    var bends: [RecapBend]
    /// Cued bends that were not on the briefed route, for example after leaving it.
    var offRouteCues: Int
    var cueCount: Int
    var sharpTurnCautions: Int
    var audioProblems: Int
    var passengerTrip: Bool

    var priority: [RecapBend] { bends.filter(\.forecast.priority).sorted { $0.forecast.rank < $1.forecast.rank } }
    var priorityReached: Int { priority.filter(\.reached).count }
    var priorityCued: Int { priority.filter(\.cued).count }
    var reached: [RecapBend] { bends.filter(\.reached) }
    var forecastCues: Int { bends.filter { $0.forecast.cue.covered }.count }
    var actualCuedOnRoute: Int { bends.filter(\.cued).count }
    var misses: [RecapBend] { bends.filter(\.outcome.isMiss) }
    /// Reached bends whose outcome differed from the forecast, misses first.
    var differences: [RecapBend] {
        reached.filter { !$0.outcome.forecastHeld }.sorted {
            if $0.outcome.isMiss != $1.outcome.isMiss { return $0.outcome.isMiss }
            return $0.forecast.bend.entryMeters < $1.forecast.bend.entryMeters
        }
    }
    var forecastHeldCount: Int { reached.filter(\.outcome.forecastHeld).count }

    static func make(brief: CurveBrief, passes: [RecapPass], cues: CueLog, passengerTrip: Bool) -> TripRecap {
        var byCurve: [String: RecapPass] = [:]
        for pass in passes {
            // A bend passed twice keeps the pass that spoke, then the faster one.
            if let existing = byCurve[pass.curveID] {
                if existing.spoke && !pass.spoke { continue }
                if existing.spoke == pass.spoke && existing.effectiveMPH >= pass.effectiveMPH { continue }
            }
            byCurve[pass.curveID] = pass
        }
        let rows = brief.bends.enumerated().map { position, forecast -> RecapBend in
            let pass = byCurve[forecast.id]
            let cued = cues.cuedCurveIDs.contains(forecast.id) || pass?.spoke == true
            guard let pass else {
                return RecapBend(forecast: forecast, reached: false, cued: cued, outcome: .notReached)
            }
            let outcome: RecapOutcome
            switch (forecast.cue.covered, cued) {
            case (true, true): outcome = .cuedAsForecast
            case (false, false): outcome = .quietAsForecast
            case (false, true): outcome = .cuedNotForecast
            case (true, false):
                let before = position > 0 ? brief.bends[position - 1].id : nil
                let previousCued = before.flatMap { id in
                    cues.cuedCurveIDs.contains(id) || byCurve[id]?.spoke == true ? id : nil
                }
                outcome = pass.effectiveMPH > pass.rangeLowMPH
                    ? .missed(passMPH: pass.effectiveMPH, thresholdMPH: pass.rangeLowMPH, previousCuedID: previousCued)
                    : .quietBecauseSlower(passMPH: pass.effectiveMPH, thresholdMPH: pass.rangeLowMPH)
            }
            return RecapBend(forecast: forecast, reached: true, cued: cued, outcome: outcome)
        }
        let briefed = Set(brief.bends.map(\.id))
        return TripRecap(
            routeName: brief.routeName,
            bends: rows,
            offRouteCues: cues.cuedCurveIDs.subtracting(briefed).count,
            cueCount: cues.cueCount,
            sharpTurnCautions: cues.sharpTurnCautions,
            audioProblems: cues.audioProblems,
            passengerTrip: passengerTrip
        )
    }
}
