// The pace of requests (requirement 5.9, section 11): for each network, shared by all its tabs (12.4), at most
// `perSecond` requests started in any one second and `inFlight` at once; after a failed request the network waits
// (1 s, doubling to 60 s) before the next one starts and sends one at a time, and a success ends the waiting. A BEES bridge refuses by closing
// the connection, so a refusal looks like any other failure, and each one raises the key's score at the bridge; the
// viewer stays under the bridge's bounds instead of finding them by being refused.
//
// The pacer only orders and delays work; it never looks at what a request is. Work runs on `workQueue` and reports
// whether it succeeded.
import Foundation

final class Pacer: @unchecked Sendable {
    struct Limits {
        var perSecond = 10
        var inFlight = 2
        var backoffFirst = 1.0
        var backoffMax = 60.0
    }

    private struct Job {
        let id: Int64
        let work: () -> Bool
    }

    private struct Lane {
        var waiting: [Job] = []
        var running = 0
        var starts: [Double] = []          // start times within the last second
        var blockedUntil = 0.0             // the back-off
        var delay = 0.0                    // the next back-off; 0 after a success
        var wakeArmed = false
    }

    let limits: Limits
    private let clock: () -> Double
    private let queue = DispatchQueue(label: "viewer.pacer")
    private let workQueue: DispatchQueue
    private var lanes: [String: Lane] = [:]

    init(limits: Limits = Limits(), clock: @escaping () -> Double = { ProcessInfo.processInfo.systemUptime },
         workQueue: DispatchQueue = DispatchQueue(label: "viewer.requests", qos: .userInitiated, attributes: .concurrent)) {
        self.limits = limits
        self.clock = clock
        self.workQueue = workQueue
    }

    /// Queues `work` for `network`. `id` lets a waiting job be cancelled.
    func submit(network: String, id: Int64, work: @escaping () -> Bool) {
        queue.async { [self] in
            lanes[network, default: Lane()].waiting.append(Job(id: id, work: work))
            pump(network)
        }
    }

    /// Removes a job that has not started (on the pacer's queue, so a moment later).
    func cancel(id: Int64) {
        queue.async { [self] in
            for key in lanes.keys { lanes[key]?.waiting.removeAll { $0.id == id } }
        }
    }

    /// For tests: the number of jobs running and waiting for a network.
    func counts(_ network: String) -> (running: Int, waiting: Int) {
        queue.sync { (lanes[network]?.running ?? 0, lanes[network]?.waiting.count ?? 0) }
    }

    private func pump(_ network: String) {
        guard var lane = lanes[network] else { return }
        let now = clock()
        lane.starts.removeAll { now - $0 >= 1.0 }
        var wakeAt: Double?
        // after a failure, one request at a time until one succeeds: a second failure must not land before the first
        // result is known
        let allowed = lane.delay > 0 ? 1 : limits.inFlight
        while !lane.waiting.isEmpty && lane.running < allowed {
            if now < lane.blockedUntil { wakeAt = lane.blockedUntil; break }
            if lane.starts.count >= limits.perSecond { wakeAt = (lane.starts.min() ?? now) + 1.0; break }
            let job = lane.waiting.removeFirst()
            lane.running += 1
            lane.starts.append(now)
            workQueue.async { [self] in
                let ok = job.work()
                queue.async { [self] in finished(network, ok) }
            }
        }
        if let at = wakeAt, !lane.wakeArmed {
            lane.wakeArmed = true
            queue.asyncAfter(deadline: .now() + max(0.001, at - now)) { [self] in
                lanes[network]?.wakeArmed = false
                pump(network)
            }
        }
        lanes[network] = lane
    }

    private func finished(_ network: String, _ ok: Bool) {
        guard var lane = lanes[network] else { return }
        lane.running -= 1
        if ok {
            lane.delay = 0
            lane.blockedUntil = 0
        } else {
            lane.delay = lane.delay == 0 ? limits.backoffFirst : min(lane.delay * 2, limits.backoffMax)
            lane.blockedUntil = clock() + lane.delay
        }
        lanes[network] = lane
        pump(network)
    }
}
