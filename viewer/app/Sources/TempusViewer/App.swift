// The SwiftUI application (requirements 2.3, 13.1). Each window of the WindowGroup is one tab of the system tab bar and
// has its own tab id; the host starts the core when it launches and stops it in order when it quits (host-interface 8).
import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = true
        let link = CoreLink.shared
        link.onCommand = { tag, keys in MainActor.assumeIsolated { Store.shared.apply(tag, keys) } }
        link.onEnded = { code, orderly in
            MainActor.assumeIsolated {
                if !orderly { Store.shared.coreEnded = code }
            }
        }
        link.start()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { DevHooks.launched() }
    }

    /// Quit: the orderly stop, at most 2 s, then exit whether or not the core returned (HI-12).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        DispatchQueue.global().async {
            MessageNodes.shared.stopAll()    // the listener ends with the app (requirement 18.2.1)
            if !CoreLink.shared.stop() { NSLog("viewer: the core did not stop within 2 s; quitting anyway") }
            // Through the run loop, not the main queue: AppKit waits for this reply in a nested run loop, which a main
            // queue block cannot reach while the block that called terminate is still running (a deadlock, found
            // 2026-12-02).
            RunLoop.main.perform(inModes: [.common, .modalPanel]) { NSApp.reply(toApplicationShouldTerminate: true) }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Files opened by double-click or dropped on the app (network-file NF-2), and tempus:// links from other
    /// applications: each goes to the core as `outside_link`, which opens it in a new tab under the outside-link rules
    /// (requirements 5.3, 5.11). Any other scheme never reaches the app (Info.plist registers only tempus).
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            for url in urls {
                if url.isFileURL { HostNetworks.shared.importFile(url) }
                else if url.scheme?.lowercased() == "tempus" { CoreLink.shared.push("outside_link", ["text": .text(url.absoluteString)]) }
            }
        }
    }

    /// Requirement 2.10: Restart starts the app again as a new process and ends this one.
    @MainActor static func restart() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, error in
            if let error { NSLog("viewer: could not start a new instance: \(error)") }
            DispatchQueue.main.async { exit(0) }
        }
    }
}

/// Whether the next window opened should be a window of its own rather than a tab (File > New Window).
@MainActor var nextOpensWindow = false

@main
struct TempusViewerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = Store.shared

    var body: some Scene {
        WindowGroup(id: "tab") {
            TabWindow()
                .environmentObject(store)
        }
        // a tempus:// link from another application goes to the core (AppDelegate), never to a new window by itself
        .handlesExternalEvents(matching: [])
        .commands { ViewerCommands() }

        Window("Networks", id: "networks") {
            NetworksWindow()
                .environmentObject(store)
        }
        .keyboardShortcut("1", modifiers: [.command, .option])

        Window("Messages", id: "messages") {
            MessagesWindow()
                .environmentObject(store)
        }
        .keyboardShortcut("2", modifiers: [.command, .option])

        Settings {
            SettingsView()
                .environmentObject(store)
        }
    }
}

