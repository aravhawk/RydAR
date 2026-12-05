import Foundation

#if DEBUG
enum BodyTrace {
    private static let lock = NSLock()
    private static var counts: [String: Int] = [:]
    private static var last = Date()
    private static let redirected: Bool = {
        guard ProcessInfo.processInfo.environment["SIMULATOR_UDID"] != nil else { return false }
        freopen("/tmp/rydar-out.txt", "a", stdout)
        freopen("/tmp/rydar-out.txt", "a", stderr)
        setvbuf(stdout, nil, _IOLBF, 0)
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) { _ in
            BodyTrace.hit("defaultsChanged")
        }
        return true
    }()

    @discardableResult
    static func hit(_ name: String) -> Bool {
        guard ProcessInfo.processInfo.environment["SIMULATOR_UDID"] != nil, redirected else { return true }
        lock.lock()
        defer { lock.unlock() }
        counts[name, default: 0] += 1
        if Date().timeIntervalSince(last) >= 1 {
            let line = "\(ISO8601DateFormatter().string(from: Date())) pid=\(getpid()) \(counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " "))\n"
            if let handle = FileHandle(forWritingAtPath: "/tmp/rydar-trace.txt") ?? { FileManager.default.createFile(atPath: "/tmp/rydar-trace.txt", contents: nil); return FileHandle(forWritingAtPath: "/tmp/rydar-trace.txt") }() {
                handle.seekToEndOfFile()
                handle.write(Data(line.utf8))
                try? handle.close()
            }
            last = Date()
        }
        return true
    }
}
#else
enum BodyTrace {
    @discardableResult
    @inline(__always) static func hit(_ name: String) -> Bool { true }
}
#endif
