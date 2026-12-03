// Hooks for development and tests, read from the environment and inert without it. They act only through the same paths
// the person uses (an address typed in the first tab, Quit) and write nothing but the snapshot file.
//   VIEWER_GOTO=address        once the core is ready, the first tab goes to this address
//   VIEWER_SNAPSHOT=file.png   after VIEWER_SNAPSHOT_AFTER seconds (default 3), the front window is drawn into this PNG
//                              (in the process: no screen recording permission is needed)
//   VIEWER_QUIT_AFTER=seconds  quit, in order, after this many seconds
//   VIEWER_TRACE=1             every event and command size on stderr (Core.swift)
//   VIEWER_IMPORT=f1,f2        once the core is ready, these files are imported, one second apart
//   VIEWER_YES=1               every question of the core is answered with its first button, with no alert
//   VIEWER_SAVE_DIR=dir        a file the core asks to save is written into dir, with no panel
//   VIEWER_EXPORT=network      after the imports, the key of this network is exported
//   VIEWER_NETWORKS=1          the network list window is opened at launch
//   VIEWER_STATE_DIR=dir       what the core keeps is kept in dir instead of Application Support (a separate test state)
//   VIEWER_TEST_KEYS=dir       TEST: seeds are kept as files in dir instead of the Keychain (Requests.swift, Seeds)
//   VIEWER_STEPS=steps         acts in the first tab, each "seconds:act" after the core is ready, separated by ";":
//                              go=address, follow=item, press=item, retry=region, back, forward, reload,
//                              outside=address (as if another application opened it), snapshot=file.png,
//                              submit=item|value|value..., stop, reopen, follow_new=item (as ⌘⇧-click), find=text, find_next, details, bigger,
//                              dump=file.json (every tab as the host holds it, for the flow tests)
//   VIEWER_SPIKE_NODE=net,listen,port,advertise   TEST (phase 2 spike, OI-23): 2 s after the core is ready, start the
//                              message node of network `net` (Gossip.swift); receiving stays off
import AppKit
import SwiftUI

@MainActor private var testOffer: Int64 = 0

enum DevHooks {
    static let env = ProcessInfo.processInfo.environment

    static var yes: Bool { env["VIEWER_YES"] != nil }
    static var saveDir: String? { env["VIEWER_SAVE_DIR"] }

