import Foundation

/// Only pass operational labels, counts and error codes here. No paths or device IDs.
final class PhoneTrace: @unchecked Sendable {
    static let shared = PhoneTrace()
    private let lock = NSLock()
    private var events: [String] = []
    private var state = "Waiting for discovery"
    private var counts: [String: Int] = [:]
    private let clock: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static var now: Double { ProcessInfo.processInfo.systemUptime }
    static func ms(_ start: Double) -> Int { Int((now - start) * 1000) }

    func log(_ kind: String, _ detail: String = "", state next: String? = nil) {
        lock.lock(); defer { lock.unlock() }
        if let next { state = next }
        counts[kind, default: 0] += 1
        events.append("\(clock.string(from: Date()))  \(kind)  \(detail)")
        if events.count > 600 { events.removeFirst(events.count - 600) }
    }

    func clear() {
        lock.lock(); defer { lock.unlock() }
        events.removeAll()
        counts.removeAll()
    }

    func report() -> String {
        lock.lock(); defer { lock.unlock() }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let totals = counts.keys.sorted().map { "\($0)=\(counts[$0]!)" }.joined(separator: "  ")
        return """
        Tomster Commander \(version) • iPhone live v2 by OpenAI Codex • \(ProcessInfo.processInfo.operatingSystemVersionString)
        \(clock.string(from: Date())) • Last observed state: \(state)
        \(totals)
        Latest 600 events, UTC (oldest first)
        \(events.joined(separator: "\n"))
        """
    }
}
