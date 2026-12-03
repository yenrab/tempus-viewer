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
//                              outside=address (as if another application opened it), snapshot=file.png
import AppKit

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
        if let addr = env["VIEWER_GOTO"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                if let tab = Store.shared.tabs.keys.sorted().first { Store.shared.go(tab, addr) }
            }
        }
    }

    @MainActor static func perform(_ act: String, _ arg: String) {
        guard let tab = Store.shared.tabs.keys.sorted().first else { return }
        switch act {
        case "go": Store.shared.go(tab, arg)
        case "follow", "press": CoreLink.shared.push(act, ["tab": .int(tab), "item": .int(Int64(arg) ?? 0)])
        case "retry": CoreLink.shared.push("retry", ["tab": .int(tab), "region": .text(arg)])
        case "back", "forward", "reload": Store.shared.act(act, tab)
        case "outside": CoreLink.shared.push("outside_link", ["text": .text(arg)])
        case "snapshot": snapshot(to: arg)
        default: NSLog("viewer: VIEWER_STEPS: no act \(act)")
        }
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
