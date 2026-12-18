import SwiftUI
import UniformTypeIdentifiers

// MARK: Categories

enum Cat: Int, CaseIterable {
    case photos, videos, music, programs, documents, archives, other
    var name: String { ["Photos", "Videos", "Music", "Programs", "Documents", "Archives", "Other"][rawValue] }
    var color: Color {
        switch self {
        case .photos: return Color(red: 0.36, green: 0.68, blue: 0.40)
        case .videos: return Color(red: 0.66, green: 0.42, blue: 0.78)
        case .music: return Color(red: 0.93, green: 0.55, blue: 0.30)
        case .programs: return Color(red: 0.30, green: 0.55, blue: 0.80)
        case .documents: return Color(red: 0.28, green: 0.68, blue: 0.70)
        case .archives: return Color(red: 0.70, green: 0.55, blue: 0.38)
        case .other: return Color(red: 0.62, green: 0.62, blue: 0.64)
        }
    }

    static func of(_ url: URL, isPackage: Bool = false) -> Cat {
        let ext = url.pathExtension.lowercased()
        if ext == "app" || ext == "pkg" || ext == "framework" || ext == "dylib" || ext == "exe" || ext == "msi" { return .programs }
        if ext == "photoslibrary" { return .photos }
        if ext == "dmg" || ext == "iso" { return .archives }
        guard let t = UTType(filenameExtension: ext) else { return .other }
        if t.conforms(to: .image) { return .photos }
        if t.conforms(to: .movie) || t.conforms(to: .video) { return .videos }
        if t.conforms(to: .audio) { return .music }
        if t.conforms(to: .archive) { return .archives }
        if t.conforms(to: .executable) { return .programs }
        if t.conforms(to: .pdf) || t.conforms(to: .text) || t.conforms(to: .spreadsheet) || t.conforms(to: .presentation)
            || t.conforms(to: .content) && !t.conforms(to: .data) { return .documents }
        if ["doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "rtf", "epub", "odt", "ods"].contains(ext) { return .documents }
        return .other
    }
}

// MARK: Tree

struct BigFile { let name: String; let path: String; let size: Int64 }

final class DNode {
    let name: String
    let url: URL
    var isDir: Bool
    var isRest = false              // "N smaller files" / "N more items"
    var size: Int64 = 0
    var cat: Cat = .other
    var catBytes = [Int64](repeating: 0, count: Cat.allCases.count)
    var children: [DNode] = []
    var top: [BigFile] = []         // biggest files in this subtree
    var count = 0                   // files in subtree
    weak var parent: DNode?
    let id = UUID()

    init(name: String, url: URL, isDir: Bool) { self.name = name; self.url = url; self.isDir = isDir }

    var dominant: Cat {
        if !isDir { return cat }
        let i = catBytes.indices.max { catBytes[$0] < catBytes[$1] } ?? Cat.other.rawValue
        return Cat(rawValue: i) ?? .other
    }
}

final class ScanBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _files = 0, _bytes: Int64 = 0, _path = "", _cancel = false
    func add(_ b: Int64) { lock.lock(); _files += 1; _bytes += b; lock.unlock() }
    func setPath(_ p: String) { lock.lock(); _path = p; lock.unlock() }
    func cancel() { lock.lock(); _cancel = true; lock.unlock() }
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return _cancel }
    var state: (Int, Int64, String) { lock.lock(); defer { lock.unlock() }; return (_files, _bytes, _path) }
}

