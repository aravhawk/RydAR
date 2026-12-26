import XCTest
@testable import RydAR

/// The abstain output of the second dash model, and the rule it must keep: a camera reading can only make the app
/// more cautious. Unsure never reads as paved, never lowers a warning, and never silences one.
final class DashAbstainTests: XCTestCase {
    private struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private func probabilities(_ classes: Int, _ generator: inout SeededGenerator) -> [Float] {
        let sharpness = Float.random(in: 0.5...4, using: &generator)
        let raw = (0..<classes).map { _ in pow(Float.random(in: 0.001...1, using: &generator), sharpness) }
        let total = raw.reduce(0, +)
        return raw.map { $0 / total }
    }

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removeObject(forKey: DashModelPreference.key)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: DashModelPreference.key)
        super.tearDown()
    }

    func testTheFlagIsOnByDefaultAndTheKeyIsStable() {
        XCTAssertEqual(DashModelPreference.key, "rydar.dashModelV2")
        XCTAssertTrue(DashModelPreference.isOn)
        XCTAssertEqual(DashModelPreference.abstain(), DashModelPreference.isBundled() ? .v2 : .off)
    }

    func testTurningTheFlagOffGoesBackToTheFirstModelWithoutAbstaining() {
        UserDefaults.standard.set(false, forKey: DashModelPreference.key)
        XCTAssertFalse(DashModelPreference.isOn)
        XCTAssertEqual(DashModelPreference.abstain(), .off)
        if DashModelChoice.bundled == .best {
            XCTAssertNoThrow(try DashCamera.loadBundled(useV2: false))
        }
    }

    func testTheBundledModelLoadsWhenItIsInThePackage() throws {
        guard DashModelPreference.isBundled() else { return }
        XCTAssertNoThrow(try DashCamera.loadBundled(useV2: true))
    }

    func testCreditsNameRSCDOnlyForTheModelTrainedOnIt() {
        let best = DashCredits.entries(for: .best).map(\.id)
        let cleared = DashCredits.entries(for: .clearedOnly).map(\.id)
        XCTAssertTrue(best.contains("rscd"))
        XCTAssertFalse(cleared.contains("rscd"))
        XCTAssertEqual(Set(best).subtracting(["rscd", DashModelChoice.best.backbone.id]), Set(cleared).subtracting([DashModelChoice.clearedOnly.backbone.id]))
        XCTAssertTrue(DashCredits.entries(for: .best).first { $0.id == "rscd" }!.terms.contains("10.1109/TITS.2023.3264588"))
        XCTAssertEqual(DashModelChoice.bundled.trainedOnRSCD, DashCredits.entries().contains { $0.id == "rscd" })
    }

    func testMalformedModelOutputsAbstainAndAgeOutPreviousVotes() {
        var windows = DashWindows(abstain: .v2)
        let dry: [Float] = [0.95, 0.02, 0.01, 0.01, 0.01]
        for _ in 0..<6 { _ = windows.friction.observe(dry) }
        XCTAssertEqual(windows.friction.accepted()?.label, DashHead.frictionDry)
        for _ in 0..<6 {
            _ = windows.observe(material: [.nan, 0.1, 0], friction: [], uneven: [0, 0, .infinity])
        }
        XCTAssertNil(windows.material.accepted())
        XCTAssertNil(windows.friction.accepted())
        XCTAssertNil(windows.uneven.accepted())
        for head in [windows.material, windows.friction, windows.uneven] {
            XCTAssertEqual(head.votes.map(\.label), Array(repeating: DashHead.unsure, count: 6))
        }
        for _ in 0..<6 { _ = windows.material.observe([0.98, -0.1, 0.12]) }
        XCTAssertNil(windows.material.accepted())
        for _ in 0..<6 { _ = windows.material.observe([0, 1.1, 0]) }
        XCTAssertNil(windows.material.accepted())
        for _ in 0..<6 { _ = windows.friction.observe(dry) }
        XCTAssertEqual(windows.friction.accepted()?.label, DashHead.frictionDry)
    }

    func testFramesBelowTheThresholdCastNoVote() {
        var friction = DashConsensus(abstainBelow: 0.55)
        let unsure: [Float] = [0.3, 0.3, 0.2, 0.1, 0.1]
        var accepted: DashVote?
        for _ in 0..<6 {
            accepted = friction.observe(unsure)
        }
        XCTAssertNil(accepted)
        XCTAssertEqual(friction.votes.map(\.label), Array(repeating: DashHead.unsure, count: 6))

        var material = DashWindows(abstain: .v2).material
        for _ in 0..<12 {
            accepted = material.observe([0.4, 0.35, 0.25])
        }
        XCTAssertNil(accepted)
    }

    func testUnsureFramesCannotReleaseAHeldUnpavedReading() {
        var material = DashWindows(abstain: .v2).material
        var accepted: DashVote?
        for _ in 0..<6 {
            accepted = material.observe([0.03, 0.95, 0.02])
        }
        XCTAssertEqual(accepted?.label, DashHead.materialUnpaved)
        for _ in 0..<12 {
            accepted = material.observe([0.4, 0.35, 0.25])
        }
        XCTAssertEqual(accepted?.label, DashHead.materialUnpaved)
    }

    func testAnUnsureMaterialReadingIsCantTellAndKeepsTheFileLabel() {
        XCTAssertEqual(cameraLabel(for: DashHead.unsure), .cantTell)
        for base in [RoadSurface.paved, .unpaved] {
            let camera = CameraEvidence(label: .cantTell, confidence: 1, age: 0, onMatchedRoadROI: true, persistent: true)
            let fused = fuseSurface(fileLabel: base, camera: camera, threshold: DriveRules.materialConfidence)
            XCTAssertEqual(fused.0, base)
            XCTAssertEqual(fused.1, .unconfirmed)
        }
    }

    func testFusionNeverMakesTheSurfaceMorePermissiveThanTheFile() {
        var generator = SeededGenerator(state: 17)
        let labels: [CameraLabel] = [.paved, .unpaved, .cantTell]
        let files: [RoadSurface?] = [.paved, .unpaved, nil]
        for _ in 0..<5_000 {
            let file = files[Int.random(in: 0..<files.count, using: &generator)]
            let camera: CameraEvidence? = Bool.random(using: &generator) ? nil : CameraEvidence(
                label: labels[Int.random(in: 0..<labels.count, using: &generator)],
                confidence: Double.random(in: 0...1, using: &generator),
                age: Double.random(in: 0...3, using: &generator),
                onMatchedRoadROI: Bool.random(using: &generator),
                persistent: Bool.random(using: &generator)
            )
            let base = file ?? .unpaved
            let fused = fuseSurface(fileLabel: file, camera: camera, threshold: DriveRules.materialConfidence)
            if base == .unpaved {
                XCTAssertEqual(fused.0, .unpaved)
            }
            if fused.0 == .paved {
                XCTAssertEqual(base, .paved)
            }
            if camera == nil || camera?.label == .cantTell {
                XCTAssertEqual(fused.0, base)
                XCTAssertEqual(fused.1, .unconfirmed)
            }
        }
    }

    func testAbstainNeverShortensTheLookAheadOrSilencesAWarning() {
        var generator = SeededGenerator(state: 29)
        for abstain in [DashAbstain.off, .v2] {
            for _ in 0..<1_500 {
                var windows = DashWindows(abstain: abstain)
                var votes: (DashVote?, DashVote?, DashVote?) = (nil, nil, nil)
                for _ in 0..<Int.random(in: 1...30, using: &generator) {
                    votes = windows.observe(
                        material: probabilities(3, &generator),
                        friction: probabilities(5, &generator),
                        uneven: probabilities(4, &generator)
                    )
                }
                let file: RoadSurface? = Bool.random(using: &generator) ? .paved : (Bool.random(using: &generator) ? .unpaved : nil)
                let caution = visionCaution(material: votes.0, friction: votes.1, uneven: votes.2, fileSurface: file)
                let speed = Double.random(in: 5...40, using: &generator)
                let withCamera = lookAheadMeters(speedMps: speed, memory: ApproachMemory(latePasses: 0, earlyPasses: 0), vision: caution, surface: file ?? .unpaved)
                let quiet = lookAheadMeters(speedMps: speed, memory: ApproachMemory(latePasses: 0, earlyPasses: 0), vision: .quiet, surface: file ?? .unpaved)
                XCTAssertGreaterThanOrEqual(withCamera, quiet)
                XCTAssertLessThanOrEqual(withCamera, 450)
                for vote in [votes.0, votes.1, votes.2] {
                    XCTAssertNotEqual(vote?.label, DashHead.unsure)
                }
            }
        }
    }

    func testAllUnsureStreamsGiveAQuietReadingOnEveryHead() {
        var windows = DashWindows(abstain: .v2)
        var votes: (DashVote?, DashVote?, DashVote?) = (nil, nil, nil)
        for _ in 0..<20 {
            votes = windows.observe(material: [0.4, 0.35, 0.25], friction: [0.3, 0.3, 0.2, 0.1, 0.1], uneven: [0.4, 0.3, 0.2, 0.1])
        }
        XCTAssertEqual(visionCaution(material: votes.0, friction: votes.1, uneven: votes.2, fileSurface: .paved), .quiet)
        XCTAssertNil(votes.0)
        XCTAssertNil(votes.1)
        XCTAssertNil(votes.2)
    }
}
