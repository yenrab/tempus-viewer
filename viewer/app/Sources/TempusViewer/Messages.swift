// Messages, the window side (requirement 18.1, 18.4 to 18.6; phase 2): the messages view and its unread badge, the
// compose form, and the message settings. The rules live in the core (core/vw_messages); the host shows what the core
// says (`messages`, `message_settings`, `send_result`) and passes the person's acts on.
//
// Wire state (owner, 2026-12-03): sending and receiving wait for two BEES changes (proposals/bees-served-caller.md).
// Until `messagesWired` is true the host starts no listener and no gossip, refuses every offer, and answers every send
// "not delivered"; the window says why.
import SwiftUI
import AppKit

let messagesWired = false
let messagesWaitText = "Sending and receiving messages wait for a change in BEES (proposals/bees-served-caller.md)."

struct MessageRow: Identifiable, Hashable {
    var id: Int64
    var network: String
    var sender: [UInt8]
    var typ: String
    var addr: String
    var topic: [UInt8]
    var body: [UInt8]
    var at: Int64
    var read: Bool
}

struct MessageNet: Hashable {
    var receiving = false
    var types: [String] = []
    var blocked: [[UInt8]] = []
}

struct MessageSettings {
    var nets: [String: MessageNet] = [:]
    var port: Int64 = 24481
    var advertise = ""
    var rate: Int64 = 10
    var cap: Int64 = 1000
}

/// Text that may be bytes of anything (18.5.3): shown as text when it is UTF-8, else as hexadecimal. Never interpreted.
func shown(_ b: [UInt8]) -> String {
    if let s = String(bytes: b, encoding: .utf8) { return s }
    return b.map { String(format: "%02x", $0) }.joined()
}

func hexBytes(_ s: String) -> [UInt8]? {
    let t = s.filter { !$0.isWhitespace }
    guard t.count % 2 == 0 else { return nil }
    var out: [UInt8] = []
    var i = t.startIndex
    while i < t.endIndex {
        let j = t.index(i, offsetBy: 2)
        guard let b = UInt8(t[i..<j], radix: 16) else { return nil }
        out.append(b); i = j
    }
    return out
}

/// A sender's key fingerprint (network-file 6): the first 16 bytes of its peer id (the SHA-512 of its key), in hex.
func senderFingerprint(_ peerId: [UInt8]) -> String {
    stride(from: 0, to: min(16, peerId.count), by: 2).map { i in
        peerId[i..<min(i + 2, peerId.count)].map { String(format: "%02x", $0) }.joined()
    }.joined(separator: " ")
}

/// The machine's LAN address (18.4.1): the first IPv4 address of an active interface that is not loopback.
func lanAddress() -> String? {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0, let first = list else { return nil }
    defer { freeifaddrs(list) }
    var p: UnsafeMutablePointer<ifaddrs>? = first
    while let a = p {
        defer { p = a.pointee.ifa_next }
        let flags = Int32(a.pointee.ifa_flags)
        guard let sa = a.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET),
              flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
            return String(cString: host)
        }
    }
    return nil
}

extension Store {
    func applyMessages(_ tag: String, _ m: [String: V]) -> Bool {
        switch tag {
        case "messages":
            messages = (m["list"]?.items ?? []).compactMap { v in
                guard let f = v.fields, let id = f["id"]?.intValue else { return nil }
                return MessageRow(id: id, network: f["network"]?.text ?? "", sender: f["sender"]?.bytes ?? [], typ: f["typ"]?.text ?? "",
                                  addr: f["addr"]?.text ?? "", topic: f["topic"]?.bytes ?? [], body: f["body"]?.bytes ?? [],
                                  at: f["at"]?.intValue ?? 0, read: f["read"]?.boolValue ?? false)
            }
            unread = m["unread"]?.intValue ?? 0
        case "message_settings":
            var s = MessageSettings()
            for v in m["nets"]?.items ?? [] {
                guard let f = v.fields, let id = f["id"]?.text else { continue }
                s.nets[id] = MessageNet(receiving: f["receiving"]?.boolValue ?? false, types: (f["types"]?.items ?? []).compactMap(\.text),
                                        blocked: (f["blocked"]?.items ?? []).compactMap(\.bytes))
            }
            s.port = m["port"]?.intValue ?? 24481
            s.advertise = m["advertise"]?.text ?? ""
            s.rate = m["rate"]?.intValue ?? 10
            s.cap = m["cap"]?.intValue ?? 1000
            messageSettings = s
        case "send_result":
            guard let ref = m["ref"]?.intValue else { return true }
            sendResults[ref] = (m["result"]?.text ?? "", m["text"]?.text ?? "")
        case "send_message":
            // not wired yet: every send is "not delivered" (18.1.3)
            guard let req = m["req"]?.intValue else { return true }
            CoreLink.shared.push("sent", ["req": .int(req), "result": .atom("failed"), "reply": .bin([])])
        case "listen":
            let port = m["port"]?.intValue ?? 0
            NSLog("viewer: the core asks to listen on \(port)\(messagesWired ? "" : " (not wired yet: nothing listens)")")
        case "gossip":
            NSLog("viewer: the core asks gossip \(m["on"]?.boolValue == true ? "on" : "off") for \(m["network"]?.text ?? "")\(messagesWired ? "" : " (not wired yet)")")
        case "verdict":
            break    // no offers are made until the wire exists
        default:
            return false
        }
        return true
    }

