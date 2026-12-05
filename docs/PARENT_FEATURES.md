# Parent features for Teen driver mode

Gap H1 in issue #17. The rule behind every choice here: **a parent feature must not turn RydAR into a tracking tool.** Teen driver mode exists to give a new driver spoken curve warnings without a screen. Anything a parent can see about where a teen drove, live or after the fact, is out of scope and stays out.

## What it does

| Feature | Where | What it does | Where the data lives |
|---|---|---|---|
| Parent lock (optional) | Settings, Teen driver and parents | A parent sets a 4 to 6 digit passcode. With it on, the start-of-trip choice offers only Teen driver. Driver, turning the lock off, and Reset all data each need the passcode (Driver for that one trip only). | A random salt and a salted SHA-256 of the passcode, in this iPhone's UserDefaults, plus a failed-try count. Nothing else. |
| Weekly summary (teen shares) | Settings, Teen driver and parents | Shows the teen their own last seven days of teen-mode trips: number of trips, curves passed, curves taken over the suggested speed. A Share button opens the iOS share sheet. | Computed on demand from the trip log on this iPhone. Not stored separately, not sent anywhere. |
| Teen trips never upload | Trip engine | A trip in Teen driver mode is never queued for upload, whatever the sharing switch says (`UploadConsent.mayUpload`, `driveGate`, and a second check where passes are queued and flushed in `LiveTrip`). | n/a |

## What it deliberately does not do

- No location history, no trip list, no map, no live tracking, no geofence, no speed alert sent to anyone.
- No parent account, no pairing between phones, no server, no remote visibility. The app has no parent role at all; the passcode is a local secret on one phone.
- No score, no ranking, no "unsafe driving" label. The weekly summary is three counts with no places, roads, curve ids, or times of day.
- Nothing is shared automatically. The summary leaves the phone only if the teen taps Share and picks a destination.

## Safety rule check

The lock only narrows the choice of modes, and Teen driver is always one of them, so a trip can always start (property-tested with seeded random inputs in `TeenLockTests`). Teen driver mode speaks every warning a Driver trip without the camera speaks (same engine, same advisory speed). When the optional personalization setting is on, teen trips also get two extra seconds of lead and a 5% lower suggested speed (`Personalization.swift`). So locking a phone to Teen mode never removes or delays a warning and never raises a suggested speed. The one difference from Driver mode is the optional camera check, which can only make warnings earlier; it is not available in Teen driver mode. That is how Teen mode already worked before this change, but a parent who locks the phone gives up that extra caution, and the doc says so rather than hiding it.

## Honest limits

- **It is a speed bump, not a lock-box.** A teen who deletes and reinstalls the app removes the lock. Parents who need more can use Screen Time to stop app deletion; that is an iOS setting outside RydAR, and I have not tested it against this app on a device.
- A forgotten passcode has no recovery path by design (no account to recover through). The fix is to delete and reinstall, which erases RydAR's data on that iPhone.
- After five wrong tries the passcode locks for a minute, doubling per further miss up to an hour. The count and the lock-until time survive relaunch, but a teen with unlimited time can still go slowly through 4-digit codes. Use six digits if that matters.
- The lock needs the passcode for Reset all data so a teen cannot wipe it from Settings. It does not stop the teen from turning off Location in iOS Settings, which would stop warnings; that is an iOS permission RydAR cannot (and should not) override.
- Not verified on a device: the sheets and keyboard behavior were written to SwiftUI conventions and exercised only through unit tests of the logic on the CI simulator. There is no UI test target in this project (see docs/privacy/teen-and-release.md).

## What is and is not collected

| | Collected | Where |
|---|---|---|
| Passcode hash, salt, failed-try count | yes | this iPhone only |
| Teen trips, passes (curve id, speed, hour) | yes, as for any trip | this iPhone only, never uploaded |
| Weekly summary | built on demand | not stored |
| Parent identity, parent contact, a link between phones | no | n/a |
| Location trail, trip times, routes | no (the app never stores a trail; passes name a curve, not a place on a route) | n/a |

## Consent copy

The in-app text is `TeenCopy` in `ios/RydAR/TeenModeScreen.swift` and is pinned by `PrivacyCopyTests`. The parent reads it before the passcode field appears.
