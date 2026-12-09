import Foundation

/// US state names by Census state FIPS code. The bundled national curve file labels each county group with its
/// county FIPS (state code first), so the Map's place menu can group counties under their state without any new data.
enum StateDirectory {
    static let namesByFIPS: [String: String] = [
        "01": "Alabama", "02": "Alaska", "04": "Arizona", "05": "Arkansas", "06": "California",
        "08": "Colorado", "09": "Connecticut", "10": "Delaware", "11": "District of Columbia", "12": "Florida",
        "13": "Georgia", "15": "Hawaii", "16": "Idaho", "17": "Illinois", "18": "Indiana",
        "19": "Iowa", "20": "Kansas", "21": "Kentucky", "22": "Louisiana", "23": "Maine",
        "24": "Maryland", "25": "Massachusetts", "26": "Michigan", "27": "Minnesota", "28": "Mississippi",
        "29": "Missouri", "30": "Montana", "31": "Nebraska", "32": "Nevada", "33": "New Hampshire",
        "34": "New Jersey", "35": "New Mexico", "36": "New York", "37": "North Carolina", "38": "North Dakota",
        "39": "Ohio", "40": "Oklahoma", "41": "Oregon", "42": "Pennsylvania", "44": "Rhode Island",
        "45": "South Carolina", "46": "South Dakota", "47": "Tennessee", "48": "Texas", "49": "Utah",
        "50": "Vermont", "51": "Virginia", "53": "Washington", "54": "West Virginia", "55": "Wisconsin",
        "56": "Wyoming",
    ]

    /// The state of a five-digit county FIPS such as "48453". Nil for any other prefix, such as the legacy store's
    /// three-digit county codes.
    static func name(countyFIPS: String) -> String? {
        guard countyFIPS.count == 5, countyFIPS.allSatisfy(\.isNumber) else { return nil }
        return namesByFIPS[String(countyFIPS.prefix(2))]
    }

    /// The state the original bundled curve store covers; its county codes are three digits and carry no state.
    static let legacyBundledState = namesByFIPS["05"]!
}

/// The Map's place menu: counties grouped under their state when the store knows it, in alphabetical order with no state first.
enum CountyPicker {
    struct StateGroup: Equatable, Identifiable {
        var state: String
        var counties: [CurveCounty]
        var id: String { state }
    }

    struct Layout: Equatable {
        var ungrouped: [CurveCounty]
        var states: [StateGroup]
    }

    static func layout(_ counties: [CurveCounty]) -> Layout {
        let byName: (CurveCounty, CurveCounty) -> Bool = { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let ungrouped = counties.filter { $0.state == nil }.sorted(by: byName)
        var grouped: [String: [CurveCounty]] = [:]
        for county in counties {
            if let state = county.state { grouped[state, default: []].append(county) }
        }
        let states = grouped
            .map { StateGroup(state: $0.key, counties: $0.value.sorted(by: byName)) }
            .sorted { $0.state.localizedStandardCompare($1.state) == .orderedAscending }
        return Layout(ungrouped: ungrouped, states: states)
    }
}
