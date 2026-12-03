// Drawing a render (requirements 6.9, 10): every item becomes a standard SwiftUI control, so VoiceOver, keyboard
// navigation, dark mode and the system text size work with no effort from the author. A region is one view whose identity
// is (tab, region) (HI-4). The person's acts go back to the core by `item` (host-interface 5.2).
import SwiftUI
import AppKit

/// Links inside text open this scheme; the host turns it into a `follow` event and never opens it.
let itemScheme = "tempus-item"

struct RenderView: View {
    @EnvironmentObject var store: Store
    let tab: Int64

    var body: some View {
        let state = store.tabs[tab] ?? TabState()
        if !state.rendered {
            VStack(spacing: 8) {
                Text("Type a tempus:// address above.").font(.title3)
                if store.networks.isEmpty {
                    Text("A network must be added first: File > Import Network or Pass.").foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if state.old {
                        Label("An old copy: the network could not be reached.", systemImage: "clock.arrow.circlepath")
                            .foregroundStyle(.secondary).padding(.bottom, 8)
                    }
                    RegionView(tab: tab, name: "main")
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .textSelection(.enabled)
            .environment(\.openURL, OpenURLAction { url in
                if url.scheme == itemScheme, let item = Int64(url.host() ?? "") {
                    CoreLink.shared.push("follow", ["tab": .int(tab), "item": .int(item)])
                }
                return .handled
            })
        }
    }
}

struct RegionView: View {
    @EnvironmentObject var store: Store
    let tab: Int64
    let name: String

    var body: some View {
        let items = store.tabs[tab]?.regions[name] ?? []
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                ItemView(tab: tab, region: name, item: item)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id("\(tab)/\(name)")
    }
}

func attributed(_ runs: [Run]) -> AttributedString {
    var out = AttributedString()
    for r in runs {
        switch r {
        case .plain(let t): out += AttributedString(t)
        case .emph(let t):
            var a = AttributedString(t); a.inlinePresentationIntent = .emphasized; out += a
        case .strong(let t):
            var a = AttributedString(t); a.inlinePresentationIntent = .stronglyEmphasized; out += a
        case .code(let t):
            var a = AttributedString(t); a.inlinePresentationIntent = .code; out += a
        case .link(let text, _, let item):
            var a = AttributedString(text)
            a.link = URL(string: "\(itemScheme)://\(item)")
            out += a
        }
    }
    return out
}

struct ItemView: View {
    let tab: Int64
    let region: String
    let item: Item

    var body: some View {
        switch item {
        case .heading(let level, let text):
            Text(text)
                .font(headingFont(level))
                .padding(.top, level <= 2 ? 6 : 2)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(headingLevel(level))
        case .paragraph(let runs):
            Text(attributed(runs)).fixedSize(horizontal: false, vertical: true)
        case .list(let items, let ordered):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, runs in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(ordered ? "\(i + 1)." : "•").monospacedDigit().accessibilityHidden(true)
                        Text(attributed(runs)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        case .quotation(let runs, let cite):
            VStack(alignment: .leading, spacing: 4) {
                Text(attributed(runs)).italic().fixedSize(horizontal: false, vertical: true)
                if !cite.isEmpty { Text("— \(cite)").foregroundStyle(.secondary) }
            }
            .padding(.leading, 12)
            .overlay(alignment: .leading) { Rectangle().fill(.tertiary).frame(width: 3) }
        case .preformatted(let text):
            ScrollView(.horizontal) {
                Text(text).font(.system(.body, design: .monospaced)).fixedSize()
            }
            .padding(8)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
        case .rule:
            Divider()
        case .linkBlock(let text, let to, let item):
            Button(text) { CoreLink.shared.push("follow", ["tab": .int(tab), "item": .int(item)]) }
                .buttonStyle(.link)
                .help(to)
        case .table(let caption, let columns, let rows):
            TableItem(caption: caption, columns: columns, rows: rows)
        case .image(let alt, let width, let height, let image, let state, let data):
            ImageItem(tab: tab, alt: alt, width: width, height: height, image: image, state: state, data: data)
        case .button(let label, let item):
            Button(label) { CoreLink.shared.push("press", ["tab": .int(tab), "item": .int(item)]) }
        case .form(let fields, let label, let item):
            FormItem(tab: tab, fields: fields, label: label, item: item)
        case .region(let name):
            RegionView(tab: tab, name: name)
        case .loading:
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Loading").foregroundStyle(.secondary) }
        case .failed(let retry):
            HStack(spacing: 8) {
                Label("Could not be fetched", systemImage: "exclamationmark.triangle")
                if retry {
                    Button("Try Again") { CoreLink.shared.push("retry", ["tab": .int(tab), "region": .text(region)]) }
                }
            }
        case .note(let text):
            Label(text, systemImage: "info.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    func headingFont(_ level: Int) -> Font {
        switch level { case 1: return .largeTitle; case 2: return .title; case 3: return .title2; case 4: return .title3; case 5: return .headline; default: return .subheadline }
    }

    func headingLevel(_ level: Int) -> AccessibilityHeadingLevel {
        switch level { case 1: return .h1; case 2: return .h2; case 3: return .h3; case 4: return .h4; case 5: return .h5; default: return .h6 }
    }
}

/// An image (vocabulary 6, host-interface 7.3): its bytes came whole in the item or in parts kept by the host. Only PNG
/// and JPEG, recognised by their first bytes, are shown; anything else, or bytes that do not decode, shows "could not be
/// shown" with the description (the host's one display decision). The image is scaled to fit the stated size.
struct ImageItem: View {
    let tab: Int64
    let alt: String
    let width: Int
    let height: Int
    let image: Int64
    let state: ImageState
    let data: [UInt8]

    var body: some View {
        Group {
            if state == .ready, let picture = decoded {
                Image(nsImage: picture).resizable().scaledToFit()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 4).fill(.quaternary.opacity(0.4))
                    VStack(spacing: 4) {
                        switch state {
                        case .loading: ProgressView().controlSize(.small)
                        case .too_large: Text("Too large").font(.caption)
                        case .failed: Text("Could not be fetched").font(.caption)
                        case .ready: Text("Could not be shown").font(.caption)
                        }
                        Text(alt).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding(6)
                }
            }
        }
        .frame(width: CGFloat(width), height: CGFloat(height))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(alt)
        .accessibilityAddTraits(.isImage)
    }

    var decoded: NSImage? {
        let bytes = data.isEmpty ? ImageStore.shared.bytes(tab: tab, image: image) : data
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        let jpeg: [UInt8] = [0xFF, 0xD8, 0xFF]
        guard bytes.starts(with: png) || bytes.starts(with: jpeg) else { return nil }
        return NSImage(data: Data(bytes))
    }
}

struct TableItem: View {
    let caption: String
    let columns: [String]
    let rows: [[String]]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(caption).font(.headline)
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                    GridRow {
                        ForEach(Array(columns.enumerated()), id: \.offset) { _, c in Text(c).bold() }
                    }
                    Divider()
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in Text(cell) }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(caption)
    }
}

/// A form keeps its values in the view; on submit they go to the core in form order (vocabulary 5.5). The first edit of
/// a field since it was drawn is reported (`edited`), so the core stops refreshing the region (requirement 9.3).
struct FormItem: View {
    let tab: Int64
    let fields: [Field]
    let label: String
    let item: Int64
    @State private var values: [String] = []
    @State private var told = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(fields.enumerated()), id: \.offset) { i, f in
                fieldView(i, f)
            }
            Button(label) { submit() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(10)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
        .onAppear { if values.count != fields.count { values = fields.map(\.initial) } }
        .onChange(of: fields) { _, new in values = new.map(\.initial); told = false }
    }

    func binding(_ i: Int) -> Binding<String> {
        Binding(get: { i < values.count ? values[i] : "" }, set: { v in
            if i < values.count, values[i] != v {
                values[i] = v
                if !told { told = true; CoreLink.shared.push("edited", ["tab": .int(tab), "item": .int(item)]) }
            }
        })
    }

    @ViewBuilder func fieldView(_ i: Int, _ f: Field) -> some View {
        switch f {
        case .text(_, let label, _):
            TextField(label, text: binding(i)).textFieldStyle(.roundedBorder).onSubmit { if i == fields.count - 1 { submit() } }
        case .choice(_, let label, let options, _):
            Picker(label, selection: binding(i)) {
                Text("—").tag("")
                ForEach(Array(options.enumerated()), id: \.offset) { _, o in Text(o.label).tag(o.value) }
            }
        case .tick(_, let label, _):
            Toggle(label, isOn: Binding(get: { binding(i).wrappedValue == "true" }, set: { binding(i).wrappedValue = $0 ? "true" : "false" }))
        }
    }

    func submit() {
        CoreLink.shared.push("submit", ["tab": .int(tab), "item": .int(item), "values": .list(values.map { V.text($0) })])
    }
}
