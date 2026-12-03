// The host's part of networks (host-interface/v1.md 6.4, 7.4; requirement 4): the seeds in the Keychain, what the host
// needs to admit the viewer on each network, the token's signature check, the files the person opens and saves, and the
// network list window. Every decision about a file is the core's; the host only reads, keeps and signs.
import AppKit
import SwiftUI
import Security
import UniformTypeIdentifiers
import TempusClient

/// A network as the core gave it to the host (`network`, 6.4).
struct NetConfig {
    struct Peer { var host: String; var port: Int; var cert: [UInt8] }
    var name: String
    var producerKid: [UInt8]
    var producerKey: [UInt8]
    var bridges: [Peer]
    var sentinels: [Peer]
    var token: [UInt8]
}

/// The networks' Ed25519 seeds (requirement 4.7). One generic password per network: service = the bundle identifier,
/// account = the network's id. The seed never leaves the host (HI-3).
enum Keychain {
    static var service: String { Bundle.main.bundleIdentifier ?? "com.example.tempus-viewer" }

    static func store(seed: [UInt8], network: String) -> Bool {
        delete(network: network)
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: network,
            kSecAttrLabel as String: "TEMPUS Viewer key for \(network)",
            kSecValueData as String: Data(seed),
        ]
        let rc = SecItemAdd(q as CFDictionary, nil)
        if rc != errSecSuccess { NSLog("viewer: the Keychain refused the key for \(network) (\(rc))") }
        return rc == errSecSuccess
    }

    static func seed(network: String) -> [UInt8]? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: network,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data, d.count == 32 else { return nil }
        return Array(d)
    }

    @discardableResult static func delete(network: String) -> Bool {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: network,
        ]
        return SecItemDelete(q as CFDictionary) == errSecSuccess
    }
}

/// network-file 6: the first 16 bytes of the SHA-512 of a 32-byte key, as 32 hex characters in eight groups of four.
func fingerprint(_ key: [UInt8]) -> String {
    guard key.count == 32 else { return "" }
    let hex = sha512(key).prefix(16).map { String(format: "%02x", $0) }.joined()
    return stride(from: 0, to: hex.count, by: 4).map { i -> String in
        let a = hex.index(hex.startIndex, offsetBy: i)
        return String(hex[a..<hex.index(a, offsetBy: 4)])
    }.joined(separator: " ")
}

@MainActor
final class HostNetworks {
    static let shared = HostNetworks()
    private(set) var configs: [String: NetConfig] = [:]

    func handle(_ tag: String, _ m: [String: V]) -> Bool {
        switch tag {
        case "network":
            guard let id = m["network"]?.text else { return true }
            func peers(_ v: V?) -> [NetConfig.Peer] {
                (v?.items ?? []).compactMap { p in
                    guard let f = p.fields, let h = f["host"]?.text, let port = f["port"]?.intValue, let c = f["cert"]?.bytes else { return nil }
                    return NetConfig.Peer(host: h, port: Int(port), cert: c)
                }
            }
            let producer = m["producer"]?.fields ?? [:]
            configs[id] = NetConfig(name: m["name"]?.text ?? id, producerKid: producer["kid"]?.bytes ?? [],
                                    producerKey: producer["key"]?.bytes ?? [], bridges: peers(m["bridges"]),
                                    sentinels: peers(m["sentinels"]), token: m["token"]?.bytes ?? [])
        case "forget_network":
            guard let id = m["network"]?.text else { return true }
            configs[id] = nil
            Seeds.delete(network: id)
        case "make_key":
            guard let ref = m["ref"]?.intValue, let id = m["network"]?.text else { return true }
            makeKey(ref: ref, network: id)
        case "check_token":
            guard let ref = m["ref"]?.intValue, let id = m["network"]?.text, let token = m["token"]?.bytes else { return true }
            checkToken(ref: ref, network: id, token: token)
        case "request":
            guard let req = m["req"]?.intValue, let id = m["network"]?.text, let host = m["host"]?.text,
                  let port = m["port"]?.intValue, let name = m["name"]?.text else { return true }
            Requests.shared.start(req: req, config: configs[id], network: id, host: host, port: Int(port), name: name,
                                  args: (m["args"]?.items ?? []).compactMap(\.bytes))
        case "part":
            guard let req = m["req"]?.intValue, let id = m["network"]?.text, let host = m["host"]?.text,
                  let port = m["port"]?.intValue, let name = m["name"]?.text, let tab = m["tab"]?.intValue,
                  let image = m["image"]?.intValue, let offset = m["offset"]?.intValue else { return true }
            Requests.shared.startPart(req: req, config: configs[id], network: id, host: host, port: Int(port), name: name,
                                      args: (m["args"]?.items ?? []).compactMap(\.bytes), tab: tab, image: image, offset: offset)
        case "drop_image":
            guard let tab = m["tab"]?.intValue, let image = m["image"]?.intValue else { return true }
            ImageStore.shared.drop(tab: tab, image: image)
        case "cancel":
            if let req = m["req"]?.intValue { Requests.shared.cancel(req) }
        case "write_file":
            guard let ref = m["ref"]?.intValue, let data = m["data"]?.bytes else { return true }
            save(ref: ref, suggested: m["suggested"]?.text ?? "file", data: data)
        case "ask":
            guard let ref = m["ref"]?.intValue else { return true }
            ask(ref: ref, text: m["text"]?.text ?? "", yes: m["yes"]?.text ?? "OK", no: m["no"]?.text ?? "Cancel", key: m["key"]?.bytes ?? [])
        default:
            return false
        }
        return true
    }

