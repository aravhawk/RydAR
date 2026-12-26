import XCTest
@testable import RydAR

final class DeclaredAgeTests: XCTestCase {
    func testCaliforniaGatesAndInclusiveEdges() {
        XCTAssertEqual(AgeBracket(lowerBound: nil, upperBound: 12), .under13)
        XCTAssertEqual(AgeBracket(lowerBound: 13, upperBound: 15), .ages13To15)
        XCTAssertEqual(AgeBracket(lowerBound: 16, upperBound: 17), .ages16To17)
        XCTAssertEqual(AgeBracket(lowerBound: 18, upperBound: nil), .adult18Plus)
        for (age, expected) in [(0, AgeBracket.under13), (12, .under13), (13, .ages13To15),
                                (15, .ages13To15), (16, .ages16To17), (17, .ages16To17), (18, .adult18Plus)] {
            XCTAssertEqual(AgeBracket(lowerBound: age, upperBound: age), expected)
        }
    }

    func testCustomBoundsRequireOneUnambiguousBracket() {
        XCTAssertEqual(AgeBracket(lowerBound: 6, upperBound: 10), .under13)
        XCTAssertEqual(AgeBracket(lowerBound: 14, upperBound: 15), .ages13To15)
        XCTAssertEqual(AgeBracket(lowerBound: 21, upperBound: nil), .adult18Plus)
        XCTAssertNil(AgeBracket(lowerBound: nil, upperBound: nil))
        XCTAssertNil(AgeBracket(lowerBound: nil, upperBound: 15))
        XCTAssertNil(AgeBracket(lowerBound: 12, upperBound: 14))
        XCTAssertNil(AgeBracket(lowerBound: 15, upperBound: 16))
        XCTAssertNil(AgeBracket(lowerBound: 16, upperBound: 18))
        XCTAssertNil(AgeBracket(lowerBound: 17, upperBound: nil))
        XCTAssertNil(AgeBracket(lowerBound: -1, upperBound: 12))
        XCTAssertNil(AgeBracket(lowerBound: 18, upperBound: 16))
    }

    @MainActor
    private final class Provider: AgeRangeProviding {
        enum Failure: Error { case eligibility, requirements, notAvailable }
        var failure: Failure?
        var eligible = true
        var required = true
        var response = DeclaredAgeResponse.sharing(bracket: .ages16To17, source: .guardianDeclared, parentalControls: 5)
        var requirementsChecks = 0
        var requests = 0
        var duringRequest: (() async -> Void)?

        var isEligibleForAgeFeatures: Bool {
            get async throws {
                if failure == .eligibility { throw Failure.eligibility }
                return eligible
            }
        }

        var isAgeRangeRequired: Bool {
            get async throws {
                requirementsChecks += 1
                if failure == .requirements { throw Failure.requirements }
                return required
            }
        }

        func requestAgeRange() async throws -> DeclaredAgeResponse {
            requests += 1
            if failure == .notAvailable { throw Failure.notAvailable }
            await duringRequest?()
            return response
        }
    }