enum DiskScanner {
    static let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .totalFileAllocatedSizeKey, .fileSizeKey]
    static let skip: Set<String> = ["/System/Volumes", "/Volumes", "/dev", "/.Spotlight-V100", "/.fseventsd", "/private/var/vm", "/.vol", "/cores"]

    /// Scans one drive. Other drives are never counted: /Volumes is skipped.
    static func scan(_ url: URL, name: String, box: ScanBox) -> DNode {
        let root = DNode(name: name, url: url, isDir: true)
        walk(root, box)
        return root
    }

    /// Size of a package or odd item without keeping its insides.
    private static func plainSize(_ url: URL, _ box: ScanBox) -> Int64 {
        var total: Int64 = 0
        guard let en = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileSizeKey], options: []) else { return 0 }
        var n = 0
        for case let u as URL in en {
            n += 1; if n % 500 == 0, box.cancelled { break }
            let v = try? u.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
            let s = Int64(v?.totalFileAllocatedSize ?? v?.fileSize ?? 0)
            total += s
        }
        return total
    }

    private static func walk(_ node: DNode, _ box: ScanBox) {
        if box.cancelled { return }
        box.setPath(node.url.path)
        guard let urls = try? FileManager.default.contentsOfDirectory(at: node.url, includingPropertiesForKeys: keys, options: []) else { return }
        var files: [DNode] = []
        var dirs: [DNode] = []
        for u in urls {
            if skip.contains(u.path) { continue }
            guard let v = try? u.resourceValues(forKeys: Set(keys)) else { continue }
            if v.isSymbolicLink == true { continue }
            let size = Int64(v.totalFileAllocatedSize ?? v.fileSize ?? 0)
            if v.isDirectory == true && v.isPackage != true {
                let d = DNode(name: u.lastPathComponent, url: u, isDir: true)
                d.parent = node
                walk(d, box)
                dirs.append(d)
            } else {
                let isPkg = v.isDirectory == true
                let f = DNode(name: u.lastPathComponent, url: u, isDir: false)
                f.size = isPkg ? plainSize(u, box) : size
                f.cat = Cat.of(u, isPackage: isPkg)
                f.catBytes[f.cat.rawValue] = f.size
                f.count = 1
                f.top = [BigFile(name: f.name, path: u.path, size: f.size)]
                f.parent = node
                box.add(f.size)
                files.append(f)
            }
        }
        // Keep the 40 biggest files and folders over 1 MB; the rest becomes one aggregated block.
        files.sort { $0.size > $1.size }
        let keepFiles = Array(files.prefix(40))
        let restFiles = files.dropFirst(40)
        let keepDirs = dirs.filter { $0.size >= 1_000_000 }
        let smallDirs = dirs.filter { $0.size < 1_000_000 }
        var kids = keepFiles + keepDirs
        var restBytes: Int64 = 0, restCount = 0
        var restCat = [Int64](repeating: 0, count: Cat.allCases.count)
        for f in restFiles { restBytes += f.size; restCount += 1; for i in restCat.indices { restCat[i] += f.catBytes[i] } }
        for d in smallDirs { restBytes += d.size; restCount += d.count; for i in restCat.indices { restCat[i] += d.catBytes[i] } }
        if restBytes > 0 {
            let r = DNode(name: "\(restCount) smaller files", url: node.url, isDir: false)
            r.isRest = true; r.size = restBytes; r.count = restCount; r.catBytes = restCat; r.parent = node
            r.cat = Cat(rawValue: restCat.indices.max { restCat[$0] < restCat[$1] } ?? 6) ?? .other
            kids.append(r)
        }
        kids.sort { $0.size > $1.size }
        node.children = kids
        var top: [BigFile] = []
        for k in files.prefix(5) + dirs { top += k.top }
        node.top = Array(top.sorted { $0.size > $1.size }.prefix(8))
        for k in files + dirs { node.size += k.size; node.count += k.count; for i in node.catBytes.indices { node.catBytes[i] += k.catBytes[i] } }
    }
}

// MARK: Treemap layout

struct Tile { let node: DNode; let rect: CGRect; let depth: Int }

