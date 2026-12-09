
private final class StateDump {
    let handle: FileHandle
    var buffer = Data()

    init(_ url: URL) throws {
        _ = FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 0)
    }

    func append(_ line: String) throws {
        buffer.append(contentsOf: line.utf8)
        if buffer.count >= 256 * 1024 { try flush() }
    }

    func flush() throws {
        try handle.write(contentsOf: buffer)
        buffer.removeAll(keepingCapacity: true)
    }
}

extension RydUStore {
    func dump(to directory: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let fractions: [String] = (0..<100_000).map {
            var text = String($0)
            text = String(repeating: "0", count: 5 - text.count) + text
            while text.last == "0" { text.removeLast() }
            return text.isEmpty ? "" : "." + text
        }
        func coordinate(_ value: Int) -> String {
            let a = abs(value)
            return (value < 0 ? "-" : "") + String(a / 100_000) + fractions[a % 100_000]
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        var quoted: [String: String] = [:]
        func quote(_ value: String) throws -> String {
            if let hit = quoted[value] { return hit }
            let json = String(decoding: try encoder.encode(value), as: UTF8.self)
            quoted[value] = json
            return json
        }
        try encoder.encode(groups.map { GroupSummary(fips: $0.prefix, name: $0.county, curves: $0.count, bbox: [$0.minLon, $0.minLat, $0.maxLon, $0.maxLat]) })
            .write(to: directory.appendingPathComponent("groups.json"))
        var files: [String: StateDump] = [:]
        var count = 0
        for block in 0..<layout.blocks {
            for record in decoded(block).curves {
                let fips = groups[record.group].prefix
                precondition(fips.count == 5 && fips.allSatisfy(\.isNumber))
                precondition(record.x.count == record.y.count && record.x.count >= 2)
                let state = String(fips.prefix(2))
                let file: StateDump
                if let existing = files[state] {
                    file = existing
                } else {
                    file = try StateDump(directory.appendingPathComponent(state + ".ndjson"))
                    files[state] = file
                }
                let curve = makeCurve(record, includeCoordinates: false)
                precondition(curve.radiusFeet.isFinite && curve.radiusFeet > 0 && curve.qualityFlags.isEmpty)
                let county = try quote(curve.county)
                let road = try quote(curve.roadName)
                let surface = curve.surface.rawValue
                var coordinates = ""
                coordinates.reserveCapacity(record.x.count * 20)
                for i in record.x.indices {
                    if i > 0 { coordinates += "," }
                    coordinates += "[\(coordinate(record.x[i])),\(coordinate(record.y[i]))]"
                }
                let line = "{\"radius_exact\":\(curve.radiusFeet),\"marker\":[\(curve.longitude),\(curve.latitude)],\"feature\":{\"type\":\"Feature\",\"properties\":{\"id\":\"\(curve.id)\",\"county\":\(county),\"surface\":\"\(surface)\",\"road\":\(road),\"radius_ft\":\(Int(curve.radiusFeet.rounded())),\"deflection_deg\":\(record.deflection),\"flags\":\"\"},\"geometry\":{\"type\":\"LineString\",\"coordinates\":[\(coordinates)]}}}\n"
                try file.append(line)
                count += 1
            }
            if block > 0 && block % 40000 == 0 {
                FileHandle.standardError.write(Data("\(block)/\(layout.blocks) blocks; \(count) curves\n".utf8))
            }
        }
        for file in files.values {
            try file.flush()
            try file.handle.close()
        }
        precondition(count == curveCount)
        print("Decoded \(count) curves from \(layout.blocks) blocks in \(files.count) states/DC (exactRadius=\(layout.exactRadius))")
    }
}

private struct GroupSummary: Encodable {
    let fips: String
    let name: String
    let curves: Int
    let bbox: [Double]
}
