import Foundation

/// Who may share what. Sharing anonymous curve data starts off, begins only when the person taps
/// Share on the Help map curves step, and never applies to teen trips: a trip in teen driver mode
/// keeps everything on this iPhone whatever the switch says.
enum UploadConsent {
    static let optInKey = "rydar.uploadOptIn"
    static let versionKey = "rydar.uploadConsentVersion"
    static let reconsentPendingKey = "rydar.uploadReconsentPending"
    /// Set when a new install finishes setup, cleared by either answer to the Help map curves step.
    static let firstAskPendingKey = "rydar.uploadFirstAskPending"
    /// 2: sharing starts off, and teen trips never share. Earlier builds started with sharing on.
    static let currentVersion = 2

    /// The one rule every upload path checks. A teen trip is never uploaded, and no other
    /// setting can change that.
    static func mayUpload(mode: DriverMode?, optIn: Bool) -> Bool {
        guard mode != .under18 else { return false }
        return optIn
    }

    /// Runs once at launch, before any trip or retry can send anything. Installs from before
    /// version 2 had sharing on without a clear choice. Those are treated as off until the person
    /// answers a one-time prompt. A new install has nothing to migrate and nothing to ask.
    @discardableResult
    static func migrate(_ defaults: UserDefaults = .standard) -> Bool {
        guard defaults.integer(forKey: versionKey) < currentVersion else { return false }
        let hadSharingOn = defaults.bool(forKey: optInKey)
        if hadSharingOn {
            defaults.set(false, forKey: optInKey)
            defaults.set(true, forKey: reconsentPendingKey)
        }
        defaults.set(currentVersion, forKey: versionKey)
        return hadSharingOn
    }

    static func needsReconsent(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: reconsentPendingKey)
    }

    /// Which Help map curves screen to show. A new install gets it once, right after setup. An
    /// upgraded v1 install gets it once in place of the old alert. Both look the same. While the
    /// teen lock is on, nobody is asked: the step stays unshown and sharing stays off.
    enum Ask: Equatable { case firstRun, reconsent }

    static func pendingAsk(onboarded: Bool, firstAskPending: Bool, reconsentPending: Bool, teenLockOn: Bool) -> Ask? {
        guard onboarded, !teenLockOn else { return nil }
        if firstAskPending { return .firstRun }
        if reconsentPending { return .reconsent }
        return nil
    }

    /// Marks setup as finished with the Help map curves step still to come. Nothing is shared yet.
    static func beginFirstAsk(_ defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: firstAskPendingKey)
    }

    /// Records the answer to the Help map curves step. Either answer ends it. Only Share turns
    /// sharing on.
    static func answer(share: Bool, _ defaults: UserDefaults = .standard) {
        defaults.set(share, forKey: optInKey)
        defaults.set(false, forKey: firstAskPendingKey)
        defaults.set(false, forKey: reconsentPendingKey)
    }

    /// Records the answer to the one-time prompt. Either answer ends the prompt.
    static func answerReconsent(share: Bool, _ defaults: UserDefaults = .standard) {
        answer(share: share, defaults)
    }
}
