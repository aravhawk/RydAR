import Foundation

/// Who may share what. Sharing anonymous curve data is opt-in, starts off, and never applies to
/// teen trips: a trip in teen driver mode keeps everything on this iPhone whatever the switch says.
enum UploadConsent {
    static let optInKey = "rydar.uploadOptIn"
    static let versionKey = "rydar.uploadConsentVersion"
    static let reconsentPendingKey = "rydar.uploadReconsentPending"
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

    /// Records the answer to the one-time prompt. Either answer ends the prompt.
    static func answerReconsent(share: Bool, _ defaults: UserDefaults = .standard) {
        defaults.set(share, forKey: optInKey)
        defaults.set(false, forKey: reconsentPendingKey)
    }
}