    private func makeKey(ref: Int64, network: String) {
        do {
            let seed = try randomBytes(32)
            let pub = try SigningKey(seed: seed).pub
            guard Seeds.store(seed, network: network) else {
                Store.shared.notice = "The key could not be kept in the Keychain, so the network was not added."
                return
            }
            CoreLink.shared.push("key_made", ["ref": .int(ref), "network": .text(network), "pub": .bin(pub)])
        } catch {
            Store.shared.notice = "A key could not be made: \(error)"
        }
    }

    /// The signature with the producer key the core gave for the network; kid, typ and times are the core's to judge.
    private func checkToken(ref: Int64, network: String, token: [UInt8]) {
        var fields: [String: V] = ["kid": .bin([]), "sub": .bin([]), "typ": .text(""), "nbf": .int(0), "exp": .int(0)]
        var result = "ok"
        if let read = try? readToken(token) {
            fields = ["kid": .bin(read.fields.kid), "sub": .bin(read.fields.sub), "typ": .text(read.fields.typ),
                      "nbf": .int(read.fields.nbf), "exp": .int(read.fields.exp)]
            let key = configs[network]?.producerKey ?? []
            if !ed25519Verify(pub: key, message: read.payload, sig: read.sig) { result = "bad_signature" }
        } else {
            result = "bad_form"
        }
        CoreLink.shared.push("token_checked", ["ref": .int(ref), "result": .atom(result), "fields": .map(fields),
                                               "now": .int(Int64(Date().timeIntervalSince1970))])
    }

    private func save(ref: Int64, suggested: String, data: [UInt8]) {
        if let dir = DevHooks.saveDir {
            let ok = (try? Data(data).write(to: URL(fileURLWithPath: dir).appendingPathComponent(suggested), options: .atomic)) != nil
            CoreLink.shared.push("saved", ["ref": .int(ref), "result": .atom(ok ? "ok" : "failed")])
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggested
        panel.canCreateDirectories = true
        let done: (NSApplication.ModalResponse) -> Void = { r in
            var ok = false
            if r == .OK, let url = panel.url { ok = (try? Data(data).write(to: url, options: .atomic)) != nil }
            CoreLink.shared.push("saved", ["ref": .int(ref), "result": .atom(ok ? "ok" : "failed")])
        }
        if let w = NSApp.keyWindow { panel.beginSheetModal(for: w, completionHandler: done) } else { done(panel.runModal()) }
    }

    private func ask(ref: Int64, text: String, yes: String, no: String, key: [UInt8]) {
        if DevHooks.yes { CoreLink.shared.push("confirm", ["ref": .int(ref), "yes": .bool(true)]); return }
        let alert = NSAlert()
        alert.messageText = text
        if !key.isEmpty { alert.informativeText = "Producer key fingerprint: \(fingerprint(key))" }
        alert.addButton(withTitle: yes)
        alert.addButton(withTitle: no)
        let done: (NSApplication.ModalResponse) -> Void = { r in
            CoreLink.shared.push("confirm", ["ref": .int(ref), "yes": .bool(r == .alertFirstButtonReturn)])
        }
        if let w = NSApp.keyWindow { alert.beginSheetModal(for: w, completionHandler: done) } else { done(alert.runModal()) }
    }

    // ---- files the person opens (host-interface 5.2 `file`): at most 64 KB is read; a larger file is never read or sent

    static let fileMax = 65536

    func importFile(_ url: URL) {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= HostNetworks.fileMax else {
            Store.shared.notice = "\(url.lastPathComponent) was not imported: it is larger than 64 KB."
            return
        }
        guard let data = try? Data(contentsOf: url), data.count <= HostNetworks.fileMax else {
            Store.shared.notice = "\(url.lastPathComponent) could not be read."
            return
        }
        CoreLink.shared.push("file", ["name": .text(url.lastPathComponent), "data": .bin(Array(data))])
    }

    func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = ["tempusnet", "tempuspass"].compactMap { UTType(filenameExtension: $0) }
        panel.message = "Choose a network file (.tempusnet) or a pass file (.tempuspass)."
        if panel.runModal() == .OK, let url = panel.url { importFile(url) }
    }
}

