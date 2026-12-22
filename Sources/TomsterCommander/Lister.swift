import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// F3 (view) and F4 (edit): one small window per file. The viewer shows any file as text, as a hex dump or, for
/// pictures, as the picture; the editor changes plain-text files.

enum ListerMode: String, CaseIterable { case text = "Text", hex = "Hex", picture = "Picture" }

@MainActor
final class ListerModel: ObservableObject {
    static let hexPage = 256 * 1024
    static let textLimit = 4 * 1024 * 1024
    static let editLimit = 5 * 1024 * 1024

    let url: URL
    let editing: Bool
    let size: UInt64
    let isText: Bool
    let image: NSImage?
    @Published var mode: ListerMode = .hex
    @Published var content = ""
    @Published var token = 0                 // changes whenever `content` must be shown again
    @Published var offset: UInt64 = 0
    @Published var note = ""
    @Published var modified = false
    var encoding = String.Encoding.utf8
    weak var textView: NSTextView?

    init(url: URL, editing: Bool) {
        self.url = url
        self.editing = editing
        size = ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.uint64Value ?? 0
        isText = Self.looksLikeText(url)
        if !editing, UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
            image = NSImage(contentsOf: url)
        } else { image = nil }
        if editing { loadForEdit() }
        else if image != nil { mode = .picture }
        else if isText { show(.text) }
        else { show(.hex) }
    }

    /// No zero byte in the first 8 KB: treat it as text.
    static func looksLikeText(_ url: URL) -> Bool {
        let head = (try? FileHandle(forReadingFrom: url)).flatMap { h -> Data? in
            defer { try? h.close() }
            return try? h.read(upToCount: 8192)
        } ?? Data()
        return !head.contains(0)
    }

    var kind: String {
        if editing { return "Editing" }
        return mode.rawValue
    }

    func show(_ m: ListerMode) {
        mode = m
        switch m {
        case .text: loadText()
        case .hex: loadHex()
        case .picture:
            if let i = image { note = "\(Int(i.size.width)) × \(Int(i.size.height)) pixels" }
        }
    }

    private func read(at start: UInt64, count: Int) -> Data {
        guard let h = try? FileHandle(forReadingFrom: url) else { return Data() }
        defer { try? h.close() }
        try? h.seek(toOffset: start)
        return (try? h.read(upToCount: count)) ?? Data()
    }

    private func loadText() {
        let data = read(at: 0, count: Self.textLimit)
        content = String(decoding: data, as: UTF8.self)
        note = size > UInt64(Self.textLimit) ? "First \(Self.textLimit / 1024 / 1024) MB of \(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))" : ""
        token += 1
    }

    func loadHex() {
        let data = read(at: offset, count: Self.hexPage)
        var out = ""
        out.reserveCapacity(data.count * 4)
        let hex = Array("0123456789ABCDEF")
        var i = 0
        while i < data.count {
            let line = data[data.startIndex + i ..< min(data.endIndex, data.startIndex + i + 16)]
            out += String(format: "%08llX  ", offset + UInt64(i))
            var ascii = ""
            for (n, b) in line.enumerated() {
                out.append(hex[Int(b >> 4)]); out.append(hex[Int(b & 15)]); out += " "
                if n == 7 { out += " " }
                ascii.append(b >= 32 && b < 127 ? Character(UnicodeScalar(b)) : ".")
            }
            if line.count < 16 {
                for n in line.count..<16 { out += "   "; if n == 7 { out += " " } }
            }
            out += " |" + ascii + "|\n"
            i += 16
        }
        content = out
        let end = min(size, offset + UInt64(data.count))
        note = "\(offset)–\(end) of \(size) bytes"
        token += 1
    }

    var canPrev: Bool { offset > 0 }
    var canNext: Bool { offset + UInt64(Self.hexPage) < size }
    func page(_ dir: Int) {
        let step = UInt64(Self.hexPage)
        if dir > 0, canNext { offset += step } else if dir < 0 { offset = offset >= step ? offset - step : 0 }
        loadHex()
    }

    private func loadForEdit() {
        if size > UInt64(Self.editLimit) { note = "Too big to edit (over 5 MB)"; return }
        let data = read(at: 0, count: Self.editLimit)
        if let s = String(data: data, encoding: .utf8) { content = s; encoding = .utf8; note = "UTF-8" }
        else if let s = String(data: data, encoding: .windowsCP1250) { content = s; encoding = .windowsCP1250; note = "Windows-1250" }
        else { content = String(decoding: data, as: UTF8.self); note = "UTF-8" }
        token += 1
    }

    /// Writes the text back into the same file, in the encoding it was read with.
    func save() -> String? {
        guard editing, let tv = textView else { return nil }
        guard let data = tv.string.data(using: encoding) else { return "Cannot save these characters as \(note)" }
        do { try data.write(to: url) } catch { return error.localizedDescription }
        modified = false
        return nil
    }
}

