import Foundation

/// Archives shown as folders. A place inside one is written as a normal path that runs through the file:
/// `/Users/me/photos.zip/2024/a.jpg`. Reading uses libarchive, which is part of macOS.
enum Archive {
    static let extensions = [".zip", ".rar", ".7z", ".tar", ".tar.gz", ".tgz", ".tar.bz2", ".tbz", ".tar.xz", ".txz", ".cab", ".lzh", ".lha", ".arj"]

    struct Location {
        let archive: URL
        let inner: String          // "" = top of the archive
    }

    struct Entry {
        let path: String
        var isDir: Bool
        var size: Int64
        var modified: Date?
        var encrypted = false
    }

    struct Failure: Error, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func isArchiveName(_ name: String) -> Bool {
        var n = name.lowercased()
        if n.hasSuffix(".001") { n = String(n.dropLast(4)) }       // first piece of a split archive
        return extensions.contains { n.hasSuffix($0) }
    }

    /// A real file (not a folder that happens to be called x.zip) with an archive name.
    static func isArchive(_ url: URL) -> Bool {
        guard isArchiveName(url.lastPathComponent) else { return false }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue
    }

    /// Where `url` points, if it is an archive or something inside one.
    static func locate(_ url: URL) -> Location? {
        let parts = url.pathComponents
        var path = ""
        for (i, part) in parts.enumerated() {
            path = (path as NSString).appendingPathComponent(part)
            if isArchiveName(part), isArchive(URL(fileURLWithPath: path)) {
                return Location(archive: URL(fileURLWithPath: path), inner: parts[(i + 1)...].joined(separator: "/"))
            }
        }
        return nil
    }

    /// True for something inside an archive (not the archive file itself).
    static func isInside(_ url: URL) -> Bool { locate(url).map { !$0.inner.isEmpty } ?? false }

    /// The nearest real folder: for anything inside an archive, the folder that holds the archive.
    static func realFolder(_ url: URL) -> URL {
        if Phone.isPhone(url) { return FileManager.default.homeDirectoryForCurrentUser }
        return locate(url)?.archive.deletingLastPathComponent() ?? url
    }

    // MARK: Split archives

    /// All the files an archive is made of, in reading order. One element for an ordinary archive.
    static func parts(_ url: URL) -> [URL] {
        let fm = FileManager.default
        let name = url.lastPathComponent, lower = name.lowercased(), dir = url.deletingLastPathComponent()
        func file(_ n: String) -> URL? {
            let u = dir.appendingPathComponent(n)
            return fm.fileExists(atPath: u.path) ? u : nil
        }
        func series(from first: Int, _ make: (Int) -> String) -> [URL] {
            var out: [URL] = [], i = first
            while let u = file(make(i)) { out.append(u); i += 1 }
            return out
        }
        let stem = String(name.dropLast(4))
        if lower.hasSuffix(".001") {
            let all = series(from: 1) { stem + String(format: ".%03d", $0) }
            return all.isEmpty ? [url] : all
        }
        if lower.hasSuffix(".rar"), let r = stem.range(of: #"\.part\d+$"#, options: [.regularExpression, .caseInsensitive]) {
            let digits = stem[r].count - 5, base = String(stem[..<r.lowerBound]), tag = String(stem[r].prefix(5))
            let all = series(from: 1) { base + tag + String(format: "%0*d", digits, $0) + String(name.suffix(4)) }
            return all.isEmpty ? [url] : all
        }
        // .rar + .r00 …, .arj + .a01 …, .z01 … + .zip
        let upper = name.last?.isUppercase == true
        func ext(_ letter: String, _ i: Int) -> String { stem + "." + (upper ? letter.uppercased() : letter) + String(format: "%02d", i) }
        if lower.hasSuffix(".rar") { return [url] + series(from: 0) { ext("r", $0) } }
        if lower.hasSuffix(".arj") { return [url] + series(from: 1) { ext("a", $0) } }
        if lower.hasSuffix(".zip") { return series(from: 1) { ext("z", $0) } + [url] }
        return [url]
    }

    // MARK: Passwords

    private static var passwords: [String: String] = [:]           // kept in memory only, until the app quits

    static func password(_ archive: URL) -> String? {
        lock.lock(); defer { lock.unlock() }
        return passwords[archive.path]
    }

