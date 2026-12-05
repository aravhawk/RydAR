import Foundation

/// Watches thermal state and Low Power Mode and reports the plan for the current trip.
/// `conditions` is injectable so tests can drive it without heating a phone.
final class PowerMonitor {
    private let conditions: () -> PowerConditions
    private let center: NotificationCenter
    private var observers: [NSObjectProtocol] = []
    private(set) var plan: PowerPlan
    var onChange: ((PowerPlan, PowerConditions) -> Void)?

    init(
        conditions: @escaping () -> PowerConditions = { PowerConditions.current() },
        center: NotificationCenter = .default
    ) {
        self.conditions = conditions
        self.center = center
        plan = PowerPlan.plan(for: conditions())
    }

    func start() {
        guard observers.isEmpty else { return }
        observers = [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange].map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        }
        refresh()
    }

    func stop() {
        observers.forEach(center.removeObserver)
        observers = []
    }

    func refresh() {
        let current = conditions()
        let next = PowerPlan.plan(for: current)
        guard next != plan else { return }
        plan = next
        onChange?(next, current)
    }

    deinit { stop() }
}
