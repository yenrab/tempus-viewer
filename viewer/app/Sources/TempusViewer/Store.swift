// The host's state store (requirement 2.3): what every tab shows, as the core last said. The views are a function of
// it. Only the core's commands change a render (host-interface/v1.md 6.2); the host never edits inside a region (HI-4).
import Foundation
import SwiftUI
import AppKit

/// A run of inline text (vocabulary 5.3). A link carries its `item`; `to` is kept for the tooltip only.
enum Run: Hashable {
    case plain(String), emph(String), strong(String), code(String)
    case link(text: String, to: String, item: Int64)

    init?(_ v: V) {
        guard let e = v.elements, e.count == 2, let tag = e[0].atomName else { return nil }
        switch tag {
        case "plain": guard let t = e[1].text else { return nil }; self = .plain(t)
        case "emph": guard let t = e[1].text else { return nil }; self = .emph(t)
        case "strong": guard let t = e[1].text else { return nil }; self = .strong(t)
        case "code": guard let t = e[1].text else { return nil }; self = .code(t)
        case "link":
            guard let m = e[1].fields, let t = m["text"]?.text, let item = m["item"]?.intValue else { return nil }
            self = .link(text: t, to: m["to"]?.text ?? "", item: item)
        default: return nil
        }
    }
}

enum Field: Hashable {
    case text(name: String, label: String, value: String)
    case choice(name: String, label: String, options: [(value: String, label: String)], value: String)
    case tick(name: String, label: String, value: Bool)

    static func == (a: Field, b: Field) -> Bool { a.key == b.key }
    func hash(into h: inout Hasher) { h.combine(key) }
    private var key: String {
        switch self {
        case .text(let n, let l, let v): return "t\(n)\u{1}\(l)\u{1}\(v)"
        case .choice(let n, let l, let o, let v): return "c\(n)\u{1}\(l)\u{1}\(o.map { $0.value + "\u{2}" + $0.label })\u{1}\(v)"
        case .tick(let n, let l, let v): return "k\(n)\u{1}\(l)\u{1}\(v)"
        }
    }
    var name: String {
        switch self { case .text(let n, _, _), .choice(let n, _, _, _), .tick(let n, _, _): return n }
    }
    var label: String {
        switch self { case .text(_, let l, _), .choice(_, let l, _, _), .tick(_, let l, _): return l }
    }
    var initial: String {
        switch self {
        case .text(_, _, let v), .choice(_, _, _, let v): return v
        case .tick(_, _, let v): return v ? "true" : "false"
        }
    }

    init?(_ v: V) {
        guard let e = v.elements, e.count == 2, let tag = e[0].atomName, let m = e[1].fields,
              let name = m["name"]?.text, let label = m["label"]?.text else { return nil }
        switch tag {
        case "text": self = .text(name: name, label: label, value: m["value"]?.text ?? "")
        case "choice":
            let opts = (m["options"]?.items ?? []).compactMap { o -> (value: String, label: String)? in
                guard let f = o.fields, let v = f["value"]?.text, let l = f["label"]?.text else { return nil }
                return (v, l)
            }
            self = .choice(name: name, label: label, options: opts, value: m["value"]?.text ?? "")
        case "tick": self = .tick(name: name, label: label, value: m["value"]?.boolValue ?? false)
        default: return nil
        }
    }
}

enum ImageState: String { case loading, ready, too_large, failed }

/// One item of a region (host-interface 6.2): a display command already checked by the core, or a viewer item.
enum Item: Hashable {
    case heading(level: Int, text: String)
    case paragraph([Run])
    case list(items: [[Run]], ordered: Bool)
    case quotation([Run], cite: String)
    case preformatted(String)
    case rule
    case linkBlock(text: String, to: String, item: Int64)
    case table(caption: String, columns: [String], rows: [[String]])
    case image(alt: String, width: Int, height: Int, image: Int64, state: ImageState, data: [UInt8])
    case button(label: String, item: Int64)
    case form(fields: [Field], label: String, item: Int64)
    case region(String)
    case loading
    case failed(retry: Bool)
    case note(String)

    static func runs(_ v: V?) -> [Run] { (v?.items ?? []).compactMap(Run.init) }

