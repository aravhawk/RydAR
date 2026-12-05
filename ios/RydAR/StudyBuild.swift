import Foundation

/// Pilot study mode is a research feature, not a product feature. It can mute warnings, and the
/// protocol says nobody is enrolled before ethics review (docs/STUDY_PROTOCOL.md). So it is
/// compiled out of the app unless the build says otherwise: the Research section in Settings
/// is absent, no study trip session is ever created, and nothing can mute a warning.
///
/// A study build adds the Swift flag STUDY_ENABLED, for example
/// `xcodebuild ... OTHER_SWIFT_FLAGS='-DSTUDY_ENABLED'`. No project setting, scheme or signing
/// setting changes: a default Debug or Release build never has it.
enum StudyBuild {
    static let isAvailable: Bool = {
        #if STUDY_ENABLED
        return true
        #else
        return false
        #endif
    }()
}
