import Foundation
enum DriveLiveActivity { static func begin(speaks: Bool) {}; static func end() {} }
protocol PromptPlaying: AnyObject {
    func speakWarning(_ line: String) throws
    func playCurveTap()
    func holdForTrip()
    func prepareHaptics()
    func releaseAfterTrip()
}
extension PromptPlaying {
    func playCurveTap() {}
    func holdForTrip() {}
    func prepareHaptics() {}
    func releaseAfterTrip() {}
}
final class SpeechPrompt: PromptPlaying { func speakWarning(_ line: String) throws {} }
struct TripScreenDebrief { init() {} }
enum LiveTripDebrief { static func make(tripID: String, log: PassLog, curves: SQLiteCurveStore) throws -> TripScreenDebrief { TripScreenDebrief() } }