    static func setPassword(_ p: String?, _ archive: URL) {
        lock.lock(); passwords[archive.path] = p; lock.unlock()
    }

    /// Only these two can be unlocked: the system library cannot decrypt RAR or 7z.
    static func canDecrypt(_ archive: URL) -> Bool {
        let n = archive.lastPathComponent.lowercased()
        return n.hasSuffix(".zip") || n.hasSuffix(".zip.001") || n.hasSuffix(".arj") || n.hasSuffix(".arj.001")
    }

    /// Tries the stored password on the smallest locked file among `inners`; throws if it does not open it.
    static func checkPassword(_ archive: URL, _ inners: [String]) throws {
        guard let test = try locked(archive, inners).min(by: { $0.size < $1.size }) else { return }
        try read(archive) { r in
            while let e = try r.next() {
                guard safePath(e.path) == test.path else { continue }
                while !(try r.read()).isEmpty {}
                return
            }
        }
    }

    /// The password-protected files among the given items (files or folders).
    static func locked(_ archive: URL, _ inners: [String]) throws -> [Entry] {
        try entries(archive).filter { e in
            e.encrypted && !e.isDir && inners.contains { e.path == $0 || e.path.hasPrefix($0 + "/") }
        }
    }

    // MARK: Listing

    private static let lock = NSLock()
    private static var cache: [String: (stamp: String, entries: [Entry])] = [:]

