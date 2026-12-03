// Messages, the node side (requirement 18.2, 18.3; OI-23 spike, phase 2 milestone 6): one TempusNode per network,
// listening on the fixed port, joining gossip as an edge through the network's sentinels, and serving
// `tempus_message:deliver/2` (proposals/tempus-node-messages.md section 0).
//
// Receiving stays off (owner, 2026-12-03): BEES does not yet tell a serving application who called
// (proposals/bees-served-caller.md), so a message cannot be checked against the block list or the per-sender rate.
// Until it does, every message is refused by closing (18.2.2) and only its arrival is recorded.
import Foundation
import TempusClient
import TempusNode

/// The node-wide bounds the viewer passes when serving (OI-24: not ruled; placeholders, configuration values).
let messageServeLimits = ServeLimits(scoreLimit: 5, tableSize: 64, rate: 10, rateIntervalMs: 60_000, inflightPerPeer: 1,
                                     inflightTotal: 8, callTimeoutMs: 2_000)

/// The fixed listening port (requirement 18.2.1, section 11: no starting value ruled; a placeholder).
let defaultListenPort = 24481

final class MessageNodes: @unchecked Sendable {
    static let shared = MessageNodes()
    private let lock = NSLock()
    private var nodes: [String: TempusNode] = [:]
    /// what the nodes said, newest last (for the spike's dump and the log)
    private(set) var events: [String] = []

    private func note(_ s: String) {
        lock.lock(); events.append(s); if events.count > 200 { events.removeFirst() }; lock.unlock()
        NSLog("viewer: node: \(s)")
    }

    func eventsCopy() -> [String] { lock.lock(); defer { lock.unlock() }; return events }

    /// Starts the node for one network. `listen` is the address to listen on ("0.0.0.0" or loopback), `advertise` the
    /// host:port other nodes dial (18.4).
    func start(network: String, cfg: NetConfig, listen: String, port: Int, advertise: String) {
        guard let seed = Seeds.seed(network: network), !cfg.token.isEmpty else { note("\(network): no key or pass"); return }
        do {
            let key = try SigningKey(seed: seed)
            let cert = try selfSignedCertificate(key: key, commonName: "tempus-viewer", serial: 1)
            let edge = StoreConfig(capacity: 4, shuffleLength: 3, tickMs: 30_000)
            let other = StoreConfig(capacity: 4, shuffleLength: 2, tickMs: 30_000)
            let config = TempusConfig(
                role: .edge, listenAddress: listen, port: port,
                sentinels: cfg.sentinels.map { Sentinel(host: $0.host, port: $0.port) },
                edge: edge, bridge: other, sentinel: other,
                producerKid: cfg.producerKid, producerKey: cfg.producerKey,
                whitelist: (cfg.bridges + cfg.sentinels).map(\.cert),
                shuffleTimeoutMs: 5_000, inflightMax: 4, clockSkewMs: 10_000, clockBack: .hold, clockBackLimitS: nil,
                clockFail: .continue, clockReadMs: 1_000, joinRetryInitialMs: 1_000, joinRetryMaxMs: 60_000,
                edgeSpec: .list([ModulePermission(module: "tempus_message", functions: [FunctionArity("deliver", 2)])]),
                termDepthMax: 16, programAtoms: ["tempus_message", "deliver"])
            let deliver = ExportedFunction(module: "tempus_message", function: "deliver", arity: 2,
                                           check: { _ in nil }, run: { _ in .binary([]) })
            let serving = Serving(limits: messageServeLimits, functions: [deliver]) { [weak self] rq in
                // receiving is off: refused by closing, with no reply (18.2.2)
                self?.note("\(network): a message arrived (\(rq.mfa), \(rq.args.count) arguments); refused: receiving is off")
                rq.fail("receiving is off")
            }
            let identity = NodeIdentity(seed: seed, certificateDER: cert, token: cfg.token, address: advertise)
            let node = try TempusNode(config: config, identity: identity, serving: serving,
                                      lines: { [weak self] line in if DevHooks.env["VIEWER_TRACE"] != nil { self?.note("\(network): \(line)") } },
                                      events: { [weak self] ev in self?.event(network, ev) })
            lock.lock(); nodes[network] = node; lock.unlock()
            node.start()
            note("\(network): started, key \(fingerprint(node.publicKey)), listening on \(listen):\(port), advertising \(advertise)")
        } catch {
            note("\(network): could not start: \(error)")
        }
    }

    func stop(network: String) {
        lock.lock(); let n = nodes.removeValue(forKey: network); lock.unlock()
        n?.stop()
    }

    func stopAll() {
        lock.lock(); let all = Array(nodes.values); nodes = [:]; lock.unlock()
        all.forEach { $0.stop() }
    }

    /// NodeEvent arrives on the node's queue and must return quickly (OI-23).
    private func event(_ network: String, _ ev: NodeEvent) {
        switch ev {
        case .listening(let a): note("\(network): listening on \(a)")
        case .joined: note("\(network): joined gossip")
        case .view(let store, let entries): note("\(network): \(store.role) store holds \(entries.count)")
        case .ownTokenNotValid(let r): note("\(network): own pass not valid: \(r)")
        case .keyRotated(let kid, _): note("\(network): key rotated, kid \(String(decoding: kid, as: UTF8.self))")
        case .clockNotRead(let t): note("\(network): \(t)")
        case .stopped(let t): note("\(network): stopped: \(t)")
        case .peerRefused(let e, let id, _): note("\(network): refused a peer (\(e)) \(fingerprint(id))")
        case .listenFailed(let t): note("\(network): could not listen: \(t)")
        }
    }
}