    private func freshDefaults() throws -> UserDefaults {
        let name = "rydar.age.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    @MainActor
    func testFirstLaunchPersistsMetadataAcrossRelaunchAndAllowsRefresh() async throws {
        let defaults = try freshDefaults()
        let provider = Provider()
        let first = await DeclaredAgeCheck(defaults: defaults).check(using: provider)
        XCTAssertEqual(first, provider.response)
        let nextLaunch = DeclaredAgeCheck(defaults: defaults)
        provider.response = .sharing(bracket: .adult18Plus, source: nil, parentalControls: 0)
        let cached = await nextLaunch.check(using: provider)
        XCTAssertEqual(cached, first)
        XCTAssertEqual(provider.requests, 1)
        let refreshed = await nextLaunch.check(using: provider, refresh: true)
        XCTAssertEqual(refreshed, provider.response)
        let persisted = await DeclaredAgeCheck(defaults: defaults).check(using: provider)
        XCTAssertEqual(persisted, refreshed)
        XCTAssertEqual(provider.requests, 2)
    }

    @MainActor
    func testDeclineReplacesPreviouslySharedDataAndIsRemembered() async throws {
        let defaults = try freshDefaults()
        let check = DeclaredAgeCheck(defaults: defaults)
        let provider = Provider()
        await check.check(using: provider)
        provider.response = .declinedSharing
        let declined = await check.check(using: provider, refresh: true)
        XCTAssertEqual(declined, .declinedSharing)
        let cached = await DeclaredAgeCheck(defaults: defaults).check(using: provider)
        XCTAssertEqual(cached, .declinedSharing)
        XCTAssertEqual(provider.requests, 2)
    }

    @MainActor
    func testPeriodicRefreshUsesSystemAnswerWithoutAgingTheUserLocally() async throws {
        let check = DeclaredAgeCheck(defaults: try freshDefaults())
        let provider = Provider()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let first = await check.check(using: provider, now: start)
        let day: TimeInterval = 86_400
        await check.check(using: provider, now: start.addingTimeInterval(29 * day))
        XCTAssertEqual(provider.requests, 1)
        let next = await check.check(using: provider, now: start.addingTimeInterval(30 * day))
        XCTAssertEqual(provider.requests, 2)
        XCTAssertEqual(next, first)
    }

    @MainActor
    func testEligibilityAndRegulatoryRequirementsCanChange() async throws {
        let check = DeclaredAgeCheck(defaults: try freshDefaults())
        let provider = Provider()
        provider.eligible = false
        let ineligible = await check.check(using: provider)
        XCTAssertNil(ineligible)
        XCTAssertEqual(provider.requirementsChecks, 0)
        provider.eligible = true
        provider.required = false
        let optional = await check.check(using: provider)
        XCTAssertNil(optional)
        XCTAssertEqual(provider.requests, 0)
        provider.required = true
        await check.check(using: provider)
        provider.eligible = false
        let noLongerEligible = await check.check(using: provider)
        XCTAssertNil(noLongerEligible)
        provider.eligible = true
        await check.check(using: provider)
        XCTAssertEqual(provider.requests, 2)
    }

    @MainActor
    func testOlderSystemOrSimulatorWithoutProviderCanLaterUpgrade() async throws {
        let check = DeclaredAgeCheck(defaults: try freshDefaults())
        let unsupported = await check.check(using: nil)
        XCTAssertNil(unsupported)
        let provider = Provider()
        let upgraded = await check.check(using: provider)
        XCTAssertEqual(upgraded, provider.response)
        XCTAssertEqual(provider.requests, 1)
    }

    @MainActor
    func testFailuresNeverResolveOrPreventLaterRetry() async throws {
        let check = DeclaredAgeCheck(defaults: try freshDefaults())
        let provider = Provider()
        for failure in [Provider.Failure.eligibility, .requirements, .notAvailable] {
            provider.failure = failure
            let result = await check.check(using: provider)
            XCTAssertNil(result)
        }
        XCTAssertEqual(provider.requests, 1)
        provider.failure = nil
        let retried = await check.check(using: provider)
        XCTAssertEqual(retried, provider.response)
        XCTAssertEqual(provider.requests, 2)
    }

    @MainActor
    func testSecondSceneCannotStartAnotherRequest() async throws {
        let check = DeclaredAgeCheck(defaults: try freshDefaults())
        let provider = Provider()
        let otherScene = Provider()
        provider.duringRequest = { _ = await check.check(using: otherScene) }
        await check.check(using: provider)
        XCTAssertEqual(provider.requests, 1)
        XCTAssertEqual(otherScene.requests, 0)
    }

    @MainActor
    func testResetErasesStoredDataAndDiscardsAnOutstandingResponse() async throws {
        let defaults = try freshDefaults()
        let check = DeclaredAgeCheck(defaults: defaults)
        let provider = Provider()
        await check.check(using: provider)
        provider.duringRequest = { check.reset() }
        let discarded = await check.check(using: provider, refresh: true)
        XCTAssertNil(discarded)
        provider.duringRequest = nil
        provider.response = .declinedSharing
        let next = await DeclaredAgeCheck(defaults: defaults).check(using: provider)
        XCTAssertEqual(next, .declinedSharing)
        XCTAssertEqual(provider.requests, 3)
    }
}