    /// Every file and folder in the archive, including folders that are only implied by file paths.
    static func entries(_ archive: URL) throws -> [Entry] {
        let stamp = parts(archive).map { part -> String in
            let a = try? FileManager.default.attributesOfItem(atPath: part.path)
            return "\(a?[.size] ?? 0)/\((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        }.joined(separator: ",")
        lock.lock()
        let hit = cache[archive.path]
        lock.unlock()
        if let hit, hit.stamp == stamp { return hit.entries }

        var found: [String: Entry] = [:]
        try read(archive) { r in
            while let e = try r.next() {
                guard let path = safePath(e.path) else { continue }
                let isDir = e.type == S_IFDIR
                found[path] = Entry(path: path, isDir: isDir, size: isDir ? 0 : e.size,
                                    modified: e.modified, encrypted: e.encrypted)
                var parent = (path as NSString).deletingLastPathComponent
                while !parent.isEmpty && found[parent] == nil {
                    found[parent] = Entry(path: parent, isDir: true, size: 0, modified: nil)
                    parent = (parent as NSString).deletingLastPathComponent
                }
            }
        }
        let list = Array(found.values)
        lock.lock()
        if cache.count > 8 { cache.removeAll() }
        cache[archive.path] = (stamp, list)
        lock.unlock()
        return list
    }

    /// The content of one folder in the archive, or with `recursive` every file below it.
    static func children(_ loc: Location, recursive: Bool) throws -> [Entry] {
        let prefix = loc.inner.isEmpty ? "" : loc.inner + "/"
        return try entries(loc.archive).filter {
            guard $0.path.hasPrefix(prefix) else { return false }
            return recursive ? !$0.isDir : !$0.path.dropFirst(prefix.count).contains("/")
        }
    }

    static func size(_ url: URL) -> Int64 {
        guard let loc = locate(url), let all = try? entries(loc.archive) else { return 0 }
        return all.filter { loc.inner.isEmpty || $0.path == loc.inner || $0.path.hasPrefix(loc.inner + "/") }
            .reduce(0) { $0 + $1.size }
    }

    /// Cleans an entry name; nil for names that try to climb out of the target folder.
    static func safePath(_ raw: String) -> String? {
        let parts = raw.split(separator: "/").map(String.init).filter { $0 != "." }
        guard !parts.isEmpty, !parts.contains("..") else { return nil }
        return parts.joined(separator: "/")
    }

    // MARK: Extracting

    /// Unpacks several items of one archive in a single pass. `targets` maps a path inside the archive
    /// (file or folder) to the place it should be written to.
    static func extract(_ archive: URL, targets: [(inner: String, dst: URL)],
                        checkpoint: () throws -> Void,
                        startFile: (_ target: Int, _ name: String, _ size: Int64) -> Void,
                        wrote: (_ bytes: Int64) -> Void,
                        endFile: () -> Void) throws {
        let fm = FileManager.default
        var links: [(at: URL, to: String)] = []
        var folderDates: [(URL, Date)] = []
        var skipped = 0
        let quarantine = readQuarantine(archive)

        try read(archive) { r in
            while let e = try r.next() {
                try checkpoint()
                guard let path = safePath(e.path),
                      let i = targets.firstIndex(where: { path == $0.inner || path.hasPrefix($0.inner + "/") }) else { continue }
                let rest = String(path.dropFirst(targets[i].inner.count).drop(while: { $0 == "/" }))
                let out = rest.isEmpty ? targets[i].dst : targets[i].dst.appendingPathComponent(rest)
                let type = e.type
                if type == S_IFDIR {
                    try fm.createDirectory(at: out, withIntermediateDirectories: true)
                    if let d = e.modified { folderDates.append((out, d)) }
                    continue
                }
                try fm.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
                if type == S_IFLNK {
                    let to = e.linkTarget
                    // only links that stay inside what is being unpacked
                    if !to.hasPrefix("/") && !to.split(separator: "/").contains("..") { links.append((out, to)) } else { skipped += 1 }
                    continue
                }
                guard type == S_IFREG, !e.isHardLink else { skipped += 1; continue }
                if e.encrypted && !canDecrypt(archive) { throw Failure(message: "Password-protected RAR and 7z archives cannot be opened yet") }
                if e.encrypted && password(archive) == nil { throw Failure(message: "\(archive.lastPathComponent) needs a password") }

                startFile(i, out.lastPathComponent, e.size)
                try? fm.removeItem(at: out)
                guard fm.createFile(atPath: out.path, contents: nil), let file = FileHandle(forWritingAtPath: out.path) else {
                    throw Failure(message: "Cannot write to \(out.deletingLastPathComponent().lastPathComponent) — is the drive read-only or full?")
                }
                var complete = false
                defer {
                    try? file.close()
                    if !complete { try? fm.removeItem(at: out) }       // never leave half a file behind
                }
                while true {
                    try checkpoint()
                    let chunk = try r.read()
                    if chunk.isEmpty { break }
                    try file.write(contentsOf: chunk)
                    wrote(Int64(chunk.count))
                }
                complete = true
                var attrs: [FileAttributeKey: Any] = [.posixPermissions: Int(e.permissions & 0o777) | 0o600]
                if let d = e.modified { attrs[.modificationDate] = d }
                try? fm.setAttributes(attrs, ofItemAtPath: out.path)
                if let q = quarantine { writeQuarantine(q, out) }
                endFile()
            }
        }
        // Links come last, so that no file is ever written through one.
        for l in links where !fm.fileExists(atPath: l.at.path) {
            try fm.createSymbolicLink(atPath: l.at.path, withDestinationPath: l.to)
        }
        for (url, date) in folderDates.reversed() { try? fm.setAttributes([.modificationDate: date], ofItemAtPath: url.path) }
        if skipped > 0 { throw Failure(message: "Unpacked, but \(skipped) special links in the archive were skipped") }
    }

    // A downloaded archive passes its "downloaded from the internet" mark on to what comes out of it.
    private static let quarantineName = "com.apple.quarantine"

    private static func readQuarantine(_ url: URL) -> Data? {
        let n = getxattr(url.path, quarantineName, nil, 0, 0, 0)
        guard n > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: n)
        guard getxattr(url.path, quarantineName, &buf, n, 0, 0) == n else { return nil }
        return Data(buf)
    }

    private static func writeQuarantine(_ data: Data, _ url: URL) {
        data.withUnsafeBytes { _ = setxattr(url.path, quarantineName, $0.baseAddress, data.count, 0, 0) }
    }

    // MARK: libarchive

    private static func read(_ archive: URL, _ body: (ArchiveReader) throws -> Void) throws {
        // Names inside archives are converted using the thread's locale, which in an app is plain ASCII.
        let utf8 = newlocale(LC_CTYPE_MASK, "en_US.UTF-8", nil)
        let previous = uselocale(utf8)
        defer { uselocale(previous); if let utf8 { freelocale(utf8) } }
        let files = parts(archive)
        let n = files[0].lastPathComponent.lowercased()
        let arj = n.hasSuffix(".arj") || n.hasSuffix(".arj.001")
        let reader: ArchiveReader = arj ? try ARJReader(files, password: password(archive))
                                        : try Reader(files, password: password(archive))
        defer { reader.close() }
        try body(reader)
    }
}