    init?(_ v: V) {
        guard let e = v.elements, e.count == 2, let tag = e[0].atomName, let m = e[1].fields else { return nil }
        switch tag {
        case "heading": self = .heading(level: Int(m["level"]?.intValue ?? 1), text: m["text"]?.text ?? "")
        case "paragraph": self = .paragraph(Item.runs(m["runs"]))
        case "list": self = .list(items: (m["items"]?.items ?? []).map { Item.runs($0) }, ordered: m["ordered"]?.boolValue ?? false)
        case "quotation": self = .quotation(Item.runs(m["runs"]), cite: m["cite"]?.text ?? "")
        case "preformatted": self = .preformatted(m["text"]?.text ?? "")
        case "rule": self = .rule
        case "link_block":
            guard let item = m["item"]?.intValue else { return nil }
            self = .linkBlock(text: m["text"]?.text ?? "", to: m["to"]?.text ?? "", item: item)
        case "table":
            self = .table(caption: m["caption"]?.text ?? "", columns: (m["columns"]?.items ?? []).compactMap(\.text),
                          rows: (m["rows"]?.items ?? []).map { ($0.items ?? []).compactMap(\.text) })
        case "image":
            guard let img = m["image"]?.intValue else { return nil }
            self = .image(alt: m["alt"]?.text ?? "", width: Int(m["width"]?.intValue ?? 1), height: Int(m["height"]?.intValue ?? 1),
                          image: img, state: ImageState(rawValue: m["state"]?.atomName ?? "") ?? .loading, data: m["data"]?.bytes ?? [])
        case "button":
            guard let item = m["item"]?.intValue else { return nil }
            self = .button(label: m["label"]?.text ?? "", item: item)
        case "form":
            guard let item = m["item"]?.intValue else { return nil }
            self = .form(fields: (m["fields"]?.items ?? []).compactMap(Field.init), label: m["label"]?.text ?? "", item: item)
        case "region": self = .region(m["name"]?.text ?? "")
        case "loading": self = .loading
        case "failed": self = .failed(retry: m["retry"]?.boolValue ?? false)
        case "note": self = .note(m["text"]?.text ?? "")
        default: return nil
        }
    }
}

extension Item {
    /// the item's words, for find in page
    var text: String {
        func plain(_ runs: [Run]) -> String {
            runs.map { r -> String in
                switch r { case .plain(let t), .emph(let t), .strong(let t), .code(let t): return t; case .link(let t, _, _): return t }
            }.joined()
        }
        switch self {
        case .heading(_, let t), .preformatted(let t), .note(let t): return t
        case .paragraph(let r): return plain(r)
        case .list(let items, _): return items.map(plain).joined(separator: "\n")
        case .quotation(let r, let cite): return plain(r) + "\n" + cite
        case .linkBlock(let t, _, _): return t
        case .table(let caption, let columns, let rows): return ([caption] + columns + rows.flatMap { $0 }).joined(separator: "\n")
        case .image(let alt, _, _, _, _, _): return alt
        case .button(let label, _): return label
        case .form(let fields, let label, _): return ([label] + fields.map(\.label)).joined(separator: "\n")
        case .rule, .region, .loading, .failed: return ""
        }
    }
}

struct TabState {
    var address = ""
    var network = ""
    var action = false
    var networkName = ""
    var host = ""
    var title = ""
    var language = ""
    var old = false
    var regions: [String: [Item]] = [:]
    var back = false
    var forward = false
    var notice: String?
    var rendered = false
    // the window's own state (never the core's): the details panel, the text size step, the find bar
    var details = false
    var zoom = 0
    var finding = false
    var find = ""
    var findIndex = 0
}

struct NetworkRow: Identifiable, Hashable {
    var id: String
    var name: String
    var label: String
    var state: String
    var exp: Int64
    var producerKey: [UInt8]
    var pub: [UInt8]
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    @Published var tabs: [Int64: TabState] = [:]
    @Published var networks: [NetworkRow] = []
    @Published var notice: String?          // a notice for no tab
    @Published var coreEnded: Int64?        // the core ended without being asked (requirement 2.10)
    // messages (requirement 18): as the core last said
    @Published var messages: [MessageRow] = []
    @Published var unread: Int64 = 0
    @Published var messageSettings = MessageSettings()
    @Published var sendResults: [Int64: (String, String)] = [:]