// MARK: Text pane

struct ListerText: NSViewRepresentable {
    @ObservedObject var model: ListerModel
    let fontSize: Double
    let wrap: Bool

    func makeNSView(context: Context) -> NSScrollView {
        let sv = NSTextView.scrollableTextView()
        let tv = sv.documentView as! NSTextView
        tv.isEditable = model.editing
        tv.isSelectable = true
        tv.isRichText = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.backgroundColor = .white
        tv.textColor = .black
        tv.insertionPointColor = .black
        tv.textContainerInset = NSSize(width: 6, height: 6)
        tv.delegate = context.coordinator
        if !wrap {
            tv.isHorizontallyResizable = true
            tv.textContainer?.widthTracksTextView = false
            tv.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            sv.hasHorizontalScroller = true
        }
        model.textView = tv
        context.coordinator.apply(tv, model: model, fontSize: fontSize)
        return sv
    }

    func updateNSView(_ sv: NSScrollView, context: Context) {
        guard let tv = sv.documentView as? NSTextView else { return }
        model.textView = tv
        context.coordinator.apply(tv, model: model, fontSize: fontSize)
    }

    func makeCoordinator() -> Coord { Coord(model) }

    @MainActor final class Coord: NSObject, NSTextViewDelegate {
        let model: ListerModel
        private var shown = -1
        private var size = 0.0
        init(_ m: ListerModel) { model = m }

        func apply(_ tv: NSTextView, model: ListerModel, fontSize: Double) {
            if size != fontSize {
                size = fontSize
                tv.font = NSFont(name: "Menlo", size: fontSize) ?? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
            }
            if shown != model.token {
                shown = model.token
                tv.string = model.content
                tv.scrollToBeginningOfDocument(nil)
                tv.undoManager?.removeAllActions()
            }
        }

        nonisolated func textDidChange(_ n: Notification) {
            MainActor.assumeIsolated { if model.editing { model.modified = true } }
        }
    }
}

// MARK: Window content

struct ListerView: View {
    @ObservedObject var m: ListerModel
    @EnvironmentObject var state: AppState
    @State private var saveError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(m.url.path.replacingOccurrences(of: "/", with: "\\")).lineLimit(1).truncationMode(.head)
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: Int64(m.size), countStyle: .file))
            }
            .font(tcFont(state.fontSize))
            .foregroundColor(.white)
            .padding(.horizontal, 10).frame(height: state.fontSize * 2)
            .background(LinearGradient(colors: [Color(red: 0.38, green: 0.63, blue: 0.81), Color(red: 0.29, green: 0.53, blue: 0.72)],
                                       startPoint: .top, endPoint: .bottom))

            HStack(spacing: 8) {
                if m.editing {
                    Button("Save  ⌘S") { saveError = m.save() }
                        .buttonStyle(GlossButtonStyle(size: state.fontSize))
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(!m.modified)
                    if m.modified { Text("Changed").foregroundColor(.orange) }
                } else {
                    ForEach(ListerMode.allCases, id: \.self) { mode in
                        if mode == .text && !m.isText { EmptyView() }
                        else if mode == .picture && m.image == nil { EmptyView() }
                        else {
                            Button(mode.rawValue) { m.show(mode) }
                                .buttonStyle(GlossButtonStyle(size: state.fontSize))
                                .opacity(m.mode == mode ? 1 : 0.6)
                        }
                    }
                    if m.mode == .hex {
                        Button("◀ Previous") { m.page(-1) }.buttonStyle(GlossButtonStyle(size: state.fontSize)).disabled(!m.canPrev)
                        Button("Next ▶") { m.page(1) }.buttonStyle(GlossButtonStyle(size: state.fontSize)).disabled(!m.canNext)
                    }
                }
                Spacer()
            }
            .font(tcFont(state.fontSize))
            .padding(8)

            Divider().opacity(0.6)
            if !m.editing && m.mode == .picture, let img = m.image {
                ScrollView([.horizontal, .vertical]) {
                    Image(nsImage: img).resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(Color.white)
            } else {
                ListerText(model: m, fontSize: max(10, state.fontSize), wrap: m.mode == .text || m.editing)
                    .id(m.editing ? "edit" : m.mode.rawValue)
            }
            Divider().opacity(0.6)

            HStack {
                Text([saveError ?? "", m.note].filter { !$0.isEmpty }.joined(separator: "   |   "))
                    .foregroundColor(saveError == nil ? .secondary : .red)
                Spacer()
                Text(m.editing ? "Esc closes" : "Esc or F3 closes").foregroundColor(.secondary)
            }
            .font(tcFont(state.fontSize - 1))
            .padding(.horizontal, 10).frame(height: state.fontSize * 1.8)
        }
    }
}

