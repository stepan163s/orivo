import Foundation

// Count each played second once. A seek or resumed position adds no elapsed time.
struct WatchProgress {
    private var seconds = IndexSet()
    private var last: (position: Double, uptime: Double)?
    var watched: Int { seconds.count }

    mutating func record(_ position: Double, at uptime: Double = ProcessInfo.processInfo.systemUptime) {
        guard position.isFinite, (0...31_536_000).contains(position) else { return }
        defer { last = (position, uptime) }
        guard let last else { return }
        let elapsed = uptime - last.uptime
        let delta = position - last.position
        guard elapsed > 0, elapsed <= 5, delta > 0, delta <= elapsed * 4 + 0.25 else { return }
        seconds.insert(integersIn: Int(last.position)..<Int(position))
    }

    func completed(_ duration: Double) -> Bool {
        duration.isFinite && duration > 0 && Double(watched) >= duration * 0.9
    }
}