enum Treemap {
    static func squarify(_ sizes: [Double], in r: CGRect) -> [CGRect] {
        var out: [CGRect] = []
        var rect = r
        var i = 0
        let total = sizes.reduce(0, +)
        guard total > 0, r.width > 0, r.height > 0 else { return sizes.map { _ in .zero } }
        let scale = Double(r.width * r.height) / total
        let areas = sizes.map { $0 * scale }
        while i < areas.count {
            let short = Double(min(rect.width, rect.height))
            var row: [Double] = [areas[i]]
            var j = i + 1
            func worst(_ row: [Double]) -> Double {
                let s = row.reduce(0, +), mx = row.max()!, mn = row.min()!
                return max(short * short * mx / (s * s), s * s / (short * short * mn))
            }
            while j < areas.count {
                let next = row + [areas[j]]
                if worst(next) <= worst(row) { row = next; j += 1 } else { break }
            }
            let s = row.reduce(0, +)
            let thick = CGFloat(s / short)
            var pos: CGFloat = 0
            let horizontal = rect.width >= rect.height      // row is a column on the left
            for a in row {
                let len = CGFloat(a / s * short)
                if horizontal { out.append(CGRect(x: rect.minX, y: rect.minY + pos, width: thick, height: len)) }
                else { out.append(CGRect(x: rect.minX + pos, y: rect.minY, width: len, height: thick)) }
                pos += len
            }
            if horizontal { rect = CGRect(x: rect.minX + thick, y: rect.minY, width: max(0, rect.width - thick), height: rect.height) }
            else { rect = CGRect(x: rect.minX, y: rect.minY + thick, width: rect.width, height: max(0, rect.height - thick)) }
            i = j
        }
        return out
    }

    static func layout(_ node: DNode, _ rect: CGRect, depth: Int = 0, maxDepth: Int = 2) -> [Tile] {
        var kids = node.children.filter { $0.size > 0 }
        if kids.count > 70 {
            let tail = kids[70...]
            let rest = DNode(name: "\(tail.count) more items", url: node.url, isDir: false)
            rest.isRest = true; rest.size = tail.reduce(0) { $0 + $1.size }; rest.cat = .other
            kids = Array(kids[..<70]) + [rest]
        }
        let rects = squarify(kids.map { Double($0.size) }, in: rect)
        var tiles: [Tile] = []
        for (k, r) in zip(kids, rects) {
            let t = r.insetBy(dx: 0.5, dy: 0.5)
            guard t.width > 1, t.height > 1 else { continue }
            tiles.append(Tile(node: k, rect: t, depth: depth))
            if k.isDir, depth < maxDepth, t.width > 80, t.height > 54 {
                let inner = CGRect(x: t.minX + 2, y: t.minY + 17, width: t.width - 4, height: t.height - 19)
                tiles += layout(k, inner, depth: depth + 1, maxDepth: maxDepth)
            }
        }
        return tiles
    }
}

// MARK: Model

@MainActor
final class AnalyzerModel: ObservableObject {
    @Published var root: DNode?
    @Published var current: DNode?
    @Published var scanning = false
    @Published var files = 0
    @Published var bytes: Int64 = 0
    @Published var path = ""
    @Published var drive: Volume?         // nothing is scanned until a drive is picked
    var driveURL: URL { drive?.url ?? URL(fileURLWithPath: "/") }
    private var box: ScanBox?
    private var timer: Timer?

    /// Back to the choice of drive.
    func reset() {
        stop()
        drive = nil; root = nil; current = nil
    }

    func scan(_ v: Volume) {
        drive = v
        run()
    }

    func run() {
        guard let drive else { return }
        box?.cancel()
        let target = drive.url, name = drive.name
        let b = ScanBox(); box = b
        root = nil; current = nil; scanning = true; files = 0; bytes = 0
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let b = self.box else { return }
                let s = b.state; self.files = s.0; self.bytes = s.1; self.path = s.2
            }
        }
        Task { [weak self] in
            let node = await Task.detached(priority: .userInitiated) { DiskScanner.scan(target, name: name, box: b) }.value
            guard let self, !b.cancelled else { return }
            self.timer?.invalidate(); self.timer = nil
            self.root = node; self.current = node; self.scanning = false
        }
    }

    func stop() { box?.cancel(); timer?.invalidate(); timer = nil; scanning = false }
}

// MARK: Window

final class AuxWindow: NSWindow {}

@MainActor
final class AnalyzerWindow {
    static let shared = AnalyzerWindow()
    private var window: AuxWindow?
    let model = AnalyzerModel()

    func open() {
        if window == nil {
            let w = AuxWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 700),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Disk Analyzer"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: AnalyzerView(model: model).environmentObject(AppState.shared))
            w.center()
            window = w
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.model.stop() }
            }
        }
        if !model.scanning { model.reset() }
        window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: View

