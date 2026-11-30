// OI-27 spike: the SwiftUI host. It owns the main thread, starts the Silica runtime on a thread of its own, pushes
// events onto the C queue and receives lines from Silica's poster through a handler.
//
//   ./spike            a window with buttons that send events and crash each supervised actor
//   ./spike --auto     the same window, plus a scripted run: crash each actor in turn, measure recovery, then a burst
//   ./spike --cap      crash the listener 7 times quickly (the cap is 5 in 60 s) and see what the process does
//   ./spike --cap --again   the same, then start the Silica runtime a second time in the same process
//   ./spike --cap --press restart | stop
//                      the same as --cap, then, when the window shows that the core has stopped (requirement 2.10),
//                      press Restart (a new process, which checks that events flow and exits) or Stop
import SwiftUI
import Foundation

func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
func ms(_ a: UInt64, _ b: UInt64) -> Double { Double(b &- a) / 1e6 }

func push(_ s: String) {
    Array(s.utf8).withUnsafeBufferPointer { viewer_host_push_event($0.baseAddress, UInt64($0.count)) }
}

/// Every line Silica sends, with the time it arrived. Any thread may read it.
final class Inbox: @unchecked Sendable {
    private let cond = NSCondition()
    private var lines: [(text: String, t: UInt64)] = []

    func put(_ s: String) {
        cond.lock(); lines.append((s, now())); cond.broadcast(); cond.unlock()
    }
    var count: Int { cond.lock(); defer { cond.unlock() }; return lines.count }
    func slice(from: Int) -> [(text: String, t: UInt64)] {
        cond.lock(); defer { cond.unlock() }; return Array(lines[min(from, lines.count)...])
    }
    /// The first line at index >= from that matches, waiting up to `timeout` seconds.
    func wait(from: Int, timeout: Double, _ match: (String) -> Bool) -> (text: String, t: UInt64)? {
        let deadline = Date().addingTimeInterval(timeout)
        cond.lock(); defer { cond.unlock() }
        var i = from
        while true {
            while i < lines.count { if match(lines[i].text) { return lines[i] }; i += 1 }
            if !cond.wait(until: deadline) { return nil }
        }
    }
}

let inbox = Inbox()

@MainActor
final class Model: ObservableObject {
    @Published var last = "waiting for Silica"
    @Published var reports: [String] = []
    /// Silica's main returned with this code: the root supervisor gave up and nothing is behind the window.
    @Published var stopped: Int64? = nil
    var n = 0
    func receive(_ s: String) {
        if s.hasPrefix("report ") { reports.append(s) } else { last = s }
    }
    func event() { n += 1; push("event \(n)") }

    /// Restart: start the app again as a new process, then end this one. The Silica runtime is never started a second
    /// time in this process (the spike showed such a process cannot exit cleanly). A bundled app would ask NSWorkspace
    /// for a new instance; this executable starts itself.
    func restart(childArgs: [String] = []) {
        let p = Process()
        p.executableURL = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        p.arguments = childArgs
        do {
            try p.run()
            print("restart: started a new process, pid \(p.processIdentifier); ending this one"); fflush(stdout)
            exit(0)
        } catch {
            print("restart: could not start a new process: \(error)"); fflush(stdout)
        }
    }

    func stop() {
        print("stop: ending the app"); fflush(stdout)
        exit(0)
    }
}

@MainActor let model = Model()

// ---- the scripted runs (on a thread of their own; the main thread stays with SwiftUI)

final class Script {
    var failures = 0
    func check(_ what: String, _ ok: Bool) {
        print("\(ok ? "PASS" : "FAIL") \(what)")
        if !ok { failures += 1 }
    }

    /// Sends one event and waits for the window's line for it.
    func send(_ ev: String, timeout: Double = 2) -> String? {
        let mark = inbox.count
        push(ev)
        return inbox.wait(from: mark, timeout: timeout) { $0.hasSuffix(" " + ev) && $0.hasPrefix("window ") }?.text
    }

