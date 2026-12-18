import SwiftUI

struct FoundFile: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let isDir: Bool
    let size: Int64
    let modified: Date?
    var name: String { url.lastPathComponent }
    var folder: String { url.deletingLastPathComponent().path }
}

final class FindBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _cancel = false
    private var _results: [FoundFile] = []
    private var _path = ""
    private var _scanned = 0
    func cancel() { lock.lock(); _cancel = true; lock.unlock() }
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return _cancel }
    func add(_ f: FoundFile) { lock.lock(); _results.append(f); lock.unlock() }
    func progress(_ p: String, _ n: Int) { lock.lock(); _path = p; _scanned = n; lock.unlock() }
    func drain() -> (new: [FoundFile], path: String, scanned: Int) {
        lock.lock(); defer { lock.unlock() }
        let r = _results; _results = []
        return (r, _path, _scanned)
    }
}

@MainActor
final class FindModel: ObservableObject {
    @Published var searchIn = "/"
    @Published var mask = "*.*"
    @Published var subfolders = true
    @Published var hidden = false
    @Published var results: [FoundFile] = []
    @Published var running = false
    @Published var selection: Set<UUID> = []
    @Published var statusText = ""
    @Published var focusMask = 0
    private var box: FindBox?
    private var timer: Timer?
    nonisolated static let limit = 20_000

    /// "*.jpg;*.png", "report*", "name" (plain text = contains). Several masks separated by ; , or space.
    /// As in Total Commander, "*.*" means everything, names without a dot included.
    nonisolated static func patterns(_ mask: String) -> [String] {
        mask.split(whereSeparator: { ";, ".contains($0) }).map(String.init).filter { !$0.isEmpty }.map {
            $0 == "*.*" ? "*" : $0.contains("*") || $0.contains("?") ? $0 : "*\($0)*"
        }
    }

    func start() {
        let pats = Self.patterns(mask.isEmpty ? "*" : mask)
        let root = URL(fileURLWithPath: (searchIn as NSString).expandingTildeInPath)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.path, isDirectory: &isDir), isDir.boolValue else {
            statusText = "Folder not found: \(searchIn)"; return
        }
        stop()
        results = []; selection = []; running = true; statusText = "Searching…"
        let b = FindBox(); box = b
        let sub = subfolders, hid = hidden
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pull() }
        }
        Task { [weak self] in
            await Task.detached(priority: .userInitiated) { Self.search(root, pats, sub, hid, b) }.value
            guard let self, self.box === b else { return }
            self.pull()
            self.timer?.invalidate(); self.timer = nil
            self.running = false
            self.statusText = (b.cancelled ? "Stopped — " : "Done — ") + "\(self.results.count.formatted()) found"
                + (self.results.count >= Self.limit ? " (limit reached)" : "")
        }
    }

    func stop() { box?.cancel(); timer?.invalidate(); timer = nil; running = false }

    private func pull() {
        guard let b = box else { return }
        let d = b.drain()
        if !d.new.isEmpty { results.append(contentsOf: d.new) }
        if running { statusText = "\(results.count.formatted()) found · \(d.scanned.formatted()) checked · \(d.path)" }
    }

    nonisolated private static func search(_ root: URL, _ pats: [String], _ sub: Bool, _ hid: Bool, _ box: FindBox) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        var opts: FileManager.DirectoryEnumerationOptions = hid ? [] : [.skipsHiddenFiles]
        if !sub { opts.insert(.skipsSubdirectoryDescendants) }
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: opts,
                                                      errorHandler: { _, _ in true }) else { return }
        var n = 0, found = 0
        for case let u as URL in en {
            n += 1
            if n % 300 == 0 { if box.cancelled { return }; box.progress(u.deletingLastPathComponent().path, n) }
            let name = u.lastPathComponent
            if pats.contains(where: { fnmatch($0, name, FNM_CASEFOLD) == 0 }) {
                let v = try? u.resourceValues(forKeys: Set(keys))
                box.add(FoundFile(url: u, isDir: v?.isDirectory == true, size: Int64(v?.fileSize ?? 0), modified: v?.contentModificationDate))
                found += 1
                if found >= limit { return }
            }
        }
    }

    func goTo(_ f: FoundFile) {
        let state = AppState.shared
        state.current.go(to: f.url.deletingLastPathComponent(), select: f.url)
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { !($0 is AuxWindow) && $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
    }
}

