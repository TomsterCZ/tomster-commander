import AppKit
import SwiftUI

// MARK: Model

enum JobKind {
    case copy, move, trash, erase
    var deletes: Bool { self == .trash || self == .erase }     // erase: for good, not through the Trash
    var verb: String { switch self { case .copy: return "Copy"; case .move: return "Move"; case .trash, .erase: return "Delete" } }
    var icon: String { switch self { case .copy: return "doc.on.doc"; case .move: return "arrow.right.circle"; case .trash: return "trash"; case .erase: return "trash.slash" } }
}

enum JobState {
    case queued, scanning, running, done, failed, cancelled
    var isActive: Bool { self == .queued || self == .scanning || self == .running }
}

struct ItemProgress: Sendable {
    var bytes: Int64 = 0, total: Int64 = 0
    var files = 0, filesTotal = 0
    var done = false
}

struct JobItem: Sendable {
    let src: URL
    let dst: URL?
    let replace: Bool          // an existing target is moved to the Trash first
}

struct JobCancelled: Error {}
struct JobFailure: Error, LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Shared between the UI thread and the worker thread.
final class JobControl: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false, paused = false, ready = false
    private var bytes: Int64 = 0, files = 0, totalBytes: Int64 = 0, totalFiles = 0
    private var current = ""
    private var cur = -1
    private var untrashable: [URL] = []       // on a drive that has no Trash
    private var itemProg: [ItemProgress] = []
    private var fileDone: Int64 = 0, fileTotal: Int64 = 0

    var noTrash: [URL] { lock.lock(); defer { lock.unlock() }; return untrashable }
    func addNoTrash(_ u: URL) { lock.lock(); untrashable.append(u); lock.unlock() }
    func initItems(_ n: Int) { lock.lock(); itemProg = Array(repeating: ItemProgress(), count: n); lock.unlock() }
    func setItem(_ i: Int) { lock.lock(); cur = i; lock.unlock() }
    func setItemTotals(_ t: [ItemProgress]) {
        lock.lock()
        for (i, x) in t.enumerated() where i < itemProg.count { itemProg[i].total = x.total; itemProg[i].filesTotal = x.filesTotal }
        lock.unlock()
    }
    func markItemDone(_ i: Int) { lock.lock(); if itemProg.indices.contains(i) { itemProg[i].done = true }; lock.unlock() }
    func setFile(_ size: Int64) { lock.lock(); fileDone = 0; fileTotal = size; lock.unlock() }

    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    func setPaused(_ p: Bool) { lock.lock(); paused = p; lock.unlock() }
    func setCurrent(_ s: String) { lock.lock(); current = s; lock.unlock() }
    func setTotals(bytes b: Int64, files f: Int) { lock.lock(); totalBytes = b; totalFiles = f; ready = true; lock.unlock() }
    func addBytes(_ n: Int64) { lock.lock(); bytes += n; fileDone += n; if itemProg.indices.contains(cur) { itemProg[cur].bytes += n }; lock.unlock() }
    func addFile() { lock.lock(); files += 1; if itemProg.indices.contains(cur) { itemProg[cur].files += 1 }; lock.unlock() }

    /// Called by the worker between small steps: waits while paused, throws when cancelled.
    func checkpoint() throws {
        while true {
            lock.lock(); let c = cancelled, p = paused; lock.unlock()
            if c { throw JobCancelled() }
            if !p { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    func snapshot() -> (bytes: Int64, files: Int, current: String, totalBytes: Int64, totalFiles: Int, ready: Bool,
                        items: [ItemProgress], curItem: Int, fileDone: Int64, fileTotal: Int64) {
        lock.lock(); defer { lock.unlock() }
        return (bytes, files, current, totalBytes, totalFiles, ready, itemProg, cur, fileDone, fileTotal)
    }
}

@MainActor
final class Job: ObservableObject, Identifiable {
    let id = UUID()
    let kind: JobKind
    let title: String
    let items: [JobItem]
    let destDir: URL?
    let control = JobControl()
    @Published var state: JobState = .queued
    @Published var bytesDone: Int64 = 0
    @Published var bytesTotal: Int64 = 0
    @Published var filesDone = 0
    @Published var filesTotal = 0
    @Published var current = ""
    @Published var speed: Double = 0
    @Published var error: String?
    @Published var itemProgress: [ItemProgress] = []
    @Published var curItem = -1
    @Published var fileDone: Int64 = 0
    @Published var fileTotal: Int64 = 0
    var started: Date?
    var finished: Date?
    fileprivate var lastBytes: Int64 = 0
    fileprivate var lastTick = Date()

    init(kind: JobKind, title: String, items: [JobItem], destDir: URL?) {
        self.kind = kind; self.title = title; self.items = items; self.destDir = destDir
    }

    var fraction: Double {
        if state == .done { return 1 }
        if bytesTotal > 0 { return min(1, Double(bytesDone) / Double(bytesTotal)) }
        if filesTotal > 0 { return min(1, Double(filesDone) / Double(filesTotal)) }
        return 0
    }

    /// Paths this job reads or writes, to keep an immediate delete from colliding with it.
    var touchedPaths: [String] { items.flatMap { [$0.src.path] + ($0.dst.map { [$0.path] } ?? []) } }
}

// MARK: Worker (runs off the main thread)

enum JobRunner {
    struct Entry { let src: URL; let dst: URL; let isDir: Bool; let size: Int64; let isLink: Bool }

    static func volumePath(_ url: URL) -> String? {
        (try? url.resourceValues(forKeys: [.volumeURLKey]))?.volume?.path
    }

    static func transfer(move: Bool, items: [JobItem], control: JobControl) throws {
        let fm = FileManager.default
        control.setCurrent("Preparing…")
        control.initItems(items.count)
        for it in items where it.replace {
            try control.checkpoint()
            if let d = it.dst { try fm.trashItem(at: d, resultingItemURL: nil) }
        }
        var renames: [(Int, URL, URL)] = []
        var entries: [Entry] = []
        var tops: [Int] = []
        var dirs: [URL] = []
        var prog = Array(repeating: ItemProgress(), count: items.count)
        var packed: [URL: [(item: Int, inner: String, dst: URL)]] = [:]     // items inside archives
        var packedBytes: Int64 = 0, packedFiles = 0
        var phone: [(item: Int, src: URL, dst: URL, files: [(url: URL, size: Int64, modified: Date?)])] = []
        for (i, it) in items.enumerated() {
            try control.checkpoint()
            guard let dst = it.dst else { continue }
            if Phone.isPhone(it.src) {
                let files = try Phone.shared.files(it.src)
                prog[i].total = files.reduce(0) { $0 + $1.size }
                prog[i].filesTotal = files.count
                packedBytes += prog[i].total
                packedFiles += files.count
                phone.append((i, it.src, dst, files))
            } else if let loc = Archive.locate(it.src), !loc.inner.isEmpty {
                let below = try Archive.entries(loc.archive).filter { !$0.isDir && ($0.path == loc.inner || $0.path.hasPrefix(loc.inner + "/")) }
                prog[i].total = below.reduce(0) { $0 + $1.size }
                prog[i].filesTotal = below.count
                packedBytes += prog[i].total
                packedFiles += below.count
                packed[loc.archive, default: []].append((i, loc.inner, dst))
            } else if move, let a = volumePath(it.src), let b = volumePath(dst.deletingLastPathComponent()), a == b {
                renames.append((i, it.src, dst))               // same drive: a rename, instant
                prog[i].filesTotal = 1
            } else {
                let before = entries.count
                try scan(it.src, dst, &entries, &dirs, control)
                for e in entries[before...] { tops.append(i); prog[i].total += e.size; if !e.isDir { prog[i].filesTotal += 1 } }
            }
        }
        let totalBytes = entries.reduce(Int64(0)) { $0 + $1.size } + packedBytes
        control.setTotals(bytes: totalBytes, files: renames.count + entries.filter { !$0.isDir }.count + packedFiles)
        control.setItemTotals(prog)

        for p in phone {                                        // fetched over Wi-Fi or cable, file by file
            control.setItem(p.item)
            for f in p.files {
                try control.checkpoint()
                let rest = String(f.url.path.dropFirst(p.src.path.count).drop(while: { $0 == "/" }))
                let out = rest.isEmpty ? p.dst : p.dst.appendingPathComponent(rest)
                try fm.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
                control.setCurrent(out.lastPathComponent)
                control.setFile(f.size)
                try Phone.shared.download(f.url, to: out, checkpoint: { try control.checkpoint() }) { n in control.addBytes(Int64(n)) }
                if let d = f.modified { try? fm.setAttributes([.modificationDate: d], ofItemAtPath: out.path) }
                control.addFile()
            }
            control.markItemDone(p.item)
        }
        for (archive, list) in packed {                        // "copying" out of an archive is unpacking
            try Archive.extract(archive, targets: list.map { ($0.inner, $0.dst) },
                                checkpoint: { try control.checkpoint() },
                                startFile: { t, name, size in control.setItem(list[t].item); control.setCurrent(name); control.setFile(size) },
                                wrote: { control.addBytes($0) },
                                endFile: { control.addFile() })
            for p in list { control.markItemDone(p.item) }
        }

        for (i, src, dst) in renames {
            try control.checkpoint()
            control.setItem(i)
            control.setCurrent(src.lastPathComponent)
            try fm.moveItem(at: src, to: dst)
            control.addFile()
            control.markItemDone(i)
        }
        var lastTop = ""
        var lastIdx = -1
        for (k, e) in entries.enumerated() {
            try control.checkpoint()
            if tops[k] != lastIdx { if lastIdx >= 0 { control.markItemDone(lastIdx) }; lastIdx = tops[k]; control.setItem(lastIdx) }
            if e.isDir {
                try fm.createDirectory(at: e.dst, withIntermediateDirectories: true)
                continue
            }
            if control.snapshotCurrent() != e.src.lastPathComponent { control.setCurrent(e.src.lastPathComponent) }
            _ = lastTop; lastTop = e.src.lastPathComponent
            if e.isLink {
                if !fm.fileExists(atPath: e.dst.path) { try fm.copyItem(at: e.src, to: e.dst) }
            } else {
                try copyFile(e.src, e.dst, size: e.size, control: control)
            }
            control.addFile()
            if move { try fm.removeItem(at: e.src) }
        }
        if lastIdx >= 0 { control.markItemDone(lastIdx) }
        if move {
            for d in dirs.reversed() where (try? fm.contentsOfDirectory(atPath: d.path))?.isEmpty == true {
                try? fm.removeItem(at: d)
            }
        }
    }

    static func scan(_ src: URL, _ dst: URL, _ out: inout [Entry], _ dirs: inout [URL], _ control: JobControl) throws {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        let v = try src.resourceValues(forKeys: Set(keys))
        if v.isSymbolicLink == true { out.append(Entry(src: src, dst: dst, isDir: false, size: 0, isLink: true)); return }
        guard v.isDirectory == true else {
            out.append(Entry(src: src, dst: dst, isDir: false, size: Int64(v.fileSize ?? 0), isLink: false)); return
        }
        out.append(Entry(src: src, dst: dst, isDir: true, size: 0, isLink: false))
        dirs.append(src)
        let base = src.path
        guard let en = fm.enumerator(at: src, includingPropertiesForKeys: keys, options: []) else { return }
        var n = 0
        for case let u as URL in en {
            n += 1
            if n % 200 == 0 { try control.checkpoint() }
            let rel = String(u.path.dropFirst(base.count + 1))
            let d = dst.appendingPathComponent(rel)
            let rv = try? u.resourceValues(forKeys: Set(keys))
            if rv?.isSymbolicLink == true { out.append(Entry(src: u, dst: d, isDir: false, size: 0, isLink: true)); continue }
            if rv?.isDirectory == true {
                out.append(Entry(src: u, dst: d, isDir: true, size: 0, isLink: false)); dirs.append(u)
            } else {
                out.append(Entry(src: u, dst: d, isDir: false, size: Int64(rv?.fileSize ?? 0), isLink: false))
            }
        }
    }

    static func copyFile(_ src: URL, _ dst: URL, size: Int64, control: JobControl) throws {
        let fm = FileManager.default
        control.setFile(size)
        if let a = volumePath(src), let b = volumePath(dst.deletingLastPathComponent()), a == b {
            if fm.fileExists(atPath: dst.path) { try fm.removeItem(at: dst) }
            try fm.copyItem(at: src, to: dst)              // same drive: fast clone
            control.addBytes(size)
            return
        }
        guard let input = FileHandle(forReadingAtPath: src.path) else { throw JobFailure(message: "Cannot read \(src.lastPathComponent)") }
        guard fm.createFile(atPath: dst.path, contents: nil), let output = FileHandle(forWritingAtPath: dst.path) else {
            try? input.close()
            throw JobFailure(message: "Cannot write to \(dst.deletingLastPathComponent().lastPathComponent) — is the drive read-only or full?")
        }
        var finishedOK = false
        defer {
            try? input.close(); try? output.close()
            if !finishedOK { try? fm.removeItem(at: dst) }  // never leave half a file behind
        }
        while true {
            try control.checkpoint()
            var count = 0
            try autoreleasepool {
                let data = try input.read(upToCount: 4 * 1024 * 1024) ?? Data()
                count = data.count
                if count > 0 { try output.write(contentsOf: data) }
            }
            if count == 0 { break }
            control.addBytes(Int64(count))
        }
        finishedOK = true
        if let attrs = try? fm.attributesOfItem(atPath: src.path) {
            var a: [FileAttributeKey: Any] = [:]
            if let d = attrs[.modificationDate] { a[.modificationDate] = d }
            if let p = attrs[.posixPermissions] { a[.posixPermissions] = p }
            try? fm.setAttributes(a, ofItemAtPath: dst.path)
        }
    }

    static func trash(items: [JobItem], permanently: Bool = false, control: JobControl) throws {
        control.setTotals(bytes: 0, files: items.count)
        control.initItems(items.count)
        control.setItemTotals(Array(repeating: ItemProgress(total: 0, filesTotal: 1), count: items.count))
        var failures: [String] = []
        for (i, it) in items.enumerated() {
            try control.checkpoint()
            control.setItem(i)
            control.setCurrent(it.src.lastPathComponent)
            do {
                if permanently { try FileManager.default.removeItem(at: it.src) }
                else { try FileManager.default.trashItem(at: it.src, resultingItemURL: nil) }
            }
            catch {
                failures.append("\(it.src.lastPathComponent): \(error.localizedDescription)")
                let e = error as NSError
                if !permanently && e.domain == NSCocoaErrorDomain && e.code == NSFeatureUnsupportedError { control.addNoTrash(it.src) }
            }
            control.addFile()
            control.markItemDone(i)
        }
        if !failures.isEmpty {
            let what = permanently ? "could not be deleted" : "could not be moved to the Trash (⇧F8 deletes permanently)"
            throw JobFailure(message: "\(failures.count) of \(items.count) \(what). \(failures[0])")
        }
    }
}

extension JobControl {
    func snapshotCurrent() -> String { snapshot().current }
}

// MARK: Queue

@MainActor
final class JobQueue: ObservableObject {
    @Published var jobs: [Job] = []
    @Published var paused = false
    var onFinish: ((Job) -> Void)?
    var onTick: (() -> Void)?
    var onStartFromIdle: (() -> Void)?
    private var timer: Timer?
    private var tickCount = 0

    var hasActive: Bool { jobs.contains { $0.state.isActive } }
    var activeJobs: [Job] { jobs.filter { $0.state.isActive } }
    var hasFinished: Bool { jobs.contains { !$0.state.isActive } }
    var overallFraction: Double {
        let a = activeJobs
        let total = a.reduce(Int64(0)) { $0 + $1.bytesTotal }
        if total > 0 { return min(1, Double(a.reduce(Int64(0)) { $0 + $1.bytesDone }) / Double(total)) }
        let ft = a.reduce(0) { $0 + $1.filesTotal }
        return ft > 0 ? min(1, Double(a.reduce(0) { $0 + $1.filesDone }) / Double(ft)) : 0
    }

    /// Running first, then waiting, then finished (newest first).
    var sortedJobs: [Job] {
        let running = jobs.filter { $0.state == .running || $0.state == .scanning }
        let queued = jobs.filter { $0.state == .queued }
        let done = jobs.filter { !$0.state.isActive }.sorted { ($0.finished ?? .distantPast) > ($1.finished ?? .distantPast) }
        return running + queued + done
    }

    func add(kind: JobKind, title: String, items: [JobItem], destDir: URL?) {
        let wasIdle = !hasActive
        let job = Job(kind: kind, title: title, items: items, destDir: destDir)
        jobs.append(job)
        if jobs.count > 40 { jobs.removeAll { !$0.state.isActive && jobs.count > 40 && $0.id != job.id } }
        if wasIdle { onStartFromIdle?() }
        startTimer()
        pump()
    }

    func togglePause() {
        paused.toggle()
        for j in jobs where !j.kind.deletes && (j.state == .running || j.state == .scanning) { j.control.setPaused(paused) }
        if !paused { pump() }
    }

    func cancel(_ job: Job) {
        if job.state == .queued {
            job.state = .cancelled; job.finished = Date()
            objectWillChange.send()
            onFinish?(job)
        } else if job.state.isActive {
            job.control.setPaused(false)
            job.control.cancel()
        }
    }

    func remove(_ job: Job) { jobs.removeAll { $0.id == job.id } }

    func clearFinished() { jobs.removeAll { !$0.state.isActive } }

    /// Starts the next copy/move (one at a time) and any delete that does not touch a running job.
    private func pump() {
        if !paused, !jobs.contains(where: { !$0.kind.deletes && ($0.state == .running || $0.state == .scanning) }),
           let next = jobs.first(where: { !$0.kind.deletes && $0.state == .queued }) {
            start(next)
        }
        if !jobs.contains(where: { $0.kind.deletes && ($0.state == .running || $0.state == .scanning) }),
           let del = jobs.first(where: { $0.kind.deletes && $0.state == .queued }) {
            let busy = jobs.filter { !$0.kind.deletes && ($0.state == .running || $0.state == .scanning) }.flatMap { $0.touchedPaths }
            let clash = del.touchedPaths.contains { p in busy.contains { b in b == p || b.hasPrefix(p + "/") || p.hasPrefix(b + "/") } }
            if !clash { start(del) }
        }
    }

    private func start(_ job: Job) {
        job.state = .scanning
        job.started = Date()
        job.lastTick = Date()
        let kind = job.kind, items = job.items, control = job.control
        if paused && !kind.deletes { control.setPaused(true) }
        Task.detached(priority: .utility) {
            let err: String? = {
                do {
                    switch kind {
                    case .copy:  try JobRunner.transfer(move: false, items: items, control: control)
                    case .move:  try JobRunner.transfer(move: true, items: items, control: control)
                    case .trash: try JobRunner.trash(items: items, control: control)
                    case .erase: try JobRunner.trash(items: items, permanently: true, control: control)
                    }
                    return nil
                } catch is JobCancelled {
                    return "__cancelled"
                } catch {
                    return error.localizedDescription
                }
            }()
            await MainActor.run { self.finish(job, err) }
        }
    }

    private func finish(_ job: Job, _ err: String?) {
        let s = job.control.snapshot()
        job.bytesDone = s.bytes; job.filesDone = s.files; job.current = ""
        job.itemProgress = s.items; job.curItem = s.curItem
        if err == nil { for i in job.itemProgress.indices { job.itemProgress[i].done = true } }
        job.finished = Date()
        if err == "__cancelled" { job.state = .cancelled }
        else if let err { job.state = .failed; job.error = err }
        else { job.state = .done; job.bytesTotal = max(job.bytesTotal, s.bytes) }
        objectWillChange.send()
        onFinish?(job)
        pump()
        if !hasActive { timer?.invalidate(); timer = nil }
    }

    private func startTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        let now = Date()
        for j in jobs where j.state == .scanning || j.state == .running {
            let s = j.control.snapshot()
            if s.ready && j.state == .scanning { j.state = .running; objectWillChange.send() }
            j.bytesTotal = s.totalBytes; j.filesTotal = s.totalFiles
            j.bytesDone = s.bytes; j.filesDone = s.files; j.current = s.current
            j.itemProgress = s.items; j.curItem = s.curItem; j.fileDone = s.fileDone; j.fileTotal = s.fileTotal
            let dt = now.timeIntervalSince(j.lastTick)
            if dt >= 0.5 {
                let inst = Double(s.bytes - j.lastBytes) / dt
                j.speed = j.speed == 0 ? inst : j.speed * 0.6 + inst * 0.4
                j.lastBytes = s.bytes; j.lastTick = now
            }
        }
        objectWillChange.send()
        tickCount += 1
        if tickCount % 12 == 0 { onTick?() }
    }
}