/// The menu bar of shell/menus-v1.md (version 1). Help has no book yet.
struct ViewerCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.tabId) private var tabId
    @ObservedObject private var store = Store.shared

    private var tab: TabState? { tabId.flatMap { store.tabs[$0] } }
    private func on(_ f: (Int64) -> Void) { if let t = tabId { f(t) } }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Tab") { openWindow(id: "tab") }
                .keyboardShortcut("t")
            Button("New Window") {
                nextOpensWindow = true
                openWindow(id: "tab")
            }
            .keyboardShortcut("n")
            Divider()
            Button("Open Address…") { NotificationCenter.default.post(name: .focusAddress, object: tabId) }
                .keyboardShortcut("l")
            Button("Reopen Closed Tab") { store.reopen() }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(!store.canReopen)
            Divider()
            Button("Import Network or Pass…") { HostNetworks.shared.chooseFile() }
                .keyboardShortcut("o")
            Button("Export My Key…") { exportKey() }
                .disabled(!store.networks.contains { !$0.pub.isEmpty })
            Button("New Message…") {
                openWindow(id: "messages")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NotificationCenter.default.post(name: .compose, object: nil) }
            }
            .disabled(!store.networks.contains { $0.state == "ok" })
        }
        CommandGroup(after: .saveItem) {
            Button("Close Window") { closeWindow() }
                .keyboardShortcut("w", modifiers: [.command, .shift])
        }
        CommandGroup(after: .textEditing) {
            Menu("Find") {
                Button("Find…") { on { store.tabs[$0]?.finding = true; NotificationCenter.default.post(name: .focusFind, object: $0) } }
                    .keyboardShortcut("f")
                Button("Find Next") { on { store.findStep($0, 1) } }
                    .keyboardShortcut("g")
                Button("Find Previous") { on { store.findStep($0, -1) } }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                Button("Use Selection for Find") { useSelection() }
                    .keyboardShortcut("e")
            }
        }
        CommandGroup(before: .toolbar) {
            // Reload never repeats an action (MS-7)
            Button("Reload Page") { on { store.act("reload", $0) } }
                .keyboardShortcut("r")
                .disabled(tab?.rendered != true || tab?.action == true)
            Button("Stop") { on { store.act("stop", $0) } }
                .keyboardShortcut(".")
                .disabled(tab?.rendered != true)
            Divider()
            Button(tab?.details == true ? "Hide Details" : "Show Details") { on { store.tabs[$0]?.details.toggle() } }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(tab == nil)
            Divider()
            Button("Actual Size") { on { store.tabs[$0]?.zoom = 0 } }
                .keyboardShortcut("0")
            Button("Make Text Bigger") { on { store.tabs[$0]?.zoom = min(5, (store.tabs[$0]?.zoom ?? 0) + 1) } }
                .keyboardShortcut("+")
            Button("Make Text Smaller") { on { store.tabs[$0]?.zoom = max(-3, (store.tabs[$0]?.zoom ?? 0) - 1) } }
                .keyboardShortcut("-")
            Divider()
        }
        CommandMenu("History") {
            Button("Back") { on { store.act("back", $0) } }
                .keyboardShortcut("[")
                .disabled(tab?.back != true)
            Button("Forward") { on { store.act("forward", $0) } }
                .keyboardShortcut("]")
                .disabled(tab?.forward != true)
        }
        CommandGroup(before: .windowArrangement) {
            ForEach(1..<9) { n in
                Button("Select Tab \(n)") { selectTab(n - 1) }
                    .keyboardShortcut(KeyEquivalent(Character("\(n)")))
            }
            Button("Select Last Tab") { selectTab(-1) }
                .keyboardShortcut("9")
            Divider()
        }
    }

    /// Export My Key… (shell/menus-v1.md): with one network that has a key, its file; with more, the network list.
    private func exportKey() {
        let with = store.networks.filter { !$0.pub.isEmpty }
        if with.count == 1 { CoreLink.shared.push("export_key", ["network": .text(with[0].id)]) }
        else { openWindow(id: "networks") }
    }

    private func selectTab(_ i: Int) {
        guard let w = NSApp.keyWindow else { return }
        let all = w.tabbedWindows ?? [w]
        let k = i < 0 ? all.count - 1 : i
        if k < all.count { all[k].makeKeyAndOrderFront(nil) }
    }

    private func closeWindow() {
        guard let w = NSApp.keyWindow else { return }
        for t in w.tabbedWindows ?? [w] { t.close() }
    }

    private func useSelection() {
        guard let t = tabId, let text = (NSApp.keyWindow?.firstResponder as? NSTextView)?.selectedRanges.first.flatMap({ r -> String? in
            guard let tv = NSApp.keyWindow?.firstResponder as? NSTextView else { return nil }
            return (tv.string as NSString).substring(with: r.rangeValue)
        }), !text.isEmpty else { return }
        store.tabs[t]?.finding = true
        store.tabs[t]?.find = text
        store.tabs[t]?.findIndex = 0
    }
}

extension Notification.Name {
    static let focusAddress = Notification.Name("viewer.focusAddress")
    static let focusFind = Notification.Name("viewer.focusFind")
    static let openMessages = Notification.Name("viewer.openMessages")
    /// the core asked for a tab (`open_tab`; object: true for a window of its own)
    static let openTab = Notification.Name("viewer.openTab")
}

struct TabIdKey: FocusedValueKey { typealias Value = Int64 }
extension FocusedValues {
    var tabId: Int64? {
        get { self[TabIdKey.self] }
        set { self[TabIdKey.self] = newValue }
    }
}

/// Finds the NSWindow of a view, to make windows join the system tab bar.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { if let w = v.window { onWindow(w) } }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// One tab: its address bar, the network beside it (requirement 13.1), its render, the find bar and the details panel.
struct TabWindow: View {
    @EnvironmentObject var store: Store
    @Environment(\.openWindow) private var openWindow
    @State private var tab: Int64 = 0
    @State private var typed = ""
    @FocusState private var addressFocused: Bool

    var state: TabState { store.tabs[tab] ?? TabState() }