    /// Crashes one actor, then sends numbered probes every 20 ms until one is answered. Reports the failure report,
    /// the time from the crash to the first answered probe, and how many probes never came back.
    func crash(_ target: String, expectReason: String) -> String? {
        let mark = inbox.count
        let t0 = now()
        push("crash:\(target)")
        var sent = 0
        var first: (text: String, t: UInt64)? = nil
        while sent < 500 && first == nil {
            sent += 1
            push("probe-\(target)-\(sent)")
            first = inbox.wait(from: mark, timeout: 0.02) { $0.contains(" probe-\(target)-") }
        }
        _ = inbox.wait(from: mark, timeout: 1.0) { $0.hasSuffix("probe-\(target)-\(sent)") }   // stragglers
        let after = inbox.slice(from: mark)
        let answered = Set(after.compactMap { l -> Int? in
            guard let r = l.text.range(of: "probe-\(target)-") else { return nil }
            return Int(l.text[r.upperBound...])
        })
        let lost = (1...sent).filter { !answered.contains($0) }
        _ = inbox.wait(from: inbox.count, timeout: 0.3) { _ in false }                       // let late reports arrive
        let reports = inbox.slice(from: mark).filter { $0.text.hasPrefix("report ") }.map(\.text)
        let report = reports.first
        let gap = first.map { ms(t0, $0.t) } ?? -1
        print(String(format: "  crash %@: report \"%@\", first probe answered after %.1f ms, probes sent %d, lost %d %@",
                     target, report ?? "none", gap, sent, lost.count, lost.isEmpty ? "" : "\(lost)"))
        check("\(target): failure report names \(expectReason) and \(target)", report == "report \(expectReason) \(target)")
        check("\(target): events flow again after the restart", first != nil)
        check("\(target): no other actor failed (reports: \(reports))", reports.count == 1)
        return first?.text
    }

    func auto() {
        Thread.sleep(forTimeInterval: 1.0)
        print("auto: start")
        // 1. the path works
        let r1 = send("e1", timeout: 5), r2 = send("e2"), r3 = send("e3")
        check("events reach Silica and come back (\(r1 ?? "-"), \(r2 ?? "-"), \(r3 ?? "-"))",
              r1 == "window 1 e1" && r2 == "window 2 e2" && r3 == "window 3 e3")

        // 2. listener fails: the window keeps its count, so its state survived
        _ = crash("listener", expectReason: "language_error")
        let a = send("after-listener")
        check("window kept its state across the listener's restart (\(a ?? "-"))", a.map { !$0.hasPrefix("window 1 ") } ?? false)

        // 3. window fails: the replacement starts again from its initial state
        let w = crash("window", expectReason: "language_error")
        check("the window's replacement starts from its initial state (\(w ?? "-"))", w?.hasPrefix("window 1 ") ?? false)

        // 4. poller fails in C (guarded foreign fault); the pump must restart its loop
        _ = crash("poller", expectReason: "foreign_fault")

        // 5. poster fails in C
        _ = crash("poster", expectReason: "foreign_fault")

        // 6. after four restarts: a burst, all answered and in order
        let mark = inbox.count
        let total = 5000
        let t0 = now()
        for i in 1...total { push("b\(i)") }
        let done = inbox.wait(from: mark, timeout: 20) { $0.hasSuffix(" b\(total)") }
        let got = inbox.slice(from: mark).compactMap { l -> Int? in
            guard let r = l.text.range(of: " b", options: .backwards) else { return nil }
            return Int(l.text[r.upperBound...])
        }
        let inOrder = zip(got, got.dropFirst()).allSatisfy { $0 < $1 }
        print(String(format: "  burst: %d sent, %d answered, in order %@, %.1f ms", total, got.count, inOrder ? "yes" : "no",
                     done.map { ms(t0, $0.t) } ?? -1))
        check("burst after restarts: all answered, in order", done != nil && got.count == total && inOrder)

        let all = inbox.slice(from: 0).map(\.text).joined(separator: "\n")
        try? all.write(toFile: "build/auto.lines", atomically: true, encoding: .utf8)
        print("auto: \(failures == 0 ? "all passed" : "\(failures) failed")")
        fflush(stdout)
        exit(failures == 0 ? 0 : 1)
    }