@MainActor
final class FindWindow {
    static let shared = FindWindow()
    private var window: AuxWindow?
    let model = FindModel()

    func open(folder: URL, otherFolder: URL) {
        if window == nil {
            let w = AuxWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 620),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Find Files"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: FindView(model: model, otherFolder: { AppState.shared.other.dir }, thisFolder: { AppState.shared.current.dir })
                .environmentObject(AppState.shared))
            w.center()
            window = w
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.model.stop() }
            }
        }
        model.searchIn = folder.path
        model.focusMask += 1
        window?.makeKeyAndOrderFront(nil)
    }
}

struct FindView: View {
    @ObservedObject var model: FindModel
    @EnvironmentObject var state: AppState
    let otherFolder: () -> URL
    let thisFolder: () -> URL
    @FocusState private var maskFocus: Bool
    private static let df: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "dd.MM.yyyy HH:mm"; return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Search in:").frame(width: 78, alignment: .trailing)
                TextField("Folder", text: $model.searchIn).textFieldStyle(.roundedBorder)
                button("Browse…") { browse() }
                button("Active panel") { model.searchIn = Archive.realFolder(thisFolder()).path }
                button("Other panel") { model.searchIn = Archive.realFolder(otherFolder()).path }
            }
            HStack(spacing: 8) {
                Text("Search for:").frame(width: 78, alignment: .trailing)
                TextField("", text: $model.mask, prompt: Text(verbatim: "*.jpg;*.png   report*   IMG_????.heic   or just part of a name"))
                    .textFieldStyle(.roundedBorder).focused($maskFocus)
                    .onSubmit { model.start() }
                button(model.running ? "Stop" : "Search") { model.running ? model.stop() : model.start() }
                    .keyboardShortcut(.defaultAction)
            }
            HStack(spacing: 16) {
                Spacer().frame(width: 78)
                Toggle("Subfolders", isOn: $model.subfolders)
                Toggle("Hidden files", isOn: $model.hidden)
                Text("*  any characters    ?  one character    ;  separates masks").font(tcFont(11)).foregroundColor(.secondary)
            }
            Table(model.results, selection: $model.selection) {
                TableColumn("Name") { f in
                    HStack(spacing: 5) {
                        Image(systemName: f.isDir ? "folder.fill" : "doc").foregroundColor(f.isDir ? .yellow : .secondary)
                        Text(f.name).lineLimit(1)
                    }
                }.width(min: 140, ideal: 220)
                TableColumn("Folder") { f in Text(f.folder).lineLimit(1).truncationMode(.head).foregroundColor(.secondary) }
                    .width(min: 160, ideal: 320)
                TableColumn("Size") { f in Text(f.isDir ? "" : formatSize(f.size)) }.width(70)
                TableColumn("Modified") { f in Text(f.modified.map { Self.df.string(from: $0) } ?? "").monospacedDigit() }.width(120)
            }
            .contextMenu(forSelectionType: UUID.self) { ids in
                if let f = first(ids) {
                    Button("Go to file") { model.goTo(f) }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([f.url]) }
                    Button("Copy path") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(f.url.path, forType: .string) }
                }
            } primaryAction: { ids in
                if let f = first(ids) { model.goTo(f) }
            }
            .card()
            HStack {
                Text(model.statusText).font(tcFont(11)).foregroundColor(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer()
                button("Go to file") { if let f = first(model.selection) { model.goTo(f) } }
                    .disabled(model.selection.isEmpty)
            }
        }
        .font(tcFont(state.fontSize))
        .modifier(CommanderChrome(title: "Find Files"))
        .frame(minWidth: 700, minHeight: 440)
        .onAppear { maskFocus = true }
        .onChange(of: model.focusMask) { _ in maskFocus = true }
        .onExitCommand { NSApp.keyWindow?.close() }
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(GlossButtonStyle(size: state.fontSize)).fixedSize()
    }

    private func first(_ ids: Set<UUID>) -> FoundFile? { model.results.first { ids.contains($0.id) } }

    private func browse() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false
        p.directoryURL = URL(fileURLWithPath: model.searchIn)
        if p.runModal() == .OK, let u = p.url { model.searchIn = u.path }
    }
}