struct ArchiveItem {
    let path: String
    let type: mode_t
    let size: Int64
    let modified: Date?
    let permissions: mode_t
    var encrypted = false
    var linkTarget = ""
    var isHardLink = false
}

/// One pass through an archive: `next` moves to an entry, `read` returns its content piece by piece.
protocol ArchiveReader {
    func next() throws -> ArchiveItem?
    func read() throws -> Data
    func close()
}

/// The few libarchive calls the app needs. The system ships the library without headers, so they are looked up by name.
private final class Reader: ArchiveReader {
    typealias P = OpaquePointer
    typealias ReadFn = @convention(c) (OpaquePointer?, UnsafeMutableRawPointer?, UnsafeMutablePointer<UnsafeRawPointer?>?) -> Int
    typealias SeekFn = @convention(c) (OpaquePointer?, UnsafeMutableRawPointer?, Int64, Int32) -> Int64
    private var joined: Joined?
    private struct API {
        let new: @convention(c) () -> P?
        let filters, formats, free: @convention(c) (P) -> Int32
        let open: @convention(c) (P, UnsafePointer<CChar>, Int) -> Int32
        let openMany: @convention(c) (P, UnsafeMutablePointer<UnsafePointer<CChar>?>, Int) -> Int32
        let passphrase: @convention(c) (P, UnsafePointer<CChar>) -> Int32
        let setRead: @convention(c) (P, ReadFn) -> Int32
        let setSeek: @convention(c) (P, SeekFn) -> Int32
        let setData: @convention(c) (P, UnsafeMutableRawPointer) -> Int32
        let openCallbacks: @convention(c) (P) -> Int32
        let next: @convention(c) (P, UnsafeMutablePointer<P?>) -> Int32
        let data: @convention(c) (P, UnsafeMutableRawPointer, Int) -> Int
        let error: @convention(c) (P) -> UnsafePointer<CChar>?
        let pathUTF8, path, symlink, hardlink: @convention(c) (P) -> UnsafePointer<CChar>?
        let size: @convention(c) (P) -> Int64
        let mtime: @convention(c) (P) -> Int
        let mtimeSet: @convention(c) (P) -> Int32
        let type, perm: @convention(c) (P) -> mode_t
        let encrypted: @convention(c) (P) -> Int32
    }

    private static let api: API? = {
        guard let lib = dlopen("/usr/lib/libarchive.2.dylib", RTLD_NOW) else { return nil }
        func f<T>(_ name: String) -> T { unsafeBitCast(dlsym(lib, name)!, to: T.self) }
        return API(new: f("archive_read_new"), filters: f("archive_read_support_filter_all"),
                   formats: f("archive_read_support_format_all"), free: f("archive_read_free"),
                   open: f("archive_read_open_filename"), openMany: f("archive_read_open_filenames"),
                   passphrase: f("archive_read_add_passphrase"), setRead: f("archive_read_set_read_callback"),
                   setSeek: f("archive_read_set_seek_callback"), setData: f("archive_read_set_callback_data"),
                   openCallbacks: f("archive_read_open1"), next: f("archive_read_next_header"),
                   data: f("archive_read_data"), error: f("archive_error_string"),
                   pathUTF8: f("archive_entry_pathname_utf8"), path: f("archive_entry_pathname"),
                   symlink: f("archive_entry_symlink"), hardlink: f("archive_entry_hardlink"),
                   size: f("archive_entry_size"), mtime: f("archive_entry_mtime"),
                   mtimeSet: f("archive_entry_mtime_is_set"), type: f("archive_entry_filetype"),
                   perm: f("archive_entry_perm"), encrypted: f("archive_entry_is_encrypted"))
    }()

    private let api: API
    private let handle: P
    private let name: String
    private var buffer = [UInt8](repeating: 0, count: 1 << 20)

