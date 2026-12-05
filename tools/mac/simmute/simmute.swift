import CoreAudio
import Darwin
import Foundation

struct HALFailure: Error {
    let operation: String
    let status: OSStatus
}

struct ProcessKey: Hashable {
    let pid: pid_t
    let object: AudioObjectID
}

func executable(_ pid: pid_t) -> String? {
    var path = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
    let length = path.withUnsafeMutableBytes {
        proc_pidpath(pid, $0.baseAddress, UInt32($0.count))
    }
    guard length > 0 else { return nil }
    return String(decoding: path.prefix { $0 != 0 }, as: UTF8.self)
}

func isSimulator(_ path: String) -> Bool {
    path.contains("/Library/Developer/CoreSimulator/") ||
        path.split(separator: "/").dropLast().contains { $0.hasSuffix(".simruntime") }
}

@available(macOS 14.2, *)
func simulatorAudioProcesses() throws -> Set<ProcessKey> {
    let system = AudioObjectID(kAudioObjectSystemObject)
    var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyProcessObjectList,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    var bytes: UInt32 = 0
    var status = AudioObjectGetPropertyDataSize(system, &address, 0, nil, &bytes)
    guard status == noErr else { throw HALFailure(operation: "size process list", status: status) }
    guard bytes > 0 else { return [] }
    let stride = MemoryLayout<AudioObjectID>.stride
    var objects = [AudioObjectID](repeating: 0, count: Int(bytes) / stride)
    status = objects.withUnsafeMutableBytes {
        AudioObjectGetPropertyData(system, &address, 0, nil, &bytes, $0.baseAddress!)
    }
    guard status == noErr else { throw HALFailure(operation: "read process list", status: status) }
    address.mSelector = kAudioProcessPropertyPID
    return Set(objects.prefix(Int(bytes) / stride).compactMap { object in
        var pid: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &pid) == noErr,
              pid > 0, let path = executable(pid), isSimulator(path) else { return nil }
        return ProcessKey(pid: pid, object: object)
    })
}

func log(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

@available(macOS 14.2, *)
func run() {
    var taps: [ProcessKey: AudioObjectID] = [:]
    var previousErrors: Set<String> = []
    var stopping = false
    let queue = DispatchQueue(label: "simmute")
    let signals = [SIGINT, SIGTERM].map { number in
        signal(number, SIG_IGN)
        return DispatchSource.makeSignalSource(signal: number, queue: queue)
    }
    for source in signals {
        source.setEventHandler { stopping = true }
        source.resume()
    }
    let timer = DispatchSource.makeTimerSource(queue: queue)
    timer.schedule(deadline: .now(), repeating: .seconds(2))
    timer.setEventHandler {
        if stopping {
            for tap in taps.values { _ = AudioHardwareDestroyProcessTap(tap) }
            exit(0)
        }
        var errors: Set<String> = []
        do {
            let processes = try simulatorAudioProcesses()
            for key in Set(taps.keys).subtracting(processes) {
                let status = AudioHardwareDestroyProcessTap(taps.removeValue(forKey: key)!)
                if status != noErr { errors.insert("destroy tap for PID \(key.pid): OSStatus \(status)") }
            }
            for key in processes where taps[key] == nil {
                let description = CATapDescription(stereoMixdownOfProcesses: [key.object])
                description.name = "simmute \(key.pid)"
                description.isPrivate = true
                description.muteBehavior = .muted
                var tap = AudioObjectID(kAudioObjectUnknown)
                let status = AudioHardwareCreateProcessTap(description, &tap)
                if status == noErr {
                    taps[key] = tap
                    log("created mute tap for PID \(key.pid)")
                } else {
                    errors.insert("create tap for PID \(key.pid): OSStatus \(status)")
                }
            }
        } catch {
            errors.insert("\(error)")
        }
        for error in errors.subtracting(previousErrors) { log(error) }
        previousErrors = errors
    }
    timer.resume()
    dispatchMain()
}

do {
    guard #available(macOS 14.2, *) else {
        log("simmute requires macOS 14.2 or later")
        exit(1)
    }
    switch Array(CommandLine.arguments.dropFirst()) {
    case ["--list"]:
        for key in try simulatorAudioProcesses().sorted(by: { $0.pid < $1.pid }) {
            print("\(key.pid)\t\(executable(key.pid) ?? "<exited>")")
        }
    case []:
        run()
    default:
        log("usage: simmute [--list]")
        exit(2)
    }
} catch {
    log("\(error)")
    exit(1)
}
