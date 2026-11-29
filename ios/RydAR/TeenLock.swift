import CryptoKit
import Foundation

/// An optional parent passcode that keeps this phone on Teen driver mode. Everything here is on
/// this iPhone: no account, no location, no trip history, no remote view, nothing sent anywhere.
///
/// It is a speed bump, not a security boundary. A teen who deletes the app removes the lock; the
/// Screen Time restriction on deleting apps is the parent's tool for that, and docs/PARENT_FEATURES.md
/// says so. The lock only narrows which modes a trip can start in, and Teen driver is always
/// one of them. Teen driver mode speaks every warning a Driver trip without the camera speaks, so
/// the lock never removes or delays a warning.
struct TeenLock {
    static let enabledKey = "rydar.teenLock.enabled"
    static let saltKey = "rydar.teenLock.salt"
    static let hashKey = "rydar.teenLock.hash"
    static let failuresKey = "rydar.teenLock.failures"
    static let lockedUntilKey = "rydar.teenLock.lockedUntil"
    static let freeAttempts = 5
    static let digits = 4...6

    var defaults: UserDefaults = .standard

    enum Verification: Equatable {
        case accepted
        case wrong(attemptsLeft: Int)
        case lockedOut(until: Date)
    }

    enum SetupError: Error, Equatable {
        case badPasscode
    }

    var isOn: Bool { defaults.bool(forKey: Self.enabledKey) && defaults.string(forKey: Self.hashKey) != nil }

    /// The driver modes a trip can start in. Teen driver is always there, so a trip can always start.
    /// With the lock on, Driver needs the parent passcode for that one trip.
    static func availableModes(lockOn: Bool, unlockedForThisTrip: Bool) -> [DriverMode] {
        if lockOn && !unlockedForThisTrip { return [.under18] }
        return [.adult, .under18]
    }

    func availableModes(unlockedForThisTrip: Bool) -> [DriverMode] {
        Self.availableModes(lockOn: isOn, unlockedForThisTrip: unlockedForThisTrip)
    }

    static func isValidPasscode(_ code: String) -> Bool {
        digits.contains(code.count) && code.allSatisfy { $0.isASCII && $0.isNumber }
    }

    func setPasscode(_ code: String) throws {
        guard Self.isValidPasscode(code) else { throw SetupError.badPasscode }
        var saltBytes = [UInt8](repeating: 0, count: 16)
        for index in saltBytes.indices { saltBytes[index] = UInt8.random(in: 0...255) }
        let salt = Data(saltBytes).base64EncodedString()
        defaults.set(salt, forKey: Self.saltKey)
        defaults.set(Self.hash(code, salt: salt), forKey: Self.hashKey)
        defaults.set(0, forKey: Self.failuresKey)
        defaults.removeObject(forKey: Self.lockedUntilKey)
        defaults.set(true, forKey: Self.enabledKey)
    }

    func verify(_ code: String, now: Date = Date()) -> Verification {
        if let until = defaults.object(forKey: Self.lockedUntilKey) as? Date, until > now {
            return .lockedOut(until: until)
        }
        guard let salt = defaults.string(forKey: Self.saltKey), let stored = defaults.string(forKey: Self.hashKey) else {
            return .wrong(attemptsLeft: 0)
        }
        if Self.hash(code, salt: salt) == stored {
            defaults.set(0, forKey: Self.failuresKey)
            defaults.removeObject(forKey: Self.lockedUntilKey)
            return .accepted
        }
        let failures = defaults.integer(forKey: Self.failuresKey) + 1
        defaults.set(failures, forKey: Self.failuresKey)
        guard failures >= Self.freeAttempts else { return .wrong(attemptsLeft: Self.freeAttempts - failures) }
        let wait = min(3_600.0, 60.0 * pow(2.0, Double(failures - Self.freeAttempts)))
        let until = now.addingTimeInterval(wait)
        defaults.set(until, forKey: Self.lockedUntilKey)
        return .lockedOut(until: until)
    }

    /// Turns the lock off. Callers verify the passcode first.
    func clear() {
        for key in [Self.enabledKey, Self.saltKey, Self.hashKey, Self.failuresKey, Self.lockedUntilKey] {
            defaults.removeObject(forKey: key)
        }
    }

    private static func hash(_ code: String, salt: String) -> String {
        let digest = SHA256.hash(data: Data((salt + ":" + code).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// What a teen can choose to share about their own week. Counts only: no places, no roads, no
/// times of day, no curve ids. It is built from trips on this iPhone and leaves only if the teen
/// taps Share.
struct TeenWeekSummary: Equatable {
    var from: Date
    var to: Date
    var trips: Int
    var curvesPassed: Int
    var overSuggestedSpeed: Int

    func text(locale: Locale = .current) -> String {
        let format = DateFormatter()
        format.locale = locale
        format.dateStyle = .medium
        format.timeStyle = .none
        var lines = [
            "My RydAR teen driving week, \(format.string(from: from)) to \(format.string(from: to))",
            "Trips: \(trips)",
            "Curves passed: \(curvesPassed)",
            "Curves taken over the suggested speed: \(overSuggestedSpeed)",
        ]
        if trips == 0 { lines.append("No teen-mode trips this week.") }
        lines.append("")
        lines.append("This summary has no places, roads, routes, or times. I chose to share it.")
        return lines.joined(separator: "\n")
    }
}
