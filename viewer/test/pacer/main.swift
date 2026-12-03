// Tests of the pace of requests (requirement 5.9, app/Sources/TempusViewer/Pacer.swift), compiled with Pacer.swift
// alone by test_pacer.py. Each check prints PASS or FAIL.
import Foundation

var failures = 0
func check(_ what: String, _ ok: Bool, _ detail: String = "") {
    print("\(ok ? "PASS" : "FAIL")  \(what)" + (!ok && !detail.isEmpty ? "   (\(detail))" : ""))
    if !ok { failures += 1 }
}

final class Log: @unchecked Sendable {
    let lock = NSLock()
    var starts: [(Int64, Double)] = []
    var running = 0
    var most = 0
    func start(_ id: Int64) { lock.lock(); starts.append((id, ProcessInfo.processInfo.systemUptime)); running += 1; most = max(most, running); lock.unlock() }
    func end() { lock.lock(); running -= 1; lock.unlock() }
    var ids: [Int64] { lock.lock(); defer { lock.unlock() }; return starts.map(\.0) }
    var times: [Double] { lock.lock(); defer { lock.unlock() }; return starts.map(\.1) }
}

func wait(_ s: Double) { Thread.sleep(forTimeInterval: s) }

// at most 2 in flight
do {
    let p = Pacer(limits: .init(perSecond: 100, inFlight: 2, backoffFirst: 1, backoffMax: 60))
    let log = Log()
    for i in 1...6 { p.submit(network: "a", id: Int64(i)) { log.start(Int64(i)); wait(0.15); log.end(); return true } }
    wait(1.0)
    check("at most 2 requests in flight for one network", log.most == 2, "most \(log.most)")
    check("and every request runs, in order", log.ids == [1, 2, 3, 4, 5, 6], "\(log.ids)")
}

// at most N started in any second
do {
    let p = Pacer(limits: .init(perSecond: 3, inFlight: 10, backoffFirst: 1, backoffMax: 60))
    let log = Log()
    let t0 = ProcessInfo.processInfo.systemUptime
    for i in 1...7 { p.submit(network: "a", id: Int64(i)) { log.start(Int64(i)); log.end(); return true } }
    wait(2.6)
    let rel = log.times.map { $0 - t0 }
    check("at most 3 started in the first second", rel.filter { $0 < 0.95 }.count == 3, "\(rel)")
    check("the rest start in the seconds after", rel.count == 7 && rel[6] >= 1.95, "\(rel)")
}

// back-off after failures, reset by a success
do {
    let p = Pacer(limits: .init(perSecond: 100, inFlight: 2, backoffFirst: 0.4, backoffMax: 1.0))
    let log = Log()
    let results = [false, false, true, true]
    let t0 = ProcessInfo.processInfo.systemUptime
    for (i, ok) in results.enumerated() {
        p.submit(network: "a", id: Int64(i + 1)) { log.start(Int64(i + 1)); log.end(); return ok }
        wait(0.02)
    }
    wait(2.0)
    let rel = log.times.map { $0 - t0 }
    // 1 fails: 0.4 s, then 2 alone; 2 fails: 0.8 s, then 3 alone; 3 succeeds and 4 follows at once
    check("after a failure the network waits before the next request", rel.count == 4 && rel[1] >= 0.38 && rel[1] < 0.6, "\(rel)")
    check("and after a second failure it waits twice as long, one request at a time", rel.count == 4 && rel[2] - rel[1] >= 0.75, "\(rel)")
    check("a success ends the waiting", rel.count == 4 && rel[3] - rel[2] < 0.2, "\(rel)")
}

// cancelling a waiting request; networks are separate
do {
    let p = Pacer(limits: .init(perSecond: 100, inFlight: 1, backoffFirst: 1, backoffMax: 60))
    let log = Log()
    p.submit(network: "a", id: 1) { log.start(1); wait(0.2); log.end(); return true }
    p.submit(network: "a", id: 2) { log.start(2); log.end(); return true }
    p.submit(network: "b", id: 3) { log.start(3); log.end(); return true }
    p.cancel(id: 2)
    wait(0.5)
    check("a cancelled request that had not started never runs", !log.ids.contains(2), "\(log.ids)")
    check("another network is not held up by the first", log.ids.contains(3) && log.times.count >= 2 && log.times[1] - log.times[0] < 0.1, "\(log.ids)")
}

print("pacer: \(failures) failures")
exit(failures == 0 ? 0 : 1)