struct AnalyzerView: View {
    @ObservedObject var model: AnalyzerModel
    @EnvironmentObject var state: AppState
    @State private var hover: DNode?

    var body: some View {
        VStack(spacing: 8) {
            topBar
            if model.drive == nil {
                VStack(spacing: 14) {
                    Text("Which drive?").font(tcFont(18, bold: true))
                    ForEach(state.volumes) { v in
                        Button { model.scan(v) } label: {
                            Label(v.name, systemImage: v.ejectable ? "externaldrive.fill" : "internaldrive.fill").frame(width: 240)
                        }
                        .buttonStyle(GlossButtonStyle(size: state.fontSize + 2)).fixedSize()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).card(radius: 12)
            } else if model.scanning || model.current == nil {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Scanning… \(model.files.formatted()) files · \(formatSize(model.bytes))").font(tcFont(13))
                    Text(model.path).font(tcFont(11)).foregroundColor(.secondary).lineLimit(1).truncationMode(.head).frame(maxWidth: 600)
                    Text("Folders macOS protects need Full Disk Access to be counted.").font(tcFont(11)).foregroundColor(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).card(radius: 12)
            } else if let cur = model.current {
                VStack(spacing: 0) {
                    legend(cur)
                    TreemapView(node: cur, hover: $hover, onOpen: { n in
                        if n.isDir, !n.children.isEmpty { model.current = n }
                    })
                    .padding(8)
                }
                .background(Color.white)
                .card(radius: 12)
                infoPanel(hover ?? cur).card(radius: 12)
            }
        }
        .font(tcFont(state.fontSize))
        .modifier(CommanderChrome(title: "Disk Analyzer"))
        .frame(minWidth: 720, minHeight: 520)
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            if model.drive != nil {
                ForEach(state.volumes) { driveButton($0) }
            }
            button("▲ Up") { model.current = model.current?.parent }
                .disabled(model.current?.parent == nil || model.scanning).help("Up one level, as far as the top of the drive")
            if let cur = model.current {
                Text(crumbs(cur)).lineLimit(1).truncationMode(.head)
            }
            Spacer()
            if let cur = model.current, cur.isDir {
                button("Show in panel") {
                    state.current.go(to: cur.url)
                    NSApp.activate(ignoringOtherApps: true)
                    NSApp.windows.first { !($0 is AuxWindow) && $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
                }
            }
            button("Scan again") { model.run() }.disabled(model.scanning || model.drive == nil)
        }
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(GlossButtonStyle(size: state.fontSize)).fixedSize()
    }

    /// The chosen drive is shown filled in the Commander's blue, like in the drive bar.
    @ViewBuilder private func driveButton(_ v: Volume) -> some View {
        if model.drive?.id == v.id {
            Text(v.name).font(tcFont(state.fontSize)).foregroundColor(.white)
                .padding(.vertical, 6).padding(.horizontal, 10)
                .background(RoundedRectangle(cornerRadius: 7).fill(tcBlue))
        } else {
            button(v.name) { model.scan(v) }
        }
    }

    private func crumbs(_ n: DNode) -> String {
        var parts: [String] = []; var x: DNode? = n
        while let c = x { parts.append(c.name); x = c.parent }
        return parts.reversed().joined(separator: " › ")
    }

    private func legend(_ cur: DNode) -> some View {
        let total = max(1, cur.size)
        return VStack(spacing: 6) {
            GeometryReader { g in
                HStack(spacing: 1) {
                    ForEach(Cat.allCases, id: \.rawValue) { c in
                        let b = cur.catBytes[c.rawValue]
                        if b > 0 {
                            Rectangle().fill(c.color).frame(width: max(2, g.size.width * CGFloat(Double(b) / Double(total))))
                        }
                    }
                }
            }
            .frame(height: 10).clipShape(RoundedRectangle(cornerRadius: 3))
            HStack(alignment: .top, spacing: 16) {
                ForEach(Cat.allCases, id: \.rawValue) { c in
                    let b = cur.catBytes[c.rawValue]
                    if b > 0 {
                        stat(c.name, "\(formatSize(b)) · \(Int((Double(b) / Double(total) * 100).rounded()))%", c.color)
                    }
                }
                Spacer(minLength: 0)
                stat("Total", "\(formatSize(cur.size)) · \(cur.count.formatted()) files", nil)
            }
            if let sp = volumeSpace(model.driveURL) {
                Text("Drive: \(formatSize(sp.total - sp.free)) used of \(formatSize(sp.total)) · \(formatSize(sp.free)) free")
                    .font(tcFont(11)).foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 10).padding(.top, 8)
    }

    private func stat(_ name: String, _ value: String, _ color: Color?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                if let color { Circle().fill(color).frame(width: 8, height: 8) }
                Text(name).font(tcFont(12, bold: true))
            }
            Text(value).font(tcFont(12)).foregroundColor(.secondary).padding(.leading, color == nil ? 0 : 12)
        }
        .lineLimit(1).fixedSize()
    }

