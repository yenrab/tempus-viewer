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
    }
}

struct ViewerCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.tabId) private var tabId
    @ObservedObject private var store = Store.shared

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
            Button("Import Network or Pass…") { HostNetworks.shared.chooseFile() }
                .keyboardShortcut("o")
        }
        // shell/menus-v1.md: Reload ⌘R (View), Back ⌘[ and Forward ⌘] (History)
        CommandGroup(before: .toolbar) {
            Button("Reload Page") { if let t = tabId { store.act("reload", t) } }
                .keyboardShortcut("r")
                .disabled(tabId.map { store.tabs[$0]?.rendered != true } ?? true)
            Divider()
        }
        CommandMenu("History") {
            Button("Back") { if let t = tabId { store.act("back", t) } }
                .keyboardShortcut("[")
                .disabled(tabId.map { store.tabs[$0]?.back != true } ?? true)
            Button("Forward") { if let t = tabId { store.act("forward", t) } }
                .keyboardShortcut("]")
                .disabled(tabId.map { store.tabs[$0]?.forward != true } ?? true)
        }
    }
}

extension Notification.Name {
    static let focusAddress = Notification.Name("viewer.focusAddress")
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

/// One tab: its address bar and its render.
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
            RenderView(tab: tab)
        }
        .frame(minWidth: 480, minHeight: 320)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { store.act("back", tab) } label: { Image(systemName: "chevron.left") }
                    .disabled(!state.back).help("Back").accessibilityLabel("Back")
                Button { store.act("forward", tab) } label: { Image(systemName: "chevron.right") }
                    .disabled(!state.forward).help("Forward").accessibilityLabel("Forward")
                Button { store.act("reload", tab) } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(!state.rendered).help("Reload").accessibilityLabel("Reload")
            }
            ToolbarItem(placement: .principal) {
                TextField("tempus:// address", text: $typed)
                    .textFieldStyle(.roundedBorder)
                    .focused($addressFocused)
                    .frame(minWidth: 240, idealWidth: 400, maxWidth: 520)
                    .onSubmit { store.go(tab, typed) }
                    .onExitCommand { typed = state.address; addressFocused = false }
                    .accessibilityLabel("Address")
            }
            ToolbarItem(placement: .automatic) {
                Text(state.networkName.isEmpty ? " " : "\(state.networkName) · \(state.host)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(minWidth: 120, alignment: .trailing)
                    .help("The network and the bridge this tab shows")
            }
        }
        .navigationTitle(state.title.isEmpty ? (state.address.isEmpty ? "New Tab" : state.address) : state.title)
        .focusedSceneValue(\.tabId, tab)
        .background(WindowAccessor { w in
            if nextOpensWindow {
                nextOpensWindow = false
                w.tabbingMode = .disallowed
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { w.tabbingMode = .preferred }
            } else {
                w.tabbingMode = .preferred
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