    private var nextTab: Int64 = 1
    var coreReady = false
    private var openedBeforeReady: [(Int64, Int64)] = []
    /// `open_tab` refs waiting for their tab to appear (host-interface 6.2), oldest first
    private var pendingRefs: [Int64] = []
    /// closed tabs, newest last, for Reopen Closed Tab (address, whether it came from an action)
    private var closed: [(String, Bool)] = []
    /// the window to bring back to the front when a link opened in a background tab appears (shell/menus-v1.md 2)
    var refocus: NSWindow?

    func newTabId() -> Int64 { defer { nextTab += 1 }; return nextTab }

    // ---- events from the windows

    /// A tab appeared: answers the oldest `open_tab` waiting, if any, with its ref (0 when the person opened it).
    func tabOpened(_ tab: Int64, window: Int64) {
        if tabs[tab] == nil { tabs[tab] = TabState() }
        let ref = pendingRefs.isEmpty ? 0 : pendingRefs.removeFirst()
        if coreReady { CoreLink.shared.push("tab_opened", ["window": .int(window), "tab": .int(tab), "ref": .int(ref)]) }
        else { openedBeforeReady.append((tab, window)) }
    }

    func tabClosed(_ tab: Int64) {
        if let t = tabs[tab], !t.address.isEmpty { closed.append((t.address, t.action)); if closed.count > 20 { closed.removeFirst() } }
        tabs[tab] = nil
        ImageStore.shared.dropTab(tab)
        CoreLink.shared.push("tab_closed", ["tab": .int(tab)])
    }

    var canReopen: Bool { !closed.isEmpty }

    /// Find Next and Previous: the current match moves on (and wraps).
    func findStep(_ tab: Int64, _ by: Int) {
        let n = findMatches(tab).count
        guard n > 0, let i = tabs[tab]?.findIndex else { return }
        tabs[tab]?.findIndex = ((i + by) % n + n) % n
    }

    /// Find in page (requirement 13.1.4): the ids ("region#index") of the items whose text holds the search, in the order
    /// they are shown, regions inside regions in place.
    func findMatches(_ tab: Int64) -> [String] {
        guard let t = tabs[tab], t.finding, !t.find.isEmpty else { return [] }
        var out: [String] = []
        func walk(_ region: String, _ depth: Int) {
            guard depth < 40 else { return }
            for (i, item) in (t.regions[region] ?? []).enumerated() {
                if case .region(let inner) = item { walk(inner, depth + 1); continue }
                if item.text.localizedCaseInsensitiveContains(t.find) { out.append("\(region)#\(i)") }
            }
        }
        walk("main", 0)
        return out
    }

    /// Reopen Closed Tab (MS-7): the core opens it; an action shows its note and is not asked again.
    func reopen() {
        guard let (address, action) = closed.popLast() else { return }
        CoreLink.shared.push("reopen", ["text": .text(address), "action": .bool(action)])
    }

    /// A link in a new tab or window; in the background unless `front` (shell/menus-v1.md section 2).
    func followNew(_ tab: Int64, _ item: Int64, window: Bool, front: Bool) {
        refocus = front ? nil : NSApp.keyWindow
        CoreLink.shared.push("follow_new", ["tab": .int(tab), "item": .int(item), "window": .bool(window)])
    }

    func act(_ tag: String, _ tab: Int64) {
        tabs[tab]?.notice = nil
        CoreLink.shared.push(tag, ["tab": .int(tab)])
    }

    func go(_ tab: Int64, _ text: String) {
        tabs[tab]?.notice = nil
        CoreLink.shared.push("address", ["tab": .int(tab), "text": .text(text)])
    }

    // ---- commands from the core (host-interface section 6)