    func setting(_ network: String, _ key: String, _ value: String) {
        CoreLink.shared.push("setting", ["network": .text(network), "key": .text(key), "value": .text(value)])
    }

    var advertiseDefault: String { "\(lanAddress() ?? "127.0.0.1"):\(messageSettings.port)" }
}

// ---------------------------------------------------------------- the messages view (18.5)

struct MessagesWindow: View {
    @EnvironmentObject var store: Store
    @State private var selected: Int64?
    @State private var composing: ComposeDraft?

    var body: some View {
        NavigationSplitView {
            List(store.messages, selection: $selected) { msg in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(shown(msg.topic)).fontWeight(msg.read ? .regular : .semibold).lineLimit(1)
                        Spacer()
                        Text(Date(timeIntervalSince1970: TimeInterval(msg.at) / 1000).formatted(date: .omitted, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(networkName(msg.network) + " · " + senderFingerprint(msg.sender)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Text(verbatim: shown(msg.body)).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
                .tag(msg.id)
                .contextMenu { messageMenu(msg) }
            }
            .overlay {
                if store.messages.isEmpty {
                    VStack(spacing: 6) {
                        Text("No messages").font(.title3)
                        Text(messagesWired ? "Messages arrive while receiving is on for a network." : messagesWaitText)
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding()
                }
            }
            .navigationSplitViewColumnWidth(min: 240, ideal: 300)
        } detail: {
            if let msg = store.messages.first(where: { $0.id == selected }) {
                MessageDetail(msg: msg, networkName: networkName(msg.network), reply: { composing = ComposeDraft(reply: msg) },
                              block: { block(msg) })
            } else {
                Text("Select a message").foregroundStyle(.secondary)
            }
        }
        .toolbar {
            ToolbarItem {
                Button { composing = ComposeDraft() } label: { Label("New Message", systemImage: "square.and.pencil") }
                    .disabled(!store.networks.contains { $0.state == "ok" })
            }
        }
        .sheet(item: $composing) { draft in ComposeForm(draft: draft).environmentObject(store) }
        .onAppear { if store.unread > 0 { CoreLink.shared.push("messages_read") } }
        .onChange(of: store.unread) { _, n in if n > 0 { CoreLink.shared.push("messages_read") } }
        .onReceive(NotificationCenter.default.publisher(for: .compose)) { _ in composing = ComposeDraft() }
        .navigationTitle(store.unread > 0 ? "Messages (\(store.unread))" : "Messages")
    }

    func networkName(_ id: String) -> String { store.networks.first { $0.id == id }?.name ?? id }

    func block(_ msg: MessageRow) {
        CoreLink.shared.push("block", ["network": .text(msg.network), "peer": .bin(msg.sender)])
    }

    @ViewBuilder func messageMenu(_ msg: MessageRow) -> some View {
        Button("Reply") { composing = ComposeDraft(reply: msg) }
        Button("Copy Body") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(shown(msg.body), forType: .string) }
        Button("Block Sender") { block(msg) }
    }
}

/// One message: its body as plain text only (18.5.3: no link is followed, no address opened, no markup drawn).
struct MessageDetail: View {
    let msg: MessageRow
    let networkName: String
    let reply: () -> Void
    let block: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: shown(msg.topic)).font(.title2)
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    GridRow { Text("Network").foregroundStyle(.secondary); Text(verbatim: networkName) }
                    GridRow { Text("From").foregroundStyle(.secondary); Text(verbatim: senderFingerprint(msg.sender)).font(.system(.body, design: .monospaced)) }
                    GridRow { Text("Address").foregroundStyle(.secondary); Text(verbatim: msg.addr.isEmpty ? "—" : msg.addr) }
                    GridRow { Text("Received").foregroundStyle(.secondary); Text(Date(timeIntervalSince1970: TimeInterval(msg.at) / 1000).formatted()) }
                }
                .font(.callout)
                Divider()
                Text(verbatim: shown(msg.body)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Button("Reply", action: reply)
                    Button("Block Sender", role: .destructive, action: block)
                }
            }
            .padding(20)
        }
    }
}

// ---------------------------------------------------------------- the compose form (18.1.3)

struct ComposeDraft: Identifiable {
    let id = UUID()
    var network = ""
    var to = ""
    var addr = ""
    var topic = ""
    var body = ""

    init() {}
    /// A reply uses the sender's descriptor, which works only if its address does (18.5.5).
    init(reply m: MessageRow) {
        network = m.network
        to = m.sender.map { String(format: "%02x", $0) }.joined()
        addr = m.addr
        topic = shown(m.topic)
    }
}