    var body: some View {
        VStack(spacing: 0) {
            if let notice = state.notice { NoticeBar(text: notice) { store.tabs[tab]?.notice = nil } }
            if state.finding { FindBar(tab: tab) }
            RenderView(tab: tab)
                .onExitCommand {
                    // Escape: closes the find bar, otherwise stops loading (shell/menus-v1.md section 2)
                    if state.finding { store.tabs[tab]?.finding = false } else if state.rendered { store.act("stop", tab) }
                }
        }
        .frame(minWidth: 480, minHeight: 320)
        .inspector(isPresented: Binding(get: { state.details }, set: { store.tabs[tab]?.details = $0 })) {
            DetailsPanel(t: state, net: store.networks.first { $0.id == state.network }).inspectorColumnWidth(min: 220, ideal: 280, max: 400)
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { store.act("back", tab) } label: { Image(systemName: "chevron.left") }
                    .disabled(!state.back).help("Back").accessibilityLabel("Back")
                Button { store.act("forward", tab) } label: { Image(systemName: "chevron.right") }
                    .disabled(!state.forward).help("Forward").accessibilityLabel("Forward")
                Button { store.act("reload", tab) } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(!state.rendered || state.action).help("Reload").accessibilityLabel("Reload")
            }
            ToolbarItem(placement: .principal) {
                HStack(spacing: 10) {
                    TextField("tempus:// address", text: $typed)
                        .textFieldStyle(.roundedBorder)
                        .focused($addressFocused)
                        .frame(minWidth: 160, idealWidth: 380, maxWidth: 480)
                        .onSubmit {
                            // ⌥Return opens the address in a new tab (shell/menus-v1.md section 3)
                            if NSEvent.modifierFlags.contains(.option) { CoreLink.shared.push("outside_link", ["text": .text(typed)]); typed = state.address }
                            else { store.go(tab, typed) }
                        }
                        .onExitCommand { typed = state.address; addressFocused = false }
                        .accessibilityLabel("Address")
                    // requirement 13.1: the network's name and the host, always beside the address
                    Text(state.networkName.isEmpty ? "No network" : "\(state.networkName) · \(state.host)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .help("The network and the bridge this tab shows")
                        .accessibilityLabel(state.networkName.isEmpty ? "No network" : "Network \(state.networkName), host \(state.host)")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                // the unread messages (requirement 18.5.2): a count on the way to the messages view
                Button { openWindow(id: "messages") } label: {
                    Image(systemName: store.unread > 0 ? "envelope.badge" : "envelope")
                    if store.unread > 0 { Text("\(store.unread)").monospacedDigit() }
                }
                .help(store.unread > 0 ? "\(store.unread) unread messages" : "Messages")
                .accessibilityLabel(store.unread > 0 ? "Messages, \(store.unread) unread" : "Messages")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { store.tabs[tab]?.details.toggle() } label: { Image(systemName: "sidebar.right") }
                    .help("Show or hide details").accessibilityLabel("Details")
            }
        }
        .navigationTitle(state.title.isEmpty ? (state.address.isEmpty ? "New Tab" : state.address) : state.title)
        // the title names the window and its tab; the toolbar's room goes to the address and the network (13.1)
        .toolbar(removing: .title)
        .focusedSceneValue(\.tabId, tab)
        .background(WindowAccessor { w in
            if nextOpensWindow {
                nextOpensWindow = false
                w.tabbingMode = .disallowed
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { w.tabbingMode = .preferred }
            } else {
                w.tabbingMode = .preferred
            }
            // a link opened in a background tab: the window it came from goes back to the front
            if let back = store.refocus, back !== w {
                store.refocus = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { back.makeKeyAndOrderFront(nil) }
            }
        })
        .onAppear {
            if tab == 0 { tab = store.newTabId() }
            store.tabOpened(tab, window: tab)
            addressFocused = true
            if DevHooks.env["VIEWER_NETWORKS"] != nil && tab == 1 { openWindow(id: "networks") }
        }
        .onDisappear { store.tabClosed(tab) }
        .onChange(of: state.address) { _, new in if !addressFocused || typed.isEmpty { typed = new } }
        .onReceive(NotificationCenter.default.publisher(for: .focusAddress)) { n in
            if (n.object as? Int64) == tab { addressFocused = true }
        }
        // one window answers the core's open_tab: the one with the lowest tab id still open
        .onReceive(NotificationCenter.default.publisher(for: .openMessages)) { _ in
            if tab == store.tabs.keys.min() { openWindow(id: "messages") }
        }
        .onReceive(NotificationCenter.default.publisher(for: .openTab)) { n in
            guard tab != 0, tab == store.tabs.keys.min() else { return }
            if (n.object as? Bool) == true { nextOpensWindow = true }
            openWindow(id: "tab")
        }
        .alert("The viewer has stopped", isPresented: Binding(get: { store.coreEnded != nil }, set: { _ in })) {
            Button("Restart") { AppDelegate.restart() }
            Button("Stop", role: .cancel) { exit(0) }
        } message: {
            Text("The viewer's core has stopped and cannot go on. Restart opens the viewer again; Stop closes it.")
        }
    }
}

/// Find in page (requirement 13.1.4): the text of the current screen; matches are marked and the current one shown.
struct FindBar: View {
    @EnvironmentObject var store: Store
    let tab: Int64
    @FocusState private var focused: Bool

