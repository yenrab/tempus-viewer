// Network work (host-interface 6.3, HI-2): each `request` and `part` runs on a thread of its own with BEES's Swift
// library, paced per network (requirement 5.9, Pacer.swift), and is answered by an `outcome` or `part` event. One request per connection (requirement 5.8). Refused, dead and timed out are all
// `failed` (5.7). The host never decides anything about the reply: its value goes to the core as ETF bytes.
import Foundation
import TempusClient

/// What the viewer calls on a bridge (AD-2, an assumption of this implementation): an address's name is the function of
/// the module `viewer`, as the test network publishes its names.
let publishedModule = "viewer"

/// The address the viewer advertises when it dials (AD-3): every TEMPUS peer advertises one (BEES OQ-15), but in phase 1
/// the viewer listens nowhere. Messages (section 18) will replace this with the listener's address.
let phase1Advertise = "127.0.0.1:1"

/// Seconds for one request: connect, TLS, admission and the reply.
let requestTimeout = 10.0

enum Seeds {
    /// TEST: with VIEWER_TEST_KEYS=dir the seeds are kept as files in dir instead of the Keychain, so a test run never
    /// meets a Keychain prompt. Never set it for real keys.
    static var testDir: String? { DevHooks.env["VIEWER_TEST_KEYS"] }

    static func store(_ seed: [UInt8], network: String) -> Bool {
        if let dir = testDir {
            return (try? Data(seed).write(to: URL(fileURLWithPath: dir).appendingPathComponent(network + ".seed"), options: .atomic)) != nil
        }
        return Keychain.store(seed: seed, network: network)
    }

    static func seed(network: String) -> [UInt8]? {
        if let dir = testDir {
            guard let d = try? Data(contentsOf: URL(fileURLWithPath: dir).appendingPathComponent(network + ".seed")), d.count == 32 else { return nil }
            return Array(d)
        }
        return Keychain.seed(network: network)
    }

    static func delete(network: String) {
        if let dir = testDir { try? FileManager.default.removeItem(at: URL(fileURLWithPath: dir).appendingPathComponent(network + ".seed")); return }
        Keychain.delete(network: network)
    }
}

final class Requests: @unchecked Sendable {
    static let shared = Requests()
    /// requirement 5.9: the pace of every network's requests (section 11's starting values)
    private let pacer = Pacer()
    private let lock = NSLock()
    private var cancelled: Set<Int64> = []

    /// A `request` (host-interface 6.3), called on the main thread with the network's configuration as the core last
    /// gave it. Answered by `outcome`.
    func start(req: Int64, config: NetConfig?, network: String, host: String, port: Int, name: String, args: [[UInt8]]) {
        guard let cfg = config, !cfg.token.isEmpty else { finish(req, nil); return }
        pacer.submit(network: network, id: req) { [self] in
            let value = perform(req: req, cfg: cfg, network: network, host: host, port: port, name: name, args: args)
            let body = value.flatMap { try? etfEncode($0, profile: .trust) }
            finish(req, body)
            return value != nil
        }
    }

    /// A `part` (host-interface 6.3, 7.3): the reply must be one binary; its bytes stay in the host under (tab, image)
    /// and only the length goes to the core (HI-7). Answered by `part`.
    func startPart(req: Int64, config: NetConfig?, network: String, host: String, port: Int, name: String, args: [[UInt8]],
                   tab: Int64, image: Int64, offset: Int64) {
        guard let cfg = config, !cfg.token.isEmpty else { finishPart(req, nil); return }
        pacer.submit(network: network, id: req) { [self] in
            let value = perform(req: req, cfg: cfg, network: network, host: host, port: port, name: name, args: args)
            guard case .binary(let bytes)? = value else { finishPart(req, nil); return value != nil }
            if !isCancelled(req) { ImageStore.shared.put(tab: tab, image: image, offset: offset, bytes: bytes) }
            finishPart(req, bytes.count)
            return true
        }
    }

    func cancel(_ req: Int64) {
        lock.lock(); cancelled.insert(req); lock.unlock()
        pacer.cancel(id: req)
    }

    private func isCancelled(_ req: Int64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled.contains(req)
    }

    private func taken(_ req: Int64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled.remove(req) != nil
    }

    private func finish(_ req: Int64, _ body: [UInt8]?) {
        if taken(req) { return }
        CoreLink.shared.push("outcome", ["req": .int(req), "result": .atom(body == nil ? "failed" : "ok"), "body": .bin(body ?? [])])
    }

    private func finishPart(_ req: Int64, _ length: Int?) {
        if taken(req) { return }
        CoreLink.shared.push("part", ["req": .int(req), "result": .atom(length == nil ? "failed" : "ok"), "length": .int(Int64(length ?? 0))])
    }

    /// One `call` through the bridge; the result's value, or nil for anything that is not a result (requirement 5.7).
    private func perform(req: Int64, cfg: NetConfig, network: String, host: String, port: Int, name: String, args: [[UInt8]]) -> Term? {
        if isCancelled(req) { return nil }
        guard let seed = Seeds.seed(network: network) else {
            NSLog("viewer: no key for \(network)")
            return nil
        }
        do {
            let identity = try Identity(seed: seed, token: cfg.token)
            let whitelist = Set((cfg.bridges + cfg.sentinels).map { sha512($0.cert) })
            let verifier = Verifier(producerPub: cfg.producerKey, kid: cfg.producerKid,
                                    clock: { Int64(Date().timeIntervalSince1970) }, skew: 10, whitelist: whitelist)
            let reqId = Array("r\(req)".utf8)
            let frame = try callFrame(reqId: reqId, module: publishedModule, function: name, terms: args.map { .binary($0) })
            // an IPv6 literal is carried in brackets in addresses; the library's dial wants it bare
            let bare = host.hasPrefix("[") && host.hasSuffix("]") ? String(host.dropFirst().dropLast()) : host
            let out = dial("\(bare):\(port)", identity: identity, verifier: verifier, request: frame, timeout: requestTimeout,
                           advertise: phase1Advertise)
            guard case .other(kind: "result", fields: let f)? = out.frame, f["req_id"] == .binary(reqId), let value = f["value"] else {
                if DevHooks.env["VIEWER_TRACE"] != nil { NSLog("viewer: request \(req) \(name): \(out.line)") }
                return nil
            }
            return value
        } catch {
            NSLog("viewer: request \(req) \(name) could not be made: \(error)")
            return nil
        }
    }
}

/// The bytes of images fetched in parts (host-interface 7.3), kept by (tab, image) and offset until `drop_image`.
final class ImageStore: @unchecked Sendable {
    static let shared = ImageStore()
    private let lock = NSLock()
    private var parts: [String: [Int64: [UInt8]]] = [:]

    private func key(_ tab: Int64, _ image: Int64) -> String { "\(tab)/\(image)" }

    func put(tab: Int64, image: Int64, offset: Int64, bytes: [UInt8]) {
        lock.lock(); parts[key(tab, image), default: [:]][offset] = bytes; lock.unlock()
    }

    func drop(tab: Int64, image: Int64) {
        lock.lock(); parts[key(tab, image)] = nil; lock.unlock()
    }

    func dropTab(_ tab: Int64) {
        lock.lock(); parts = parts.filter { !$0.key.hasPrefix("\(tab)/") }; lock.unlock()
    }

    /// the parts joined in order of offset
    func bytes(tab: Int64, image: Int64) -> [UInt8] {
        lock.lock(); defer { lock.unlock() }
        return (parts[key(tab, image)] ?? [:]).sorted { $0.key < $1.key }.flatMap(\.value)
    }
}