    func cap() {
        Thread.sleep(forTimeInterval: 1.0)
        print("cap: crashing the listener 7 times, 300 ms apart (cap: 5 restarts in 60 s)")
        fflush(stdout)
        for k in 1...7 {
            let mark = inbox.count
            push("crash:listener")
            let rep = inbox.wait(from: mark, timeout: 0.3) { $0.hasPrefix("report ") }
            print("  crash \(k): \(rep?.text ?? "no report within 300 ms")")
            fflush(stdout)
        }
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--press"), i + 1 < args.count {
            // wait until the window shows that the core has stopped, then press the button as a person would
            var shown = false
            for _ in 0..<50 where !shown {
                Thread.sleep(forTimeInterval: 0.1)
                shown = DispatchQueue.main.sync { MainActor.assumeIsolated { model.stopped != nil } }
            }
            print("cap: the window shows the stopped message: \(shown)"); fflush(stdout)
            guard shown else { exit(4) }
            let button = args[i + 1]
            print("cap: pressing \(button)"); fflush(stdout)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if button == "restart" { model.restart(childArgs: ["--restarted-check"]) } else { model.stop() }
                }
            }
            Thread.sleep(forTimeInterval: 5)
            print("cap: the button did not end the process"); fflush(stdout)
            exit(5)
        }
        Thread.sleep(forTimeInterval: 2.0)
        let alive = send("still-there", timeout: 2)
        print("cap: process still running after 2 s; an event gets \(alive ?? "no answer")")
        fflush(stdout)
        exit(3)
    }

    /// In the process that Restart started: events must flow through a new tree.
    func restartedCheck() {
        let r = send("after-restart", timeout: 5)
        print("restarted (pid \(getpid())): an event gets \(r ?? "no answer")")
        fflush(stdout)
        exit(r == "window 1 after-restart" ? 0 : 6)
    }
}

@main
struct SpikeApp: App {
    init() {
        atexit { print("process: exit called"); fflush(stdout) }
        viewer_host_set_handler { p, n in
            let text = String(decoding: UnsafeBufferPointer(start: p, count: Int(n)), as: UTF8.self)
            inbox.put(text)
            DispatchQueue.main.async { MainActor.assumeIsolated { model.receive(text) } }
        }
        let again = CommandLine.arguments.contains("--again")
        let t = Thread {
            let code = viewer_host_start_silica()
            print("silica: main returned \(code)"); fflush(stdout)
            if !again {
                // requirement 2.10: tell the window; it shows the message with Restart and Stop
                DispatchQueue.main.async { MainActor.assumeIsolated { model.stopped = code } }
            }
            if again {
                // --again: try to start the Silica runtime a second time in the same process.
                print("silica: starting main again"); fflush(stdout)
                let code2 = viewer_host_start_silica()
                print("silica: second main returned \(code2)"); fflush(stdout)
            }
        }
        t.stackSize = 16 << 20
        t.name = "silica-main"
        t.start()
        let args = CommandLine.arguments
        if args.contains("--auto") { Thread { Script().auto() }.start() }
        if args.contains("--cap") { Thread { Script().cap() }.start() }
        if args.contains("--restarted-check") { Thread { Script().restartedCheck() }.start() }
    }

    var body: some Scene {
        WindowGroup { ContentView().environmentObject(model) }
    }
}

struct ContentView: View {
    @EnvironmentObject var m: Model
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(m.last).font(.title3)
            HStack {
                Button("Send event") { m.event() }
                Button("Crash listener") { push("crash:listener") }
                Button("Crash window") { push("crash:window") }
                Button("Crash poller") { push("crash:poller") }
                Button("Crash poster") { push("crash:poster") }
            }
            Text("Failure reports").font(.headline)
            ForEach(Array(m.reports.enumerated()), id: \.offset) { Text($0.element).font(.body.monospaced()) }
        }
        .padding(30)
        .frame(minWidth: 640, minHeight: 260, alignment: .topLeading)
        .alert("The viewer has stopped", isPresented: Binding(get: { m.stopped != nil }, set: { _ in })) {
            Button("Restart") { m.restart() }
            Button("Stop", role: .cancel) { m.stop() }
        } message: {
            Text("The viewer's core stopped after repeated failures and cannot go on. Restart starts the viewer again; Stop closes it.")
        }
    }
}