    var body: some View {
        let count = store.findMatches(tab).count
        let state = store.tabs[tab] ?? TabState()
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Find in page", text: Binding(get: { state.find }, set: { store.tabs[tab]?.find = $0; store.tabs[tab]?.findIndex = 0 }))
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .frame(maxWidth: 320)
                .onSubmit { store.findStep(tab, NSEvent.modifierFlags.contains(.shift) ? -1 : 1) }
                .onExitCommand { store.tabs[tab]?.finding = false }
                .accessibilityLabel("Find in page")
            Text(state.find.isEmpty ? "" : count == 0 ? "Not found" : "\(state.findIndex % count + 1) of \(count)")
                .font(.callout).foregroundStyle(.secondary).monospacedDigit()
            Button { store.findStep(tab, -1) } label: { Image(systemName: "chevron.up") }
                .disabled(count == 0).accessibilityLabel("Previous match")
            Button { store.findStep(tab, 1) } label: { Image(systemName: "chevron.down") }
                .disabled(count == 0).accessibilityLabel("Next match")
            Spacer()
            Button("Done") { store.tabs[tab]?.finding = false }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.bar)
        .onAppear { focused = true }
        .onReceive(NotificationCenter.default.publisher(for: .focusFind)) { n in if (n.object as? Int64) == tab { focused = true } }
    }
}

/// The details panel (requirements 13.1, 13.2): the network and its producer key's fingerprint, the host, the pass, the
/// page's language, and whether the page is a kept copy or came from an action.
struct DetailsPanel: View {
    let t: TabState
    let net: NetworkRow?

    var body: some View {
        ScrollView { content }.textSelection(.enabled)
    }

    var content: some View {
        VStack(alignment: .leading, spacing: 14) {
                Text("Network").font(.headline)
                row("Name", t.networkName.isEmpty ? "None" : t.networkName)
                if let net, !net.label.isEmpty { row("Label", net.label) }
                row("Host", t.host.isEmpty ? "—" : t.host)
                if let net {
                    row("Producer key", fingerprint(net.producerKey), mono: true)
                    row("Your key", net.pub.isEmpty ? "not made" : fingerprint(net.pub), mono: true)
                    row("Pass", passText(net))
                }
                if t.rendered {
                    Divider()
                    Text("Page").font(.headline)
                    row("Address", t.address)
                    row("Language", t.language.isEmpty ? "Not stated: the system language is assumed" : t.language)
                    if t.old { Text("An old copy, shown because the network could not be reached.").font(.callout) }
                    if t.action { Text("The result of an action: it is not asked for again.").font(.callout) }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder func row(_ label: String, _ value: String, mono: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(mono ? .system(.callout, design: .monospaced) : .callout).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    func passText(_ n: NetworkRow) -> String {
        switch n.state {
        case "ok": return "Valid until " + Date(timeIntervalSince1970: TimeInterval(n.exp)).formatted(date: .abbreviated, time: .omitted)
        case "expired": return "Expired"
        case "needs_new_pass": return "Needs a new pass"
        default: return "Needs a pass"
        }
    }
}

/// Settings (⌘,; requirement 13.1.6): the viewer-wide limits of section 11. Version 1 shows their starting values;
/// changing them is not offered yet. Settings of one network are in the network list window (section 18.6 holds
/// them, with messages).
struct SettingsView: View {
    var body: some View {
        Form {
            MessageSettingsSection()
            Section("Limits (requirement 11)") {
                LabeledContent("Commands in one reply", value: "2,000")
                LabeledContent("Nesting depth of a screen", value: "32")
                LabeledContent("Length of one text value", value: "64 KB")
                LabeledContent("Total image size", value: "5 MB")
                LabeledContent("Shortest timed refresh", value: "5 seconds")
                LabeledContent("Automatic requests for one render", value: "20")
                LabeledContent("Parts loading at once per tab", value: "4")
                LabeledContent("Longest time a reply is kept", value: "86,400 seconds")
                LabeledContent("Requests per second, per network", value: "10")
                LabeledContent("Requests in flight, per network", value: "2")
                LabeledContent("Back-off after a failure", value: "1 to 60 seconds")
                LabeledContent("Default port", value: "481")
            }
            Text("These are the starting values. Changing them is not offered in this version.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .padding(.vertical, 8)
    }
}

struct NoticeBar: View {
    let text: String
    let dismiss: () -> Void
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "info.circle").accessibilityHidden(true)
            Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Dismiss")
        }
        .padding(10)
        .background(.yellow.opacity(0.18))
        .accessibilityElement(children: .combine)
    }
}
