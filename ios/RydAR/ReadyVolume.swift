import AVFoundation
import SwiftUI

/// Drive Ready: a parked-only, read-only note when media volume is low on a route RydAR can confirm is the
/// iPhone speaker or wired headphones. Spoken warnings follow media volume, so a driver can turn it up before
/// leaving.
///
/// What it never does: it never sets an audio category, activates or deactivates the session, or plays a test
/// sound. It never touches SpeechPrompt, AlertAudioSession, TripEngine or a live alert, and it never disables
/// Start trip. It never says the volume is fine or that a warning will be heard. An unknown, mixed or external
/// route (car, Bluetooth, AirPlay, HDMI) shows nothing, because RydAR cannot read that device's own volume.
enum ReadyVolumeFlag {
    static let defaultsKey = "rydar.readyVolumeAdvisory"
    /// Kill switch. False hides the note everywhere.
    static let defaultEnabled = true

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: defaultsKey) as? Bool ?? defaultEnabled
    }
}

/// Only routes whose loudness follows `outputVolume` on the phone itself. Everything else is nil, no guess.
enum ParkedAudioRoute: Equatable {
    case builtIn
    case headphones

    private static let speaker: Set<AVAudioSession.Port> = [.builtInSpeaker, .builtInReceiver]
    private static let wired: Set<AVAudioSession.Port> = [.headphones, .usbAudio, .lineOut]

    static func confirmed(_ ports: [AVAudioSession.Port]) -> ParkedAudioRoute? {
        guard !ports.isEmpty else { return nil }
        if ports.allSatisfy(speaker.contains) { return .builtIn }
        if ports.allSatisfy(wired.contains) { return .headphones }
        return nil
    }
}

enum ParkedVolumeAdvice {
    /// True only for a readable volume below the live engine's own `quietVolume` on a confirmed route.
    static func shows(volume: Float?, ports: [AVAudioSession.Port], enabled: Bool = ReadyVolumeFlag.isEnabled()) -> Bool {
        guard enabled, let volume, volume.isFinite, (0...1).contains(volume) else { return false }
        guard ParkedAudioRoute.confirmed(ports) != nil else { return false }
        return volume < AlertAudioSession.quietVolume
    }
}

/// Reads the shared session's current volume and route when Home appears, when the app returns to the
/// foreground, on a route change, and when the system reports a volume change. Reading these properties does
/// not activate the session.
///
/// With `readQueue` set (Home passes one), the first `AVAudioSession.sharedInstance()`, the volume and route
/// reads and the volume observer registration run on that queue instead of the main thread, so they are not on
/// the launch path to Home's first frame. The result is published on the main thread. A reading that arrives
/// after `stop()` is dropped. Without `readQueue` everything is synchronous, as before.
@MainActor
final class ParkedVolumeMonitor: ObservableObject {
    @Published private(set) var showsLowVolume = false

    typealias Reader = () -> (volume: Float?, ports: [AVAudioSession.Port])
    private let read: Reader
    private let center: NotificationCenter
    private let readQueue: DispatchQueue?
    private var routeObserver: NSObjectProtocol?
    private var volumeObservation: NSKeyValueObservation?
    /// Bumped by stop(); readings and observers from an earlier start are discarded.
    private var generation = 0
    private var running = false

    static let systemReader: Reader = parkedVolumeSystemReader

    init(read: @escaping Reader = ParkedVolumeMonitor.systemReader, center: NotificationCenter = .default,
         readQueue: DispatchQueue? = nil) {
        self.read = read
        self.center = center
        self.readQueue = readQueue
    }

    func start(observeSystem: Bool = true) {
        guard !running else { return }
        running = true
        guard observeSystem else { refresh(); return }

        let started = generation
        routeObserver = center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshFromObservation(generation: started) }
        }
        let observe: @Sendable () -> NSKeyValueObservation = { [weak self] in
            AVAudioSession.sharedInstance().observe(\.outputVolume, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.refreshFromObservation(generation: started) }
                }
            }
        }
        guard let readQueue else {
            volumeObservation = observe()
            refresh()
            return
        }
        readQueue.async {
            let observation = observe()
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.running, self.generation == started else {
                        observation.invalidate()
                        return
                    }
                    self.volumeObservation = observation
                    self.refresh()
                }
            }
        }
    }

    // The callback can arrive after stop and even after a subsequent start.
    func refreshFromObservation(generation observed: Int) {
        guard running, generation == observed else { return }
        refresh()
    }

    func stop() {
        guard running else { return }
        running = false
        generation += 1
        if let routeObserver { center.removeObserver(routeObserver) }
        routeObserver = nil
        volumeObservation?.invalidate()
        volumeObservation = nil
        if showsLowVolume { showsLowVolume = false }
    }

    func refresh() {
        guard running else { return }
        guard let readQueue else {
            apply(read())
            return
        }
        let read = self.read
        let started = generation
        readQueue.async {
            let reading = read()
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.running, self.generation == started else { return }
                    self.apply(reading)
                }
            }
        }
    }

    private func apply(_ reading: (volume: Float?, ports: [AVAudioSession.Port])) {
        let next = ParkedVolumeAdvice.shows(volume: reading.volume, ports: reading.ports)
        if next != showsLowVolume { showsLowVolume = next }
    }
}

/// Written at file scope so the closure is not main-actor isolated: Home calls it from a background queue.
private let parkedVolumeSystemReader: ParkedVolumeMonitor.Reader = {
    let session = AVAudioSession.sharedInstance()
    return (session.outputVolume, session.currentRoute.outputs.map(\.portType))
}

/// The note on Home. Text only: it never disables or replaces Start trip.
struct ReadyLowVolumeNote: View {
    @ObservedObject var monitor: ParkedVolumeMonitor

    var body: some View {
        if monitor.showsLowVolume {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Phone volume is low. Spoken warnings may be hard to hear.")
                        .font(.subheadline.weight(.semibold))
                    Text("Turn up the media volume while parked.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "speaker.wave.1")
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("readyLowVolume")
        }
    }
}