    init(_ files: [URL], password: String?) throws {
        let url = files[0]
        name = url.lastPathComponent
        guard let api = Reader.api, let h = api.new() else { throw Archive.Failure(message: "The system archive library is not available") }
        self.api = api
        handle = h
        _ = api.filters(h)
        _ = api.formats(h)
        if let password, !password.isEmpty { _ = api.passphrase(h, password) }
        let code: Int32
        let lower = name.lowercased()
        if files.count == 1 {
            code = api.open(h, url.path, 1 << 16)
        } else if lower.hasSuffix(".rar") {                     // RAR volumes have their own headers
            let names = files.map { strdup($0.path)! }
            var list: [UnsafePointer<CChar>?] = names.map { UnsafePointer($0) } + [nil]
            code = api.openMany(h, &list, 1 << 16)
            names.forEach { Darwin.free($0) }
        } else {                                                // plain pieces: read them as one long file
            let zipSet = lower.hasSuffix(".z01")
            let source = try Joined(files, skip: zipSet ? 4 : 0)     // a split ZIP starts with a 4-byte marker
            joined = source
            _ = api.setData(h, Unmanaged.passUnretained(source).toOpaque())
            _ = api.setRead(h, { _, client, out in Unmanaged<Joined>.fromOpaque(client!).takeUnretainedValue().read(out!) })
            // A split ZIP has to be read front to back, because its index counts positions per piece.
            if !zipSet { _ = api.setSeek(h, { _, client, offset, whence in Unmanaged<Joined>.fromOpaque(client!).takeUnretainedValue().seek(offset, whence) }) }
            code = api.openCallbacks(h)
        }
        if code != 0 {
            let e = failure()
            _ = api.free(h)
            throw e
        }
    }

    func close() { _ = api.free(handle) }

    private func failure() -> Archive.Failure {
        let why = api.error(handle).map { String(cString: $0) } ?? "unknown format or damaged file"
        return Archive.Failure(message: "Cannot read \(name): \(why)")
    }

    /// The next entry, or nil at the end.
    func next() throws -> ArchiveItem? {
        var entry: P?
        let code = api.next(handle, &entry)
        if code == 1 { return nil }                       // ARCHIVE_EOF
        guard code >= -20, let e = entry else { throw failure() }     // below ARCHIVE_WARN
        func text(_ p: UnsafePointer<CChar>?) -> String? { p.map { String(cString: $0) } }
        return ArchiveItem(path: text(api.pathUTF8(e) ?? api.path(e)) ?? "", type: api.type(e), size: api.size(e),
                           modified: api.mtimeSet(e) != 0 ? Date(timeIntervalSince1970: TimeInterval(api.mtime(e))) : nil,
                           permissions: api.perm(e), encrypted: api.encrypted(e) != 0,
                           linkTarget: text(api.symlink(e)) ?? "", isHardLink: api.hardlink(e) != nil)
    }

    func read() throws -> Data {
        let n = buffer.withUnsafeMutableBytes { api.data(handle, $0.baseAddress!, $0.count) }
        if n < 0 { throw failure() }
        return Data(buffer[0..<n])
    }
}

/// Several files behaving as one, for archives that were cut into pieces.
private final class Joined {
    private let handles: [FileHandle]
    private let starts: [Int64]                 // where each piece begins in the joined file, plus the total
    private let skip: Int64
    private var pos: Int64 = 0
    private let buffer = UnsafeMutableRawPointer.allocate(byteCount: 1 << 16, alignment: 16)

    init(_ files: [URL], skip: Int64) throws {
        handles = try files.map { try FileHandle(forReadingFrom: $0) }
        var total: Int64 = 0, list: [Int64] = [0]
        for h in handles { total += Int64(try h.seekToEnd()); list.append(total) }
        starts = list
        self.skip = skip
    }

    deinit { buffer.deallocate() }

    func read(_ out: UnsafeMutablePointer<UnsafeRawPointer?>) -> Int {
        out.pointee = UnsafeRawPointer(buffer)
        let at = pos + skip
        guard let i = handles.indices.first(where: { at < starts[$0 + 1] }) else { return 0 }
        let n = pread(handles[i].fileDescriptor, buffer, Int(min(1 << 16, starts[i + 1] - at)), off_t(at - starts[i]))
        if n > 0 { pos += Int64(n) }
        return n
    }

    func seek(_ offset: Int64, _ whence: Int32) -> Int64 {
        let base = whence == SEEK_SET ? 0 : whence == SEEK_CUR ? pos : starts[starts.count - 1] - skip
        pos = max(0, base + offset)
        return pos
    }
}