// MARK: Windows

final class ListerWin: AuxWindow {
    var editing = false
    override func cancelOperation(_ sender: Any?) { performClose(nil) }
    override func sendEvent(_ e: NSEvent) {
        if e.type == .keyDown, e.keyCode == 99, !editing, !e.isARepeat { performClose(nil); return }     // F3 again closes the viewer
        super.sendEvent(e)
    }
}

@MainActor
final class ListerWindows: NSObject, NSWindowDelegate {
    static let shared = ListerWindows()
    private var models: [ObjectIdentifier: ListerModel] = [:]
    private var windows: [ObjectIdentifier: ListerWin] = [:]

    func open(_ url: URL, edit: Bool) {
        let m = ListerModel(url: url, editing: edit)
        let w = ListerWin(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.editing = edit
        w.title = url.lastPathComponent + (edit ? " — Edit" : " — View")
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.contentView = NSHostingView(rootView: ListerView(m: m).environmentObject(AppState.shared))
        w.center()
        let n = CGFloat(windows.count % 6) * 24
        w.setFrameOrigin(NSPoint(x: w.frame.minX + n, y: w.frame.minY - n))
        models[ObjectIdentifier(w)] = m
        windows[ObjectIdentifier(w)] = w
        w.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let m = models[ObjectIdentifier(sender)], m.editing, m.modified else { return true }
        let a = NSAlert()
        a.messageText = "Save changes to “\(m.url.lastPathComponent)”?"
        a.addButton(withTitle: "Save")
        a.addButton(withTitle: "Don't Save")
        a.addButton(withTitle: "Cancel")
        switch a.runModal() {
        case .alertFirstButtonReturn:
            if let err = m.save() {
                let e = NSAlert(); e.messageText = "Cannot save"; e.informativeText = err; e.runModal()
                return false
            }
            return true
        case .alertSecondButtonReturn: return true
        default: return false
        }
    }

    func windowWillClose(_ n: Notification) {
        guard let w = n.object as? NSWindow else { return }
        let id = ObjectIdentifier(w)
        DispatchQueue.main.async { [weak self] in self?.models[id] = nil; self?.windows[id] = nil }
    }
}

extension AppState {
    /// F3 / F4 on the file under the cursor.
    func lister(edit: Bool) {
        guard let it = current.selectedItem, !it.isParent else { return }
        if it.isDir { status = edit ? "F4 edits files, not folders" : "F3 shows files, not folders — Space shows a folder's size"; return }
        if Archive.isInside(it.url) || Phone.isPhone(it.url) { status = "Copy the file to this Mac first (F5), then open it"; return }
        if edit {
            let size = ((try? FileManager.default.attributesOfItem(atPath: it.url.path))?[.size] as? NSNumber)?.uint64Value ?? 0
            if size > UInt64(ListerModel.editLimit) { status = "Too big to edit (over 5 MB) — F3 can view it"; return }
            if !ListerModel.looksLikeText(it.url) { status = "Cannot edit a binary file — F3 shows it"; return }
        }
        ListerWindows.shared.open(it.url, edit: edit)
    }
}
