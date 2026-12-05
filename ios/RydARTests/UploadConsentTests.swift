import XCTest
@testable import RydAR

final class UploadConsentTests: XCTestCase {
    private struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &+ 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private func freshDefaults() throws -> UserDefaults {
        let name = "rydar.consent.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testTeenTripsNeverUploadWhateverTheSwitchSays() {
        XCTAssertFalse(UploadConsent.mayUpload(mode: .under18, optIn: true))
        XCTAssertFalse(UploadConsent.mayUpload(mode: .under18, optIn: false))
        XCTAssertTrue(UploadConsent.mayUpload(mode: .adult, optIn: true))
        XCTAssertFalse(UploadConsent.mayUpload(mode: .adult, optIn: false))
        XCTAssertFalse(UploadConsent.mayUpload(mode: nil, optIn: false))
    }

    func testGateNeverAllowsTeenUploadForSeededRandomInputs() {
        var rng = SplitMix(state: 20_270_103)
        let modes: [DriverMode?] = [nil, .adult, .under18]
        for _ in 0..<2_000 {
            let mode = modes[Int.random(in: 0..<modes.count, using: &rng)]
            let optIn = Bool.random(using: &rng)
            let dash = Bool.random(using: &rng)
            let speed = Double.random(in: 0...45, using: &rng)
            let gate = driveGate(mode: mode, speedMps: speed, dashEnabled: dash, uploadOptIn: optIn)
            if mode == .under18 { XCTAssertFalse(gate.allowsUpload) }
            if !optIn { XCTAssertFalse(gate.allowsUpload) }
            XCTAssertEqual(gate.allowsUpload, mode == .adult && optIn)
        }
    }

    func testAnOldInstallWithSharingOnIsTurnedOffAndAskedOnce() throws {
        let defaults = try freshDefaults()
        defaults.set(true, forKey: UploadConsent.optInKey)
        XCTAssertTrue(UploadConsent.migrate(defaults))
        XCTAssertFalse(defaults.bool(forKey: UploadConsent.optInKey), "treated as off until the person chooses")
        XCTAssertTrue(UploadConsent.needsReconsent(defaults))
        XCTAssertFalse(UploadConsent.migrate(defaults), "the migration runs once")
        XCTAssertTrue(UploadConsent.needsReconsent(defaults))
        UploadConsent.answerReconsent(share: true, defaults)
        XCTAssertTrue(defaults.bool(forKey: UploadConsent.optInKey))
        XCTAssertFalse(UploadConsent.needsReconsent(defaults))
        XCTAssertFalse(UploadConsent.migrate(defaults))
        XCTAssertTrue(defaults.bool(forKey: UploadConsent.optInKey), "a later launch keeps the answer")
    }

    func testDecliningTheOneTimePromptKeepsSharingOff() throws {
        let defaults = try freshDefaults()
        defaults.set(true, forKey: UploadConsent.optInKey)
        UploadConsent.migrate(defaults)
        UploadConsent.answerReconsent(share: false, defaults)
        XCTAssertFalse(defaults.bool(forKey: UploadConsent.optInKey))
        XCTAssertFalse(UploadConsent.needsReconsent(defaults))
    }

    func testAnOldInstallThatHadSharingOffIsNotAsked() throws {
        let defaults = try freshDefaults()
        defaults.set(false, forKey: UploadConsent.optInKey)
        XCTAssertFalse(UploadConsent.migrate(defaults))
        XCTAssertFalse(UploadConsent.needsReconsent(defaults))
        XCTAssertFalse(defaults.bool(forKey: UploadConsent.optInKey))
    }

    func testANewInstallStartsOffAndIsNotAsked() throws {
        let defaults = try freshDefaults()
        XCTAssertFalse(UploadConsent.migrate(defaults))
        XCTAssertFalse(defaults.bool(forKey: UploadConsent.optInKey))
        XCTAssertFalse(UploadConsent.needsReconsent(defaults))
        XCTAssertEqual(defaults.integer(forKey: UploadConsent.versionKey), UploadConsent.currentVersion)
    }

    func testAMigratedInstallThatTurnsSharingOnIsNeverTurnedOffAgain() throws {
        let defaults = try freshDefaults()
        UploadConsent.migrate(defaults)
        defaults.set(true, forKey: UploadConsent.optInKey)
        UploadConsent.migrate(defaults)
        XCTAssertTrue(defaults.bool(forKey: UploadConsent.optInKey))
    }
}