    private func infoPanel(_ n: DNode) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Circle().fill(n.dominant.color).frame(width: 9, height: 9)
                Text(n.isRest ? n.name : n.url.path).font(tcFont(12, bold: true)).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text("\(formatSize(n.size)) · \(n.dominant.name)").font(tcFont(12))
            }
            if n.isDir, !n.top.isEmpty {
                Text("Biggest files:").font(tcFont(11)).foregroundColor(.secondary)
                ForEach(Array(n.top.prefix(4).enumerated()), id: \.offset) { _, f in
                    HStack {
                        Text(f.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(formatSize(f.size))
                    }.font(tcFont(11))
                }
            } else if !n.isDir && !n.isRest {
                Text("File").font(tcFont(11)).foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12).frame(height: 156, alignment: .top).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TreemapView: View {
    let node: DNode
    @Binding var hover: DNode?
    let onOpen: (DNode) -> Void

    var body: some View {
        GeometryReader { geo in
            let tiles = Treemap.layout(node, CGRect(origin: .zero, size: geo.size))
            Canvas { ctx, size in
                for t in tiles {
                    let isHover = hover?.id == t.node.id
                    let base = t.node.dominant.color
                    let r = Path(roundedRect: t.rect, cornerRadius: 2)
                    let shade: Double = t.node.isDir ? (t.depth == 0 ? 0.55 : 0.72) : (t.depth == 0 ? 0.95 : 0.88)
                    ctx.fill(r, with: .color(base.opacity(isHover ? 1 : shade)))
                    ctx.stroke(r, with: .color(.white.opacity(0.9)), lineWidth: isHover ? 2 : 1)
                    label(&ctx, t)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hover = tiles.last { $0.rect.contains(p) }?.node
                case .ended: hover = nil
                }
            }
            .onTapGesture { p in
                if let n = tiles.last(where: { $0.rect.contains(p) })?.node { onOpen(n) }
            }
        }
    }

    private func label(_ ctx: inout GraphicsContext, _ t: Tile) {
        let r = t.rect
        guard r.width > 46, r.height > 15 else { return }
        var c = ctx
        c.clip(to: Path(r))
        let maxChars = max(3, Int((r.width - 8) / 6.3))
        func cut(_ s: String) -> String { s.count > maxChars ? String(s.prefix(maxChars - 1)) + "…" : s }
        let isHeader = t.node.isDir && r.width > 80 && r.height > 54
        let title = cut(isHeader ? "\(t.node.name)  \(formatSize(t.node.size))" : t.node.name)
        c.draw(Text(title).font(.custom("Tahoma", size: 11)).foregroundColor(isHeader ? .black.opacity(0.8) : .white),
               at: CGPoint(x: r.minX + 4, y: r.minY + 3), anchor: .topLeading)
        if !isHeader, r.height > 32 {
            c.draw(Text(formatSize(t.node.size)).font(.custom("Tahoma", size: 10)).foregroundColor(.white.opacity(0.85)),
                   at: CGPoint(x: r.minX + 4, y: r.minY + 17), anchor: .topLeading)
        }
    }
}