    func apply(_ tag: String, _ m: [String: V]) {
        if HostNetworks.shared.handle(tag, m) { return }
        if applyMessages(tag, m) { return }
        switch tag {
        case "core_ready":
            coreReady = true
            CoreLink.shared.push("start", ["stored": .list(Persist.loadAll()), "now": .int(Int64(Date().timeIntervalSince1970))])
            for (tab, window) in openedBeforeReady {
                CoreLink.shared.push("tab_opened", ["window": .int(window), "tab": .int(tab), "ref": .int(0)])
            }
            openedBeforeReady = []
            DevHooks.coreReady()
        case "core_stopping":
            break
        case "report":
            let who = m["actor"]?.atomName ?? "?"
            NSLog("viewer: core actor \(who) failed (\(m["reason"]?.atomName ?? "?")) and was restarted")
            if ["poster", "tabs", "router"].contains(who) { CoreLink.shared.push("resync") }
        case "render":
            guard let tab = m["tab"]?.intValue else { return }
            var t = tabs[tab] ?? TabState()
            t.address = m["address"]?.text ?? ""
            t.network = m["network"]?.text ?? ""
            t.action = m["action"]?.boolValue ?? false
            t.networkName = m["network_name"]?.text ?? ""
            t.host = m["host"]?.text ?? ""
            t.title = m["title"]?.text ?? ""
            t.language = m["language"]?.text ?? ""
            t.old = m["old"]?.boolValue ?? false
            t.regions = ["main": []]
            t.notice = nil
            t.rendered = true
            tabs[tab] = t
        case "region":
            guard let tab = m["tab"]?.intValue, let name = m["region"]?.text else { return }
            tabs[tab]?.regions[name] = (m["items"]?.items ?? []).compactMap(Item.init)
        case "remove_region":
            guard let tab = m["tab"]?.intValue, let name = m["region"]?.text else { return }
            tabs[tab]?.regions[name] = nil
        case "language":
            guard let tab = m["tab"]?.intValue else { return }
            tabs[tab]?.language = m["text"]?.text ?? ""
        case "title":
            guard let tab = m["tab"]?.intValue else { return }
            tabs[tab]?.title = m["text"]?.text ?? ""
        case "open_tab", "open_window":
            guard let ref = m["ref"]?.intValue else { return }
            pendingRefs.append(ref)
            NotificationCenter.default.post(name: .openTab, object: tag == "open_window")
        case "history":
            guard let tab = m["tab"]?.intValue else { return }
            tabs[tab]?.back = m["back"]?.boolValue ?? false
            tabs[tab]?.forward = m["forward"]?.boolValue ?? false
        case "notice":
            let text = m["text"]?.text ?? ""
            if let tab = m["tab"]?.intValue, tab != 0, tabs[tab] != nil { tabs[tab]?.notice = text } else { notice = text }
        case "networks":
            networks = (m["list"]?.items ?? []).compactMap { v in
                guard let f = v.fields, let id = f["network"]?.text else { return nil }
                return NetworkRow(id: id, name: f["name"]?.text ?? id, label: f["label"]?.text ?? "",
                                  state: f["state"]?.atomName ?? "", exp: f["exp"]?.intValue ?? 0,
                                  producerKey: f["producer_key"]?.bytes ?? [], pub: f["pub"]?.bytes ?? [])
            }
        case "store":
            guard let key = m["key"]?.text, let value = m["value"]?.bytes else { return }
            Persist.save(key: key, value: value)
        default:
            NSLog("viewer: command \(tag) is not handled yet")
        }
    }
}

/// What the core asks the host to keep across runs (host-interface 7.6): one file per key in Application Support,
/// written atomically.
enum Persist {
    static var dir: URL {
        if let d = DevHooks.env["VIEWER_STATE_DIR"] { return URL(fileURLWithPath: d, isDirectory: true) }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.example.tempus-viewer", isDirectory: true)
            .appendingPathComponent("stored", isDirectory: true)
    }

    static func fileName(_ key: String) -> String {
        Array(key.utf8).map { String(format: "%02x", $0) }.joined()
    }

    static func save(key: String, value: [UInt8]) {
        let url = dir.appendingPathComponent(fileName(key))
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if value.isEmpty { try? FileManager.default.removeItem(at: url); return }
            try Data(value).write(to: url, options: .atomic)
        } catch {
            NSLog("viewer: could not keep \(key): \(error)")
        }
    }

    static func loadAll() -> [V] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return [] }
        return names.sorted().compactMap { name in
            guard name.count % 2 == 0, let data = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
            var key: [UInt8] = []
            var i = name.startIndex
            while i < name.endIndex {
                let j = name.index(i, offsetBy: 2)
                guard let b = UInt8(name[i..<j], radix: 16) else { return nil }
                key.append(b); i = j
            }
            return .map(["key": .bin(key), "value": .bin(Array(data))])
        }
    }
}
