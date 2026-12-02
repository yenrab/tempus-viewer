// The link to the Silica core (host-interface/v1.md sections 2, 7.1, 8). The core runs on a thread of its own; events go
// onto the C queue and never wait for Silica; commands arrive on the poster's thread, are copied, decoded on one serial
// queue and applied on the main thread in the order they came (HI-5). At most 10,000 commands wait (HI-9).
import Foundation
import CViewerHost

final class CoreLink: @unchecked Sendable {
    static let shared = CoreLink()

    private let decodeQueue = DispatchQueue(label: "viewer.commands")
    private let lock = NSLock()
    private var waiting = 0
    private static let waitingMax = 10_000
    private let ended = DispatchSemaphore(value: 0)
    private(set) var running = false
    private let trace = ProcessInfo.processInfo.environment["VIEWER_TRACE"] != nil
    private var stopping = false
    private var started = false

    /// Applied on the main thread, in order.
    var onCommand: ((String, [String: V]) -> Void)?
    /// The core's main returned with this code; `orderly` when the host had asked it to stop.
    var onEnded: ((Int64, Bool) -> Void)?

    func start() {
        lock.lock()
        guard !started else { lock.unlock(); return }
        started = true
        running = true
        lock.unlock()
        viewer_host_set_handler { p, n in
            guard let p else { return 0 }
            return CoreLink.shared.take(Array(UnsafeBufferPointer(start: p, count: Int(n))))
        }
        let t = Thread { [self] in
            let code = viewer_host_start_silica()
            lock.lock(); running = false; let orderly = stopping; lock.unlock()
            ended.signal()
            DispatchQueue.main.async { self.onEnded?(code, orderly) }
        }
        t.name = "silica-core"
        t.start()
    }

    /// Called on the poster's thread: copy and return at once (section 2).
    private func take(_ bytes: [UInt8]) -> Int32 {
        if trace { FileHandle.standardError.write("cmd \(bytes.count) bytes\n".data(using: .utf8)!) }
        lock.lock()
        if waiting >= CoreLink.waitingMax { lock.unlock(); NSLog("viewer: command queue full; the main thread is stuck"); return 2 }
        waiting += 1
        lock.unlock()
        decodeQueue.async { [self] in
            let decoded = try? ETF.decodeMessage(bytes)
            DispatchQueue.main.async { [self] in
                lock.lock(); waiting -= 1; lock.unlock()
                guard let (tag, keys) = decoded else { NSLog("viewer: a command from the core did not decode; dropped"); return }
                onCommand?(tag, keys)
            }
        }
        return 0
    }

    func push(_ tag: String, _ keys: [String: V] = [:]) {
        let bytes = ETF.message(tag, keys)
        if trace { FileHandle.standardError.write("event \(tag)\n".data(using: .utf8)!) }
        let rc = bytes.withUnsafeBufferPointer { viewer_host_push_event($0.baseAddress, UInt64($0.count)) }
        if rc != 0 { NSLog("viewer: event queue full; dropped \(tag)") }
    }

    /// The orderly stop (section 8): `quit`, then wait at most 2 s for the core (HI-12). Returns whether it ended in time.
    func stop(timeout: Double = 2.0) -> Bool {
        lock.lock()
        let wasRunning = running
        stopping = true
        lock.unlock()
        guard wasRunning else { return true }
        viewer_host_stop()
        return ended.wait(timeout: .now() + timeout) == .success
    }
}