// ---- the network list window (requirements 4.5, 13.1.2, 13.4)

struct NetworksWindow: View {
    @EnvironmentObject var store: Store
    @State private var selection: String?
    @State private var renaming: NetworkRow?
    @State private var newName = ""
    @State private var removing: NetworkRow?

    var body: some View {
        VStack(spacing: 0) {
            if let notice = store.notice { NoticeBar(text: notice) { store.notice = nil } }
            if store.networks.isEmpty {
                VStack(spacing: 10) {
                    Text("No networks yet.").font(.title3)
                    Text("Import the network file the network's owner published.").foregroundStyle(.secondary)
                    Button("Import Network or Pass…") { HostNetworks.shared.chooseFile() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(store.networks, selection: $selection) { row in
                    VStack(alignment: .leading, spacing: 8) {
                        NetworkRowView(row: row)
                        // this network's message settings, beside it (requirement 13.1.6)
                        NetworkMessageSettings(network: row.id)
                    }
                        .tag(row.id)
                        .contextMenu {
                            Button("Rename…") { newName = row.name; renaming = row }
                            Button("Export My Key…") { CoreLink.shared.push("export_key", ["network": .text(row.id)]) }
                                .disabled(row.pub.isEmpty)
                            Divider()
                            Button("Remove…") { removing = row }
                        }
                }
            }
        }
        .frame(minWidth: 560, minHeight: 300)
        .toolbar {
            ToolbarItemGroup {
                Button { HostNetworks.shared.chooseFile() } label: { Label("Import Network or Pass…", systemImage: "square.and.arrow.down") }
                    .help("Import a network file or a pass file")
                if let id = selection, let row = store.networks.first(where: { $0.id == id }) {
                    Button { CoreLink.shared.push("export_key", ["network": .text(row.id)]) } label: { Label("Export My Key…", systemImage: "key") }
                        .disabled(row.pub.isEmpty)
                        .help("Save your key for this network, to send to its owner")
                }
            }
        }
        .navigationTitle("Networks")
        .sheet(item: $renaming) { row in
            VStack(alignment: .leading, spacing: 12) {
                Text("Rename “\(row.name)”").font(.headline)
                TextField("Name", text: $newName).textFieldStyle(.roundedBorder).frame(width: 320)
                HStack {
                    Spacer()
                    Button("Cancel") { renaming = nil }.keyboardShortcut(.cancelAction)
                    Button("Rename") {
                        CoreLink.shared.push("rename", ["network": .text(row.id), "name": .text(newName)])
                        renaming = nil
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(newName.isEmpty || newName.utf8.count > 64)
                }
            }
            .padding(20)
        }
        .confirmationDialog("Remove “\(removing?.name ?? "")”?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) {
                if let r = removing { CoreLink.shared.push("remove_network", ["network": .text(r.id)]) }
                removing = nil
            }
        } message: {
            Text("Its key is deleted from the Keychain. To use the network again you will need to add it and get a new pass.")
        }
    }
}

struct NetworkRowView: View {
    let row: NetworkRow

    var stateText: String {
        switch row.state {
        case "needs_pass": return "Needs a pass"
        case "needs_new_pass": return "Needs a new pass: the network changed its signing key"
        case "expired": return "Pass expired on \(date(row.exp))"
        case "ok": return "Pass valid until \(date(row.exp))"
        default: return row.state
        }
    }

    func date(_ t: Int64) -> String {
        Date(timeIntervalSince1970: TimeInterval(t)).formatted(date: .abbreviated, time: .omitted)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.name).font(.headline)
                if row.label != row.name { Text(row.label).foregroundStyle(.secondary) }
                Spacer()
                Text(stateText).foregroundStyle(row.state == "ok" ? Color.secondary : Color.orange)
            }
            Text("Your key: \(fingerprint(row.pub))").font(.caption.monospaced()).textSelection(.enabled)
            Text("Producer key: \(fingerprint(row.producerKey))").font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            if row.state != "ok" && !row.pub.isEmpty {
                Text(row.pub.map { String(format: "%02x", $0) }.joined()).font(.caption2.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                    .help("Your public key for this network, to send to its owner")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
