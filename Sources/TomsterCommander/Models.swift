import AppKit

struct FileItem: Identifiable, Hashable {
    let url: URL
    let name: String          // file name, or relative path in branch view
    let isDir: Bool
    let size: Int64?
    let modified: Date?
    var isParent = false
    var phonePending = false
    var id: String { isParent ? "..\(url.path)" : url.path }
    var ext: String { isDir || isParent ? "" : (name as NSString).pathExtension }
    var baseName: String { isDir || isParent || ext.isEmpty ? name : (name as NSString).deletingPathExtension }
}

struct LoadResult {
    var items: [FileItem]
    var note: String?
}

enum Loader {
    static let limit = 100_000
    static let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]

    static func make(_ u: URL, name: String) -> FileItem {
        let v = try? u.resourceValues(forKeys: Set(keys))
        var isDir = (v?.isDirectory ?? false) && !(v?.isPackage ?? false)
        if v?.isSymbolicLink == true {
            let r = u.resolvingSymlinksInPath()
            let rv = try? r.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            isDir = (rv?.isDirectory ?? false) && !(rv?.isPackage ?? false)
        }
        return FileItem(url: u, name: name, isDir: isDir,
                        size: isDir ? nil : v?.fileSize.map(Int64.init),
                        modified: v?.contentModificationDate)
    }

    static func folderSize(_ url: URL) -> Int64 {
        if Archive.locate(url) != nil { return Archive.size(url) }
        if Phone.isPhone(url) { return (try? Phone.shared.files(url))?.reduce(0) { $0 + $1.size } ?? 0 }
        var total: Int64 = 0
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
        guard let en = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: []) else { return 0 }
        for case let u as URL in en {
            if Task.isCancelled { break }
            let v = try? u.resourceValues(forKeys: Set(keys))
            if v?.isRegularFile == true { total += Int64(v?.fileSize ?? 0) }
        }
        return total
    }

    static func list(_ dir: URL, recursive: Bool, livePhone: Bool = false) -> LoadResult {
        let fm = FileManager.default
        var out: [FileItem] = []
        var note: String?
        if Phone.isPhone(dir) {
            let showHidden = UserDefaults.standard.bool(forKey: "showHidden")
            do {
                if livePhone && !recursive {
                    let names = try Phone.shared.liveNames(dir, showHidden: showHidden)
                    let root = dir.path == Phone.root
                    out = names.map { name in
                        let folder = root || (name as NSString).pathExtension.isEmpty
                        return FileItem(url: dir.appendingPathComponent(name, isDirectory: folder), name: name,
                                        isDir: folder, size: nil, modified: nil, phonePending: true)
                    }
                    return LoadResult(items: out, note: nil)
                } else if recursive {
                    let prefix = dir.path + "/"
                    out = try Phone.shared.files(dir).map {
                        FileItem(url: $0.url, name: String($0.url.path.dropFirst(prefix.count)), isDir: false, size: $0.size, modified: $0.modified)
                    }
                } else {
                    out = try Phone.shared.list(dir, visibleOnly: !showHidden).map {
                        FileItem(url: dir.appendingPathComponent($0.name, isDirectory: $0.isDir), name: $0.name, isDir: $0.isDir,
                                 size: $0.isDir ? nil : $0.size, modified: $0.modified)
                    }
                }
                out.sort {
                    if $0.isDir != $1.isDir { return $0.isDir }
                    return $0.name.localizedStandardCompare($1.name) == .orderedAscending
                }
            } catch {
                note = error.localizedDescription
            }
        } else if let loc = Archive.locate(dir) {
            do {
                let showHidden = UserDefaults.standard.bool(forKey: "showHidden")
                for e in try Archive.children(loc, recursive: recursive) {
                    let url = loc.archive.appendingPathComponent(e.path, isDirectory: e.isDir)
                    if !showHidden && url.lastPathComponent.hasPrefix(".") { continue }
                    let name = recursive ? String(e.path.dropFirst(loc.inner.isEmpty ? 0 : loc.inner.count + 1)) : url.lastPathComponent
                    out.append(FileItem(url: url, name: name, isDir: e.isDir, size: e.isDir ? nil : e.size, modified: e.modified))
                    if out.count >= limit { note = "List truncated at \(limit) entries"; break }
                }
                out.sort {
                    if $0.isDir != $1.isDir { return $0.isDir }
                    return $0.name.localizedStandardCompare($1.name) == .orderedAscending
                }
            } catch {
                note = error.localizedDescription
            }
        } else if recursive {
            let showAll = UserDefaults.standard.bool(forKey: "showHidden")
            guard let en = fm.enumerator(at: dir, includingPropertiesForKeys: keys,
                                         options: showAll ? [.skipsPackageDescendants] : [.skipsHiddenFiles, .skipsPackageDescendants]) else {
                return LoadResult(items: [], note: "Cannot read folder")
            }
            let prefix = dir.path.hasSuffix("/") ? dir.path : dir.path + "/"
            for case let u as URL in en {
                if Task.isCancelled { break }
                let item = make(u, name: "")
                if item.isDir { continue }
                let rel = u.path.hasPrefix(prefix) ? String(u.path.dropFirst(prefix.count)) : u.lastPathComponent
                out.append(FileItem(url: u, name: rel, isDir: false, size: item.size, modified: item.modified))
                if out.count >= limit { note = "Branch view truncated at \(limit) files"; break }
            }
            out.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        } else {
            // The top level of a drive shows everything (like C:\ in DOS); elsewhere hidden items stay hidden unless switched on (⌘⇧.).
            let hidden = UserDefaults.standard.bool(forKey: "showHidden")
            let atDriveRoot = Volumes.isRoot(dir)
            do {
                var urls = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys,
                                                      options: (hidden || atDriveRoot) ? [] : [.skipsHiddenFiles])
                if !hidden { urls = urls.filter { !$0.lastPathComponent.hasPrefix(".") } }
                out = urls.map { make($0, name: $0.lastPathComponent) }
                out.sort {
                    if $0.isDir != $1.isDir { return $0.isDir }
                    return $0.name.localizedStandardCompare($1.name) == .orderedAscending
                }
            } catch {
                note = error.localizedDescription
            }
        }
        return LoadResult(items: out, note: note)
    }
}

