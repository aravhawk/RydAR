import Foundation

/// Which model is bundled as `RoadSurfaceV2.mlpackage`. This is a build-time choice, not a setting.
/// `tools/make_cleared_branch.sh` flips it to `.clearedOnly` on the backup branch and swaps the model file.
enum DashModelChoice: String, CaseIterable {
    /// The most accurate variant of the WS17 comparison. It was trained with RSCD, which its authors
    /// publish as CC BY-NC, so shipping it depends on their permission (asked 2026-11-29, no reply yet).
    case best
    /// Trained only on datasets whose publishers allow commercial reuse. No RSCD in training, pretraining, or distillation.
    case clearedOnly

    static let bundled: DashModelChoice = .best

    var trainedOnRSCD: Bool { self == .best }
}

struct DashCredit: Equatable, Identifiable {
    let id: String
    let name: String
    let terms: String
    let url: URL
}

/// Who made the data and weights behind the camera model. Settings > About > Camera model credits shows these.
/// RSCD appears only when the bundled model was trained on it.
enum DashCredits {
    static func entries(for choice: DashModelChoice = .bundled) -> [DashCredit] {
        var list: [DashCredit] = []
        if choice.trainedOnRSCD {
            list.append(DashCredit(
                id: "rscd",
                name: "Road Surface Classification Dataset (RSCD)",
                terms: "Zhao et al., IEEE Transactions on Intelligent Transportation Systems, 2023. doi 10.1109/TITS.2023.3264588.",
                url: URL(string: "https://doi.org/10.1109/TITS.2023.3264588")!
            ))
        }
        list += [
            DashCredit(id: "rtk", name: "Road Traversing Knowledge (RTK)", terms: "Universidade Federal de Santa Catarina. CC BY 4.0.", url: URL(string: "https://data.mendeley.com/datasets/hssswvmjwf")!),
            DashCredit(id: "rtkq", name: "RTK-Q: Road Traversing Knowledge for Quality Classification", terms: "Universidade Federal de Santa Catarina. CC BY 4.0.", url: URL(string: "https://data.mendeley.com/datasets/ffwgjdfn86")!),
            DashCredit(id: "seasons", name: "Unpaved and Paved Road Surface with Seasons", terms: "Bhutad and Patil. CC BY 4.0.", url: URL(string: "https://data.mendeley.com/datasets/tj2m7zz4rg")!),
            DashCredit(id: "loudoun", name: "Gravel Roads of Loudoun County, Virginia", terms: "Kroeker. MIT license.", url: URL(string: "https://www.kaggle.com/datasets/goldfinch/cycling-images")!),
            DashCredit(id: "weather", name: "Weather Adverse Road Defect", terms: "Pareja Prieto. Apache 2.0 license.", url: URL(string: "https://www.kaggle.com/datasets/lauraparejaprieto/weather-adverse-road-defect-semantic-segmentation")!),
        ]
        return list
    }
}