    @MainActor static func coreReady() {
        let files = (env["VIEWER_IMPORT"] ?? "").split(separator: ",").map(String.init)
        for (i, f) in files.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 + Double(i)) { HostNetworks.shared.importFile(URL(fileURLWithPath: f)) }
        }
        if let net = env["VIEWER_EXPORT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 + Double(files.count)) {
                CoreLink.shared.push("export_key", ["network": .text(net)])
            }
        }
        for step in (env["VIEWER_STEPS"] ?? "").split(separator: ";") {
            let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let at = Double(parts[0]) else { continue }
            let act = parts[1].split(separator: "=", maxSplits: 1).map(String.init)
            DispatchQueue.main.asyncAfter(deadline: .now() + at) { perform(act[0], act.count > 1 ? act[1] : "") }
        }
        if let spec = env["VIEWER_SPIKE_NODE"] {
            let p = spec.split(separator: ",").map(String.init)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                guard p.count == 4, let port = Int(p[2]) else { NSLog("viewer: VIEWER_SPIKE_NODE: net,listen,port,advertise"); return }
                MessageNodes.shared.start(network: p[0], cfg: HostNetworks.shared.configs[p[0]] ?? NetConfig(name: "", producerKid: [], producerKey: [], bridges: [], sentinels: [], token: []),
                                          listen: p[1], port: port, advertise: p[3])
            }
        }
        if let addr = env["VIEWER_GOTO"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                if let tab = Store.shared.tabs.keys.sorted().first { Store.shared.go(tab, addr) }
            }
        }
    }

    @MainActor static func perform(_ act: String, _ arg: String) {
        let store = Store.shared
        if act == "dump" { dump(to: arg); return }
        if act == "setting" {
            // TEST: setting=network|key|value (network empty for the viewer's)
            let p = arg.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            if p.count == 3 { store.setting(p[0], p[1], p[2]) }
            return
        }
        if act == "offer" {
            // TEST: offer=network|topic|body, a message as the node would offer it, from a fixed test sender; it passes the
            // core's rules like any other (requirement 18.2), so receiving must be on and edges accepted
            let p = arg.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard p.count == 3 else { return }
            testOffer += 1
            CoreLink.shared.push("offer", ["offer": .int(testOffer), "network": .text(p[0]), "sender": .bin(Array(repeating: 0xab, count: 64)),
                                           "typ": .text("tempus_edge"), "addr": .text("127.0.0.1:24500"), "topic": .text(p[1]), "body": .text(p[2])])
            return
        }
        if act == "messages" { NotificationCenter.default.post(name: .openMessages, object: nil); return }
        guard let tab = store.tabs.keys.sorted().first else { return }
        switch act {
        case "submit":
            // submit=item|value|value...
            let p = arg.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            CoreLink.shared.push("submit", ["tab": .int(tab), "item": .int(Int64(p[0]) ?? 0), "values": .list(p.dropFirst().map { V.text($0) })])
        case "stop": store.act("stop", tab)
        case "reopen": store.reopen()
        case "follow_new": store.followNew(tab, Int64(arg) ?? 0, window: false, front: true)
        case "find": store.tabs[tab]?.finding = true; store.tabs[tab]?.find = arg; store.tabs[tab]?.findIndex = 0
        case "find_next": store.findStep(tab, 1)
        case "details": store.tabs[tab]?.details.toggle()
        case "snapshot_details":
            // the details panel drawn on its own (the window snapshot does not draw the inspector column)
            let r = ImageRenderer(content: DetailsPanel(t: store.tabs[tab] ?? TabState(), net: store.networks.first { $0.id == store.tabs[tab]?.network }).content.frame(width: 300, alignment: .top).background(.white))
            r.scale = 2
            if let img = r.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: arg)) }
        case "bigger": store.tabs[tab]?.zoom += 1
        case "go": Store.shared.go(tab, arg)
        case "follow", "press": CoreLink.shared.push(act, ["tab": .int(tab), "item": .int(Int64(arg) ?? 0)])
        case "retry": CoreLink.shared.push("retry", ["tab": .int(tab), "region": .text(arg)])
        case "back", "forward", "reload": Store.shared.act(act, tab)
        case "outside": CoreLink.shared.push("outside_link", ["text": .text(arg)])
        case "snapshot": snapshot(to: arg)
        default: NSLog("viewer: VIEWER_STEPS: no act \(act)")
        }
    }

    /// TEST: every tab as the host holds it, as JSON: address, network, host, title, language, flags, history, and each
    /// region's items as [tag, text]; plus the find matches and the network list.
    @MainActor static func dump(to path: String) {
        let store = Store.shared
        var tabs: [[String: Any]] = []
        for (id, t) in store.tabs.sorted(by: { $0.key < $1.key }) {
            var regions: [String: Any] = [:]
            for (name, items) in t.regions {
                regions[name] = items.map { item -> [Any] in
                    var tag = String(describing: item).split(separator: "(").first.map(String.init) ?? ""
                    if case .image(_, _, _, _, let state, _) = item { tag = "image:\(state.rawValue)" }
                    return [tag, item.text]
                }
            }
            tabs.append(["tab": id, "address": t.address, "network": t.network, "network_name": t.networkName, "host": t.host,
                         "title": t.title, "language": t.language, "old": t.old, "action": t.action, "back": t.back,
                         "forward": t.forward, "notice": t.notice ?? "", "details": t.details, "zoom": t.zoom,
                         "finding": t.finding, "matches": store.findMatches(id), "find_index": t.findIndex, "regions": regions])
        }
        let out: [String: Any] = ["tabs": tabs, "networks": store.networks.map { ["id": $0.id, "state": $0.state] },
                                  "node_events": MessageNodes.shared.eventsCopy(),
                                  "messages": store.messages.map { ["topic": shown($0.topic), "body": shown($0.body), "network": $0.network, "read": $0.read] },
                                  "unread": store.unread,
                                  "windows": NSApp.windows.filter { $0.isVisible }.count]
        do {
            let data = try JSONSerialization.data(withJSONObject: out, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: URL(fileURLWithPath: path))
        } catch { NSLog("viewer: dump failed: \(error)") }
    }

    @MainActor static func launched() {
        if let path = env["VIEWER_SNAPSHOT"] {
            let after = Double(env["VIEWER_SNAPSHOT_AFTER"] ?? "") ?? 3
            DispatchQueue.main.asyncAfter(deadline: .now() + after) { snapshot(to: path) }
        }
        if let s = env["VIEWER_QUIT_AFTER"], let after = Double(s) {
            DispatchQueue.main.asyncAfter(deadline: .now() + after) { NSApp.terminate(nil) }
        }
    }

    @MainActor static func snapshot(to path: String) {
        guard let window = NSApp.orderedWindows.first(where: { $0.isVisible }), let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            NSLog("viewer: no window to snapshot"); return
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        do { try png.write(to: URL(fileURLWithPath: path)) } catch { NSLog("viewer: snapshot failed: \(error)") }
    }
}