@MainActor private var nextComposeRef: Int64 = 1

struct ComposeForm: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var draft: ComposeDraft
    @State private var ref: Int64 = 0

    var body: some View {
        let ready = store.networks.filter { $0.state == "ok" }
        let result = store.sendResults[ref]
        VStack(alignment: .leading, spacing: 12) {
            Text("New Message").font(.title2)
            Form {
                Picker("Network", selection: $draft.network) {
                    ForEach(ready) { n in Text(n.name).tag(n.id) }
                }
                TextField("Recipient's key", text: $draft.to, prompt: Text("128 hexadecimal digits"))
                    .font(.system(.body, design: .monospaced))
                TextField("Recipient's address", text: $draft.addr, prompt: Text("host:port"))
                TextField("Topic", text: $draft.topic, prompt: Text("1 to 32 bytes"))
                TextEditor(text: $draft.body).frame(minHeight: 120).font(.body)
            }
            if !messagesWired { Label(messagesWaitText, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary) }
            if let r = result {
                Label(r.0 == "ok" ? "Delivered. Reply: \(r.1.isEmpty ? "(empty)" : r.1)" : r.1,
                      systemImage: r.0 == "ok" ? "checkmark.circle" : "exclamationmark.triangle")
            }
            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Send") { send() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!messagesWired || draft.network.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear { if draft.network.isEmpty { draft.network = ready.first?.id ?? "" } }
    }

    func send() {
        ref = nextComposeRef
        nextComposeRef += 1
        CoreLink.shared.push("compose", ["ref": .int(ref), "network": .text(draft.network), "to": .bin(hexBytes(draft.to) ?? []),
                                         "addr": .text(draft.addr), "topic": .text(draft.topic), "body": .text(draft.body)])
    }
}

// ---------------------------------------------------------------- a network's message settings (18.6, 13.1.6)

struct NetworkMessageSettings: View {
    @EnvironmentObject var store: Store
    let network: String

    var body: some View {
        let s = store.messageSettings.nets[network] ?? MessageNet()
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Receive messages", isOn: Binding(get: { s.receiving }, set: { store.setting(network, "receiving", $0 ? "true" : "false") }))
                .disabled(!messagesWired)
                .help(messagesWired ? "Messages for this network are received while the app is open" : messagesWaitText)
            HStack(spacing: 12) {
                Text("From").foregroundStyle(.secondary)
                ForEach(["tempus_edge", "tempus_bridge", "tempus_sentinel"], id: \.self) { typ in
                    Toggle(String(typ.dropFirst(7)), isOn: Binding(get: { s.types.contains(typ) }, set: { on in
                        var t = s.types.filter { $0 != typ }
                        if on { t.append(typ) }
                        store.setting(network, "types", t.joined(separator: ","))
                    }))
                    .toggleStyle(.checkbox)
                }
            }
            if !s.blocked.isEmpty {
                Text("Blocked senders").foregroundStyle(.secondary)
                ForEach(s.blocked, id: \.self) { peer in
                    HStack {
                        Text(senderFingerprint(peer)).font(.system(.caption, design: .monospaced))
                        Button("Unblock") { CoreLink.shared.push("unblock", ["network": .text(network), "peer": .bin(peer)]) }
                            .buttonStyle(.link)
                    }
                }
            }
        }
        .font(.callout)
    }
}

/// The viewer's message settings (18.4, 18.6), in the Settings window.
struct MessageSettingsSection: View {
    @EnvironmentObject var store: Store
    @State private var port = ""
    @State private var advertise = ""
    @State private var rate = ""
    @State private var cap = ""

    var body: some View {
        Section("Messages (requirement 18)") {
            TextField("Listening port", text: $port).onSubmit { store.setting("", "port", port) }
            TextField("Advertised address", text: $advertise, prompt: Text(store.advertiseDefault)).onSubmit { store.setting("", "advertise", advertise) }
            Text("Other nodes dial this address. It is a claim: it may be unreachable, and the viewer cannot tell whether it is.")
                .font(.caption).foregroundStyle(.secondary)
            TextField("Messages a minute from one sender", text: $rate).onSubmit { store.setting("", "rate", rate) }
            TextField("Messages kept", text: $cap).onSubmit { store.setting("", "cap", cap) }
            if !messagesWired { Text(messagesWaitText).font(.caption).foregroundStyle(.secondary) }
        }
        .onAppear { load() }
        .onChange(of: store.messageSettings.port) { _, _ in load() }
        .onChange(of: store.messageSettings.advertise) { _, _ in load() }
        .onChange(of: store.messageSettings.rate) { _, _ in load() }
        .onChange(of: store.messageSettings.cap) { _, _ in load() }
    }

    func load() {
        let s = store.messageSettings
        port = String(s.port); advertise = s.advertise; rate = String(s.rate); cap = String(s.cap)
    }
}

extension Notification.Name {
    static let compose = Notification.Name("viewer.compose")
}