/// File sizes: from 100 MB up to 1 GB whole megabytes ("317 MB"), otherwise the usual short form.
func formatSize(_ bytes: Int64) -> String {
    if bytes >= 100_000_000 && bytes < 999_500_000 {
        return "\(Int((Double(bytes) / 1_000_000).rounded())) MB"
    }
    return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

/// Free / total bytes of the drive holding `url`. Falls back to statfs for mounts (e.g. read-only NTFS)
/// where the usual macOS query answers zero.
func volumeSpace(_ url: URL) -> (free: Int64, total: Int64)? {
    let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
    if let f = v?.volumeAvailableCapacityForImportantUsage, f > 0, let t = v?.volumeTotalCapacity, t > 0 { return (f, Int64(t)) }
    var s = statfs()
    guard statfs(url.path, &s) == 0 else { return nil }
    let bs = Int64(s.f_bsize)
    let total = Int64(s.f_blocks) * bs
    return total > 0 ? (Int64(s.f_bavail) * bs, total) : nil
}

struct Volume: Identifiable, Hashable {
    let id: String
    let name: String
    let url: URL
    let free: Int64?
    var ejectable = false
    var ntfsWritable: Bool? = nil    // nil: not an NTFS drive
    var phone = false
}

enum Volumes {
    static func all() -> [Volume] {
        var out: [Volume] = []
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeAvailableCapacityForImportantUsageKey,
                                      .volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        for u in urls {
            let v = try? u.resourceValues(forKeys: Set(keys))
            let ejectable = u.path != "/" && (u.path.hasPrefix("/Volumes/") || v?.volumeIsEjectable == true || v?.volumeIsRemovable == true || v?.volumeIsInternal == false)
            out.append(Volume(id: u.path, name: v?.volumeLocalizedName ?? u.lastPathComponent, url: u,
                              free: volumeSpace(u)?.free ?? v?.volumeAvailableCapacityForImportantUsage, ejectable: ejectable,
                              ntfsWritable: NTFS.writable(u)))
        }
        if let name = Phone.shared.name {
            out.append(Volume(id: Phone.root, name: name, url: URL(fileURLWithPath: Phone.root), free: nil, phone: true))
        }
        return out
    }

    /// Root path of the drive that contains `dir` (`/` or `/Volumes/Name`).
    static func rootPath(of dir: URL) -> String {
        if Phone.isPhone(dir) { return Phone.root }
        let c = dir.pathComponents
        return (c.count >= 3 && c[1] == "Volumes") ? "/Volumes/" + c[2] : "/"
    }

    /// True for the top of a drive (`/` or `/Volumes/Name`): there is nothing above it.
    static func isRoot(_ dir: URL) -> Bool {
        let p = dir.path
        return p == "/" || p == Phone.root || (p.hasPrefix("/Volumes/") && dir.pathComponents.count <= 3)
    }

    /// The most specific volume (or Home) that contains `dir`.
    static func owner(of dir: URL, in vols: [Volume]) -> Volume? {
        vols.filter {
            let p = $0.url.path
            return dir.path == p || dir.path.hasPrefix(p == "/" ? "/" : p + "/")
        }.max { $0.url.path.count < $1.url.path.count }
    }
}

enum SortKey: String { case name, ext, size, date }

@MainActor
final class Pane: ObservableObject {
    @Published var dir: URL {
        didSet {
            UserDefaults.standard.set(dir.path, forKey: key)
            var m = UserDefaults.standard.dictionary(forKey: "drives." + key) as? [String: String] ?? [:]
            m[Volumes.rootPath(of: dir)] = dir.path          // remember the last folder on each drive
            UserDefaults.standard.set(m, forKey: "drives." + key)
        }
    }
    private let key: String
    @Published var items: [FileItem] = []
    @Published var selected = 0
    @Published var branch = false
    @Published var loading = false
    @Published var note: String?
    @Published var generation = 0
    @Published var marked: Set<String> = []
    @Published var folderSizes: [String: Int64] = [:]
    @Published var computing: Set<String> = []
    private var anchor: Int?
    @Published var sortKey: SortKey = .name { didSet { UserDefaults.standard.set(sortKey.rawValue, forKey: "sortKey." + key) } }
    @Published var sortAscending = true { didSet { UserDefaults.standard.set(sortAscending, forKey: "sortAsc." + key) } }
    @Published var summary = ""
    @Published var freeText = ""
    @Published var usedFraction: Double = 0
    private var branchOrigin: URL?
    private var loadID = UUID()
    private var loadTask: Task<Void, Never>?

    init(key: String) {
        fontLevel = UserDefaults.standard.integer(forKey: "fontLevel." + key)
        compact = UserDefaults.standard.bool(forKey: "compact." + key)
        self.key = key
        if let k = UserDefaults.standard.string(forKey: "sortKey." + key), let sk = SortKey(rawValue: k) {
            sortKey = sk
            sortAscending = UserDefaults.standard.object(forKey: "sortAsc." + key) as? Bool ?? true
        }
        self.dir = Pane.restoreDir(key)
        reload()
    }

    /// The folder this pane showed last time; if it is gone, the nearest one that still exists, else the drive root.
    static func restoreDir(_ key: String) -> URL {
        guard let saved = UserDefaults.standard.string(forKey: key) else {
            return FileManager.default.homeDirectoryForCurrentUser
        }
        var u = URL(fileURLWithPath: saved)
        while u.path != "/" && u.path != "/Volumes" {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), isDir.boolValue { return u }
            u = u.deletingLastPathComponent()
        }
        return URL(fileURLWithPath: "/")
    }

    var selectedItem: FileItem? { items.indices.contains(selected) ? items[selected] : nil }

    // Only the current iPhone pane owns these results. Navigation invalidates all pending work.
    private var visiblePhoneRows = Set<String>()
    private var phoneWork: Task<Void, Never>?
    private var phoneStarted = 0.0
    private var phoneReady = false

    func phoneRow(_ id: String, visible: Bool) {
        if visible { visiblePhoneRows.insert(id) } else { visiblePhoneRows.remove(id) }
        schedulePhoneRows()
    }

    private var requiresAll: Bool { sortKey == .size || sortKey == .date }

    private func schedulePhoneRows() {
        guard phoneReady, !loading, phoneWork == nil, !branch, Phone.isPhone(dir) else { return }
        let token = loadID
        phoneWork = Task {
            defer { if token == loadID { phoneWork = nil } }
            // Coalesce SwiftUI row appearances before choosing each small batch.
            try? await Task.sleep(nanoseconds: 15_000_000)
            let started = PhoneTrace.now
            var fetched = 0
            while token == loadID && !Task.isCancelled {
                let pending = items.filter(\.phonePending)
                let sorting = requiresAll
                let visible = pending.filter { visiblePhoneRows.contains($0.id) }
                let batch = Array((visible.isEmpty && sorting ? pending : visible).prefix(10))
                guard !batch.isEmpty else {
                    if fetched > 0 {
                        PhoneTrace.shared.log("live.ready", "fetched=\(fetched) remaining=\(pending.count) ms=\(PhoneTrace.ms(started))")
                    }
                    break
                }
                let urls = batch.map(\.url)
                let worker = Task.detached(priority: .utility) {
                    try Phone.shared.metadata(urls, sorting: sorting)
                }
                let result = await withTaskCancellationHandler { await worker.result } onCancel: { worker.cancel() }
                guard token == loadID, !Task.isCancelled else { return }
                switch result {
                case .failure(let error):
                    note = "Incomplete iPhone metadata. " + error.localizedDescription
                    phoneReady = false
                    return
                case .success(let entries):
                    let byName = Dictionary(entries.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
                    var changed = items
                    var changedType = false
                    var count = 0
                    for i in changed.indices where changed[i].phonePending {
                        let item = changed[i]
                        guard let e = byName[item.name] else { continue }
                        changedType = changedType || item.isDir != e.isDir
                        changed[i] = FileItem(url: dir.appendingPathComponent(e.name, isDirectory: e.isDir),
                                              name: e.name, isDir: e.isDir, size: e.isDir ? nil : e.size, modified: e.modified)
                        count += 1
                    }
                    guard count > 0 else { note = "Refresh iPhone metadata with ⌘R."; return }
                    fetched += count
                    let remaining = pending.count - count
                    let id = selectedItem?.id
                    if changedType || (requiresAll && remaining == 0) {
                        changed = sortedItems(changed)
                        if let id, let i = changed.firstIndex(where: { $0.id == id }) { selected = i }
                        anchor = nil
                    }
                    items = changed
                    updateSummary(changed, branch: false)
                    if changedType || (requiresAll && remaining == 0) { generation += 1 }
                }
                // Yield the AFC lock between batches for previews, copies and navigation.
                await Task.yield()
            }
        }
    }

    func reload(select target: URL? = nil) {
        loadTask?.cancel()
        loading = true
        let d = dir, rec = branch, keepIdx = selected
        let token = UUID()
        loadID = token
        phoneWork?.cancel()
        phoneWork = nil
        phoneReady = false
        let live = Phone.isPhone(d) && !rec
        if live { phoneStarted = PhoneTrace.now }
        loadTask = Task {
            let work = Task.detached(priority: .userInitiated) {
                Loader.list(d, recursive: rec, livePhone: live)
            }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if Task.isCancelled { return }
            // A drive that cannot be read at all (unplugged, dead mount) is not shown with an error: go back to the computer.
            let drive = Volumes.rootPath(of: d)
            if result.note != nil, result.items.isEmpty, !Phone.isPhone(d), drive != "/" {
                let alive = await Task.detached { (try? FileManager.default.contentsOfDirectory(atPath: drive)) != nil }.value
                if Task.isCancelled { return }
                if !alive, let computer = Volumes.all().first(where: { $0.url.path == "/" }) {
                    switchDrive(to: computer)
                    return
                }
            }
            if Phone.isPhone(d), let problem = result.note, !items.isEmpty {
                note = "Incomplete or stale listing. " + problem
                loading = false
                return
            }
            let selection = target ?? (live ? selectedItem?.url : nil)
            var list = sortedItems(result.items)
            if rec || !Volumes.isRoot(d) {      // in the ⌘B view ".." leads back to where ⌘B was pressed
                list.insert(FileItem(url: rec ? d : d.deletingLastPathComponent(), name: "..", isDir: true,
                                     size: nil, modified: nil, isParent: true), at: 0)
            }
            items = list
            marked = marked.intersection(Set(list.map { $0.id }))
            note = result.note
            updateSummary(list, branch: rec)
            if let t = selection, let i = list.firstIndex(where: { !$0.isParent && $0.url.path == t.path }) {
                selected = i
            } else {
                selected = max(0, min(keepIdx, list.count - 1))
            }
            loading = false
            generation += 1
            if live && result.note == nil {
                phoneReady = true
                PhoneTrace.shared.log("live.rows", "count=\(result.items.count) ms=\(PhoneTrace.ms(phoneStarted))")
                schedulePhoneRows()
            }
        }
    }

    private func updateSummary(_ list: [FileItem], branch: Bool) {
        let dirs = list.filter { $0.isDir && !$0.isParent }.count
        let files = list.filter { !$0.isDir }.count
        let bytes = list.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
        let size = formatSize(bytes)
        let f = files == 1 ? "1 file" : "\(files) files"
        let d = dirs == 1 ? "1 folder" : "\(dirs) folders"
        summary = branch ? "\(f) in all levels · \(size)" : "\(d), \(f) · \(size)"
        let unknown = Phone.isPhone(dir) ? list.filter(\.phonePending).count : 0
        if unknown > 0 {
            let detail = requiresAll ? "Sorting… \(unknown) left" : "\(unknown) details on demand"
            summary = "\(d), \(f) · \(detail)"
        }
        if !Phone.isPhone(dir), let sp = volumeSpace(Archive.realFolder(dir)) {
            freeText = "\(ByteCountFormatter.string(fromByteCount: sp.free, countStyle: .file)) free of "
                     + "\(ByteCountFormatter.string(fromByteCount: sp.total, countStyle: .file))"
            usedFraction = sp.total > 0 ? max(0, min(1, 1 - Double(sp.free) / Double(sp.total))) : 0
        } else { freeText = ""; usedFraction = 0 }
    }

    /// Switch to another drive and land in the folder this pane was last in on that drive
    /// (its root if it was never there, or the folder is gone). On the current drive: its root.
    func switchDrive(to v: Volume) {
        if Volumes.rootPath(of: dir) == v.url.path { go(to: v.url); return }
        let m = UserDefaults.standard.dictionary(forKey: "drives." + key) as? [String: String] ?? [:]
        var target = v.url
        if let saved = m[v.url.path] {
            var u = URL(fileURLWithPath: saved)
            while u.path.count > v.url.path.count {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), isDir.boolValue { target = u; break }
                u = u.deletingLastPathComponent()
            }
        }
        go(to: target)
    }

    func go(to url: URL, select: URL? = nil) {
        if Phone.isPhone(url) { items = [] }        // a phone can be slow: never show the old folder under its path
        if url.path != dir.path { visiblePhoneRows.removeAll() }
        dir = url
        branch = false
        selected = 0
        clearMarks()
        folderSizes = [:]
        computing = []
        reload(select: select)
    }

    func up() {
        if branch { exitBranch(); return }
        guard !Volumes.isRoot(dir) else { return }
        go(to: dir.deletingLastPathComponent(), select: dir)
    }

    func open() {
        guard let it = selectedItem else { return }
        if it.isParent { if branch { exitBranch() } else { go(to: it.url, select: dir) } }
        else if it.isDir || Archive.isArchive(it.url) { go(to: it.url) }
        else if Phone.isPhone(it.url) { AppState.shared.openFromPhone(it.url) }
        else if Archive.isInside(it.url) { AppState.shared.openFromArchive(it.url) }
        else { NSWorkspace.shared.open(it.url) }
    }

    /// Moves the cursor. With `extend` (Shift+arrows, Shift-click) the range from the anchor to the cursor gets marked.
    func move(_ delta: Int, extend: Bool = false) {
        guard !items.isEmpty else { return }
        if extend { if anchor == nil { anchor = selected } } else { anchor = nil }
        selected = max(0, min(items.count - 1, selected + delta))
        if extend, let a = anchor {
            let lo = min(a, selected), hi = max(a, selected)
            marked = Set(items[lo...hi].filter { !$0.isParent }.map { $0.id })
        }
    }

    /// 0 = normal, 1 = smaller, 2 = smallest — list font of this pane only.
    @Published var fontLevel = 0 { didSet { UserDefaults.standard.set(fontLevel, forKey: "fontLevel." + key) } }
    var fontOffset: Double { [0, -1.5, -3, -4.5, -6][min(max(fontLevel, 0), 4)] }
    func cycleFont() { fontLevel = (fontLevel + 1) % 5 }
    /// Names only, flowed into two columns.
    @Published var compact = UserDefaults.standard.bool(forKey: "compact") { didSet { UserDefaults.standard.set(compact, forKey: "compact." + key) } }
    var columnRows = 1          // rows per column in the two-column view, measured by the list
    /// Left and right: the neighbouring column in the two-column view, else the top or bottom of the list.
    var sideStep: Int { compact ? columnRows : 1_000_000 }
    var pageStep: Int { compact ? columnRows * 2 : 15 }
    @Published var renamingID: String?
    @Published var dropTarget: String?      // the folder row a drag is hovering over
    var lastClickID: String?
    var lastClickTime = Date.distantPast

    func click(_ idx: Int) { selected = idx; anchor = nil }

    /// Shift-click: marks everything from the cursor (or where the range started) to the clicked row.
    func shiftClick(_ idx: Int) { move(idx - selected, extend: true) }

    /// Click on a column header: sort by it; clicking again reverses.
    func sort(by key: SortKey) {
        if sortKey == key { sortAscending.toggle() } else { sortKey = key; sortAscending = (key == .name) }
        if phoneReady {
            schedulePhoneRows()
            updateSummary(items, branch: false)
            if requiresAll && items.contains(where: \.phonePending) { return }
        }
        items = sortedItems(items)
        selected = 0     // a new order starts at the top
        anchor = nil
        generation += 1
    }

    func sortedItems(_ list: [FileItem]) -> [FileItem] {
        let parent = list.filter { $0.isParent }
        let rest = list.filter { !$0.isParent }
        func byName(_ a: FileItem, _ b: FileItem) -> ComparisonResult { a.name.localizedStandardCompare(b.name) }
        let key: SortKey = Phone.isPhone(dir) && requiresAll && rest.contains(where: \.phonePending) ? .name : sortKey, asc = sortAscending
        let sorted = rest.sorted { a, b in
            if a.isDir != b.isDir { return a.isDir }                         // folders first
            if a.isDir && (key == .size || key == .ext) { return byName(a, b) == .orderedAscending }
            var c: ComparisonResult
            switch key {
            case .name: c = byName(a, b)
            case .ext:
                let x = a.ext.lowercased(), y = b.ext.lowercased()
                c = x == y ? byName(a, b) : (x < y ? .orderedAscending : .orderedDescending)
            case .size:
                let x = a.size ?? 0, y = b.size ?? 0
                c = x == y ? byName(a, b) : (x < y ? .orderedAscending : .orderedDescending)
            case .date:
                let x = a.modified ?? .distantPast, y = b.modified ?? .distantPast
                c = x == y ? byName(a, b) : (x < y ? .orderedAscending : .orderedDescending)
            }
            return asc ? c == .orderedAscending : c == .orderedDescending
        }
        return parent + sorted
    }

    func clearMarks() { marked = []; anchor = nil }

    /// Adds everything whose name fits the mask to the marked items; returns how many fit.
    func mark(matching mask: String) -> Int {
        let patterns = FindModel.patterns(mask)
        let hits = items.filter { item in
            !item.isParent && patterns.contains { fnmatch($0, item.url.lastPathComponent, FNM_CASEFOLD) == 0 }
        }
        marked.formUnion(hits.map { $0.id })
        return hits.count
    }

    func markAll() { marked = Set(items.filter { !$0.isParent }.map { $0.id }) }

    /// Space: mark / unmark the item under the cursor, calculate a folder's size, move down.
    func toggleMark() {
        guard let it = selectedItem, !it.isParent else { move(1); return }
        anchor = nil
        if marked.contains(it.id) { marked.remove(it.id) } else { marked.insert(it.id) }
        if it.isDir { computeSize(of: it) }
        move(1)
    }

    func computeSize(of it: FileItem) {
        guard folderSizes[it.id] == nil, !computing.contains(it.id) else { return }
        computing.insert(it.id)
        let url = it.url, id = it.id
        Task {
            let size = await Task.detached(priority: .utility) { Loader.folderSize(url) }.value
            folderSizes[id] = size
            computing.remove(id)
        }
    }

    var selectionText: String? {
        guard !marked.isEmpty else { return nil }
        let sel = items.filter { marked.contains($0.id) }
        if Phone.isPhone(dir) && sel.contains(where: \.phonePending) { return "\(sel.count) selected · size pending" }
        let bytes = sel.reduce(Int64(0)) { $0 + ($1.isDir ? (folderSizes[$1.id] ?? 0) : ($1.size ?? 0)) }
        return "\(sel.count) selected · \(formatSize(bytes))"
    }

    func toggleBranch() {
        if branch { exitBranch(); return }
        if let it = selectedItem, !it.isParent { branchOrigin = it.url } else { branchOrigin = nil }
        branch = true
        selected = 0
        clearMarks()
        reload()
    }

    /// Leave the ⌘B view and land on the item that was selected when it was opened.
    func exitBranch() {
        branch = false
        selected = 0
        clearMarks()
        reload(select: branchOrigin)
    }
}
