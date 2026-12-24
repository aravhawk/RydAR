import XCTest
@testable import RydAR

/// The in-app Privacy screen and the teen screen make promises. These tests pin the words the
/// promises depend on, and pin the data they describe to code that exists.
final class PrivacyCopyTests: XCTestCase {
    func testPrivacyScreenSaysWhatDeletionDoesAndDoesNot() {
        XCTAssertTrue(PrivacyCopy.resetRemoves.contains("Reset all data deletes"))
        XCTAssertTrue(PrivacyCopy.resetRemoves.contains("signs shared passes"))
        XCTAssertTrue(PrivacyCopy.resetRemoves.contains("road reports"))
        XCTAssertTrue(PrivacyCopy.resetRemoves.contains("teen lock"))
        XCTAssertTrue(PrivacyCopy.alreadyShared.contains("cannot delete them one by one"))
        XCTAssertTrue(PrivacyCopy.alreadyShared.contains("prevents new uploads"))
        XCTAssertTrue(PrivacyCopy.alreadyShared.contains("request already started may finish"))
        XCTAssertTrue(PrivacyCopy.resetRemoves.contains("pauses curve sharing until cleanup succeeds"))
        XCTAssertTrue(PrivacyCopy.serverKeys.contains("180 days"))
        XCTAssertTrue(PrivacyCopy.supportEmail.contains("your email address and message are visible"))
        XCTAssertTrue(PrivacyCopy.supportEmail.contains("cannot recall an email you sent"))
        XCTAssertTrue(PrivacyCopy.teenTrips.contains("never shared"))
        XCTAssertTrue(PrivacyCopy.placeLookup.contains("ask Apple"))
        XCTAssertTrue(PrivacyCopy.placeLookup.contains("your current position"))
        XCTAssertTrue(PrivacyCopy.placeLookup.contains("does not do this in Teen driver mode, while paused, or in the background"))
        XCTAssertTrue(PrivacyCopy.whatSharingSends.contains("No name, no route, no GPS points"))
        XCTAssertTrue(PrivacyCopy.whatSharingSends.contains("Only after you tap Share on the Help map curves step"))
        XCTAssertFalse(PrivacyCopy.whatSharingSends.contains("Only if you turn on"))
    }

    func testTeenScreenMakesNoSurveillancePromiseItCannotKeep() {
        XCTAssertTrue(TeenCopy.neverDoes.contains("does not track where anyone drives"))
        XCTAssertTrue(TeenCopy.neverDoes.contains("live location"))
        XCTAssertTrue(TeenCopy.neverDoes.contains("does not upload teen trips"))
        XCTAssertTrue(TeenCopy.lockLimits.contains("speed bump"))
        XCTAssertTrue(TeenCopy.lockLimits.contains("Screen Time"))
        XCTAssertTrue(TeenCopy.lockConsent.contains("stay on this iPhone"))
    }

    func testLockMessagesTellTheTruthAboutTries() {
        XCTAssertNil(TeenLockMessages.problem(.accepted))
        XCTAssertEqual(TeenLockMessages.problem(.wrong(attemptsLeft: 1)), "Wrong passcode. 1 try left.")
        XCTAssertEqual(TeenLockMessages.problem(.wrong(attemptsLeft: 3)), "Wrong passcode. 3 tries left.")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(TeenLockMessages.problem(.lockedOut(until: now.addingTimeInterval(61)), now: now), "Too many wrong tries. Try again in 2 minutes.")
        XCTAssertEqual(TeenLockMessages.problem(.lockedOut(until: now.addingTimeInterval(5)), now: now), "Too many wrong tries. Try again in 1 minute.")
    }

    func testConsentAndLockKeysAreSeparateFromEachOther() {
        let keys = [UploadConsent.optInKey, UploadConsent.versionKey, UploadConsent.reconsentPendingKey,
                    UploadConsent.firstAskPendingKey, TeenLock.enabledKey, TeenLock.hashKey, TeenLock.saltKey, TeenLock.failuresKey, TeenLock.lockedUntilKey]
        XCTAssertEqual(Set(keys).count, keys.count)
    }
}
