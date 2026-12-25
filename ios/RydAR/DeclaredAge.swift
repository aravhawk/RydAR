import SwiftUI
#if canImport(DeclaredAgeRange)
import DeclaredAgeRange
#endif

enum AgeBracket: String, Codable {
    case under13, ages13To15, ages16To17, adult18Plus

    /// Apple's bounds are inclusive. A regulated range may straddle our gates.
    init?(lowerBound: Int?, upperBound: Int?) {
        let minimum = lowerBound ?? 0
        let maximum = upperBound ?? Int.max
        guard minimum >= 0, minimum <= maximum else { return nil }
        switch (minimum, maximum) {
        case (_, ..<13): self = .under13
        case (13..., ..<16): self = .ages13To15
        case (16..., ..<18): self = .ages16To17
        case (18..., _): self = .adult18Plus
        default: return nil
        }
    }
}

enum DeclaredAgeResponse: Codable, Equatable {
    enum Source: String, Codable {
        case selfDeclared, guardianDeclared, confirmed, other
    }

    case declinedSharing
    case sharing(bracket: AgeBracket?, source: Source?, parentalControls: Int)
}

@MainActor
protocol AgeRangeProviding {
    var isEligibleForAgeFeatures: Bool { get async throws }
    var isAgeRangeRequired: Bool { get async throws }
    func requestAgeRange() async throws -> DeclaredAgeResponse
}

/// Shared across scenes. Only resolved responses go into app-local defaults.
@MainActor
final class DeclaredAgeCheck {
    static let shared = DeclaredAgeCheck(defaults: .standard)

    private struct Record: Codable {
        let response: DeclaredAgeResponse
        let checkedAt: Date
    }

    private let defaults: UserDefaults
    private let key = "rydar.declaredAge.v1"
    private var checking = false
    private var resetCount = 0

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func reset() {
        resetCount += 1
        defaults.removeObject(forKey: key)
    }

    /// Older systems and the simulator supply no provider. A failed check can retry later.
    @discardableResult
    func check(using provider: (any AgeRangeProviding)?, now: Date = Date(),
               refresh: Bool = false) async -> DeclaredAgeResponse? {
        guard let provider, !checking else { return nil }
        let initialResetCount = resetCount
        checking = true
        defer { checking = false }

        do {
            guard try await provider.isEligibleForAgeFeatures,
                  try await provider.isAgeRangeRequired else {
                if defaults.data(forKey: key) != nil { reset() }
                return nil
            }
            guard resetCount == initialResetCount else { return nil }
            // Reconsult Apple periodically. Only the system knows when a range changes.
            if !refresh, let data = defaults.data(forKey: key),
               let record = try? JSONDecoder().decode(Record.self, from: data),
               (0..<(30 * 86_400)).contains(now.timeIntervalSince(record.checkedAt)) {
                return record.response
            }
            try Task.checkCancellation()
            let response = try await provider.requestAgeRange()
            guard resetCount == initialResetCount else { return nil }
            let record = Record(response: response, checkedAt: now)
            defaults.set(try JSONEncoder().encode(record), forKey: key)
            return response
        } catch {
            // Unavailable service, account, signing and network failures never gate a trip.
            return nil
        }
    }
}

#if canImport(DeclaredAgeRange)
@available(iOS 26.4, *)
private struct SystemAgeRange: AgeRangeProviding {
    let request: DeclaredAgeRangeAction

    var isEligibleForAgeFeatures: Bool {
        get async throws { try await AgeRangeService.shared.isEligibleForAgeFeatures }
    }

    var isAgeRangeRequired: Bool {
        get async throws {
            try await AgeRangeService.shared.requiredRegulatoryFeatures.contains(.declaredAgeRangeRequired)
        }
    }

    func requestAgeRange() async throws -> DeclaredAgeResponse {
        switch try await request(ageGates: 13, 16, 18) {
        case .declinedSharing:
            return .declinedSharing
        case .sharing(let range):
            return .sharing(
                bracket: AgeBracket(lowerBound: range.lowerBound, upperBound: range.upperBound),
                source: range.ageRangeDeclaration.map(Self.source),
                parentalControls: range.activeParentalControls.rawValue
            )
        @unknown default:
            throw AgeRangeService.Error.notAvailable
        }
    }

    private static func source(_ declaration: AgeRangeService.AgeRangeDeclaration) -> DeclaredAgeResponse.Source {
        if declaration == .selfDeclared { return .selfDeclared }
        if declaration == .guardianDeclared { return .guardianDeclared }
        if #available(iOS 26.5, *) {
            return declaration == .confirmed ? .confirmed : .other
        }
        // 26.4 reports separate verification methods. Keep only the confirmation.
        return .confirmed
    }
}

@available(iOS 26.4, *)
private struct DeclaredAgeModifier: ViewModifier {
    @Environment(\.requestAgeRange) private var request
    @Environment(\.scenePhase) private var scenePhase
    @State private var attempted = false
    let canPresent: Bool

    func body(content: Content) -> some View {
        let ready = canPresent && scenePhase == .active
        content.task(id: ready) {
            guard ready, !attempted else { return }
            #if targetEnvironment(simulator)
            await DeclaredAgeCheck.shared.check(using: nil)
            #else
            await DeclaredAgeCheck.shared.check(using: SystemAgeRange(request: request))
            #endif
            if !Task.isCancelled { attempted = true }
        }
    }
}
#endif

extension View {
    @ViewBuilder
    func checkDeclaredAge(canPresent: Bool) -> some View {
        #if canImport(DeclaredAgeRange)
        // 26.0 has the request action, but only 26.4+ can confirm it's required.
        if #available(iOS 26.4, *) {
            modifier(DeclaredAgeModifier(canPresent: canPresent))
        } else {
            self
        }
        #else
        self
        #endif
    }
}
