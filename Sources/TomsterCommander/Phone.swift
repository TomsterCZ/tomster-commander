import SwiftUI

/// An iPhone on the same Wi-Fi (or cable), shown like a drive: its camera roll, read-only.
/// A place on it is written as /iPhone/100APPLE/IMG_0001.HEIC. Talks to the phone with the library macOS itself uses
/// (MobileDevice, a private framework), so nothing has to be installed. The Mac must already be trusted by the phone,
/// and "Show this iPhone when on Wi-Fi" must be on in Finder for a connection without a cable.
final class Phone: @unchecked Sendable {
    static let shared = Phone()
    static let root = "/iPhone"
    private(set) var name: String?           // set on the main thread while a phone is there

    struct Entry {
        let name: String
        let isDir: Bool
        let size: Int64
        let modified: Date?
    }

    struct Failure: Error, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func isPhone(_ url: URL) -> Bool { url.path == root || url.path.hasPrefix(root + "/") }

    /// Called on the main thread when a phone appears or goes away; the value is its name, or nil.
    var onChange: ((String?) -> Void)?

    /// A phone on Wi-Fi drops off whenever it dozes. Its drive stays for this long, so nothing jumps away from you.
    private static let patience: TimeInterval = 15 * 60
    private var giveUp: DispatchWorkItem?    // main thread only

    private let lock = NSRecursiveLock()
    private let trace = PhoneTrace.shared
    private let discovery = DispatchQueue(label: "tc.phone.discovery")
    private final class Endpoint: @unchecked Sendable {
        let raw: Ref
        init(_ raw: Ref) { self.raw = raw; _ = Unmanaged<AnyObject>.fromOpaque(raw).retain() }
        deinit { Unmanaged<AnyObject>.fromOpaque(raw).release() }
    }
    private var devices: [Endpoint] = [] // discovery queue only
    private var active: Endpoint?         // AFC lock only
    private var needsRefresh = false
    private var heartbeat: Timer?
    var browsing: (() -> Bool)?
    var renamed: (() -> Void)?
    var recovered: (() -> Void)?
    private var lastUse = 0.0
    private let priority = NSLock()
    private var waitingPreviews = 0

    private func acquireForPreview() {
        priority.lock()
        waitingPreviews += 1
        priority.unlock()
        lock.lock()
        priority.lock()
        waitingPreviews -= 1
        priority.unlock()
    }

    private func yieldToPreviews() throws {
        while true {
            priority.lock()
            let pending = waitingPreviews > 0
            priority.unlock()
            if !pending { return }
            try Task.checkCancellation()
            Thread.sleep(forTimeInterval: 0.005)
        }
    }

    private var parallelFailed = false
    private var second: Ref?
    private var secondService: Ref?
    private var service: UnsafeMutableRawPointer?
    private var afc: UnsafeMutableRawPointer?
    private var subscription: UnsafeMutableRawPointer?

    // MARK: The system library

    private typealias Ref = UnsafeMutableRawPointer
    private typealias Seek = @convention(c) (Ref, Int, UInt64, Int32, Int32) -> Int32
    private typealias Tell = @convention(c) (Ref, Int, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias Interface = @convention(c) (Ref) -> Int32
    private typealias Identifier = @convention(c) (Ref) -> Unmanaged<CFString>?
    private struct API {
        let seek: Seek?
        let tell: Tell?
        let interface: Interface?
        let identifier: Identifier?
        let subscribe: @convention(c) (@convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?) -> Void, UInt32, UInt32, UnsafeMutableRawPointer?, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
        let connect, disconnect, validate, startSession, stopSession, isPaired: @convention(c) (UnsafeMutableRawPointer) -> Int32
        let copyValue: @convention(c) (UnsafeMutableRawPointer, CFString?, CFString) -> Unmanaged<CFTypeRef>?
        let startService: @convention(c) (UnsafeMutableRawPointer, CFString, CFDictionary?, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
        let socket: @convention(c) (UnsafeMutableRawPointer) -> Int32
        let secureContext: @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
        let afcCreate: @convention(c) (CFAllocator?, Int32, Int32, Int32, Int32) -> UnsafeMutableRawPointer?
        let afcSecure: @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> Int32
        let afcClose: @convention(c) (UnsafeMutableRawPointer) -> Int32
        let dirOpen: @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
        let dirRead: @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32
        let dirClose: @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> Int32
        let infoOpen: @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
        let infoRead: @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32
        let infoClose: @convention(c) (UnsafeMutableRawPointer) -> Int32
        let fileOpen: @convention(c) (UnsafeMutableRawPointer, UnsafePointer<CChar>, UInt64, UnsafeMutablePointer<Int>) -> Int32
        let fileRead: @convention(c) (UnsafeMutableRawPointer, Int, UnsafeMutableRawPointer, UnsafeMutablePointer<Int>) -> Int32
        let fileClose: @convention(c) (UnsafeMutableRawPointer, Int) -> Int32
    }

    private static let api: API? = {
        guard let lib = dlopen("/Library/Apple/System/Library/PrivateFrameworks/MobileDevice.framework/MobileDevice", RTLD_NOW) else { return nil }
        var complete = true
        func f<T>(_ name: String) -> T {
            guard let p = dlsym(lib, name) else { complete = false; return unsafeBitCast(UnsafeMutableRawPointer(bitPattern: 1)!, to: T.self) }
            return unsafeBitCast(p, to: T.self)
        }
        func optional<T>(_ symbol: String) -> T? {
            guard let p = dlsym(lib, symbol) else { return nil }
            return unsafeBitCast(p, to: T.self)
        }
        let api = API(seek: optional("AFCFileRefSeek"), tell: optional("AFCFileRefTell"),
                      interface: optional("AMDeviceGetInterfaceType"), identifier: optional("AMDeviceCopyDeviceIdentifier"),
                      subscribe: f("AMDeviceNotificationSubscribe"), connect: f("AMDeviceConnect"), disconnect: f("AMDeviceDisconnect"),
                      validate: f("AMDeviceValidatePairing"), startSession: f("AMDeviceStartSession"), stopSession: f("AMDeviceStopSession"),
                      isPaired: f("AMDeviceIsPaired"), copyValue: f("AMDeviceCopyValue"), startService: f("AMDeviceSecureStartService"),
                      socket: f("AMDServiceConnectionGetSocket"), secureContext: f("AMDServiceConnectionGetSecureIOContext"),
                      afcCreate: f("AFCConnectionCreate"), afcSecure: f("AFCConnectionSetSecureContext"), afcClose: f("AFCConnectionClose"),
                      dirOpen: f("AFCDirectoryOpen"), dirRead: f("AFCDirectoryRead"), dirClose: f("AFCDirectoryClose"),
                      infoOpen: f("AFCFileInfoOpen"), infoRead: f("AFCKeyValueRead"), infoClose: f("AFCKeyValueClose"),
                      fileOpen: f("AFCFileRefOpen"), fileRead: f("AFCFileRefRead"), fileClose: f("AFCFileRefClose"))
        return complete ? api : nil
    }()

    // MARK: Watching for a phone

    /// Starts listening; call on the main thread.
    func watch() {
        guard subscription == nil else { return }
        guard let api = Phone.api else {
            trace.log("framework.missing", state: "MobileDevice unavailable")
            return
        }
        var sub: Ref?
        let code = api.subscribe({ info, _ in
            // the notification is a struct: the device first, then what happened (1 connected, 2 gone)
            let device = info.load(as: UnsafeMutableRawPointer.self)
            let what = info.load(fromByteOffset: MemoryLayout<UnsafeMutableRawPointer>.size, as: UInt32.self)
            Phone.shared.changed(device, connected: what == 1, gone: what == 2)
        }, 0, 0, nil, &sub)
        trace.log("subscribe", "rc=\(code) seek=\(api.seek != nil && api.tell != nil) identity=\(api.identifier != nil)")
        guard code == 0 else { return }
        subscription = sub
        heartbeat = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            guard let self, self.browsing?() == true,
                  !UserDefaults.standard.bool(forKey: "phoneDisableHeartbeat") else { return }
            self.probe(manual: false)
        }
    }

    // Keep discovery responsive even during a blocking read or a copy retry.
    private func changed(_ d: Ref, connected: Bool, gone: Bool) {
        guard connected || gone else { return }
        let endpoint = Endpoint(d)
        discovery.async {
            let previous = self.devices.first
            if connected {
                if !self.devices.contains(where: { $0.raw == endpoint.raw }) { self.devices.append(endpoint) }
            } else {
                self.devices.removeAll { $0.raw == endpoint.raw }
            }
            let current = self.devices.first
            self.trace.log(connected ? "attach" : "detach", "routes=\(self.devices.count)",
                           state: current == nil ? "Out of reach" : nil)
            guard previous !== current else { return }
            DispatchQueue.main.async { self.announce(current != nil) }
            DispatchQueue.global(qos: .utility).async {
                self.lock.lock(); defer { self.lock.unlock() }
                if self.active === previous { self.close() }
            }
        }
    }

    private func announce(_ found: Bool) {
        giveUp?.cancel()
        giveUp = nil
        if found {
            name = name ?? "iPhone"
            onChange?(name)
        } else if name != nil {
            let work = DispatchWorkItem { [weak self] in self?.name = nil; self?.onChange?(nil) }
            giveUp = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Phone.patience, execute: work)
        }
    }

    private struct LinkError: Error, LocalizedError {
        let stage: String
        let code: Int32
        var errorDescription: String? {
            "iPhone unavailable (\(stage), \(code)). Unlock it, check Wi-Fi and trust, then press ⌘R."
        }
    }

    private func check(_ code: Int32, _ stage: String) throws {
        if code != 0 { throw LinkError(stage: stage, code: code) }
    }

    private func failed(_ e: LinkError) {
        trace.log("failure", "\(e.stage) rc=\(e.code) hex=0x\(String(UInt32(bitPattern: e.code), radix: 16))",
                  state: "Failed at \(e.stage)")
        close()
    }

    private func retrying<T>(_ label: String, delays: [Int] = [1, 2, 4],
                             checkpoint: () throws -> Void = {}, _ body: () throws -> T) throws -> T {
        var attempt = 0
        while true {
            try Task.checkCancellation()
            try checkpoint()
            do {
                let value = try body()
                if attempt > 0 { trace.log("recovered", "\(label) retries=\(attempt)") }
                return value
            } catch let error as LinkError {
                failed(error)
                guard attempt < delays.count else { throw error }
                let delay = delays[attempt]
                attempt += 1
                trace.log("retry", "\(label) attempt=\(attempt) delay=\(delay)s", state: "Reconnecting")
                for _ in 0..<(delay * 10) {
                    try Task.checkCancellation()
                    try checkpoint()
                    Thread.sleep(forTimeInterval: 0.1)
                }
            }
        }
    }

    private func connection() throws -> (API, Ref) {
        guard let api = Phone.api else { throw Failure(message: "MobileDevice unavailable") }
        let endpoint = discovery.sync { devices.first }
        if active !== endpoint { close() }
        guard let endpoint else { throw LinkError(stage: "discovery", code: -1) }
        lastUse = PhoneTrace.now
        if let afc { return (api, afc) }
        let d = endpoint.raw
        let route = [1: "USB", 2: "Wi-Fi"][Int(api.interface?(d) ?? 0)] ?? "unknown"
        let t = PhoneTrace.now
        trace.log("connect", "route=\(route)", state: "Connecting via \(route)")
        try check(api.connect(d), "connect")
        defer { _ = api.disconnect(d) }
        guard api.isPaired(d) == 1 else { throw LinkError(stage: "pairing", code: -1) }
        trace.log("connected", "ms=\(PhoneTrace.ms(t))")
        try check(api.validate(d), "validate")
        try check(api.startSession(d), "session")
        defer { _ = api.stopSession(d) }
        trace.log("session", "ms=\(PhoneTrace.ms(t))")
        let (svc, c) = try openChannel(api, d)
        if UserDefaults.standard.bool(forKey: "phoneParallel") && !parallelFailed {
            do {
                let pair = try openChannel(api, d)
                guard pair.1 != c else { throw LinkError(stage: "parallel.alias", code: -1) }
                secondService = pair.0
                second = pair.1
                trace.log("parallel.ready", "ms=\(PhoneTrace.ms(t))")
            } catch {
                parallelFailed = true
                trace.log("parallel.fallback", "open rc=\((error as? LinkError)?.code ?? -1)")
            }
        }
        active = endpoint
        service = svc
        afc = c
        trace.log("ready", "route=\(route) ms=\(PhoneTrace.ms(t))", state: "Connected via \(route)")
        if let real = api.copyValue(d, nil, "DeviceName" as CFString)?.takeRetainedValue() as? String {
            DispatchQueue.main.async {
                guard self.discovery.sync(execute: { self.devices.first === endpoint }) else { return }
                if self.name != real { self.name = real; self.renamed?() }
            }
        }
        return (api, c)
    }

    private func openChannel(_ api: API, _ d: Ref) throws -> (Ref, Ref) {
        var svc: Ref?
        try check(api.startService(d, "com.apple.afc" as CFString, nil, &svc), "service")
        guard let svc, let c = api.afcCreate(nil, api.socket(svc), 0, 0, 0) else {
            throw LinkError(stage: "afc.create", code: -1)
        }
        if let tls = api.secureContext(svc) { _ = api.afcSecure(c, tls) }
        return (svc, c)
    }

    private func close() {
        if let second { _ = Phone.api?.afcClose(second) }
        second = nil
        secondService = nil
        if let afc { _ = Phone.api?.afcClose(afc) }
        afc = nil
        service = nil
        active = nil
    }

    func probe(manual: Bool) {
        DispatchQueue.global(qos: .utility).async {
            guard self.lock.try() else { self.trace.log("probe.busy"); return }
            defer { self.lock.unlock() }
            guard manual || PhoneTrace.now - self.lastUse >= 14 else { return }
            let t = PhoneTrace.now
            self.trace.log("probe.start", manual ? "manual" : "idle")
            do {
                let (api, c) = try self.connection()
                _ = try self.info(api, c, "/DCIM")
                self.trace.log("probe.ok", "ms=\(PhoneTrace.ms(t))", state: "Responding")
                if self.needsRefresh {
                    self.needsRefresh = false
                    DispatchQueue.main.async { self.recovered?() }
                }
            } catch let e as LinkError {
                self.failed(e)
            } catch { self.trace.log("probe.failed") }
        }
    }

    private func remote(_ url: URL) -> String { "/DCIM" + String(url.path.dropFirst(Phone.root.count)) }

    private func info(_ api: API, _ c: Ref, _ path: String) throws -> Entry {
        var kv: Ref?
        let start = PhoneTrace.now
        defer {
            let elapsed = PhoneTrace.ms(start)
            if elapsed >= 1000 { trace.log("stat.slow", "ms=\(elapsed)") }
        }
        try check(api.infoOpen(c, path, &kv), "stat.open")
        guard let kv else { throw LinkError(stage: "stat.handle", code: -1) }
        defer { _ = api.infoClose(kv) }
        var values: [String: String] = [:]
        while true {
            var k: UnsafeMutablePointer<CChar>?, v: UnsafeMutablePointer<CChar>?
            try check(api.infoRead(kv, &k, &v), "stat.read")
            guard let key = k, let value = v else { break }
            values[String(cString: key)] = String(cString: value)
        }
        guard let type = values["st_ifmt"], type != "S_IFREG" || values["st_size"].flatMap({ Int64($0) }) != nil else { throw LinkError(stage: "stat.incomplete", code: -1) }
        let nanos = values["st_mtime"].flatMap(Double.init)
        return Entry(name: (path as NSString).lastPathComponent, isDir: type == "S_IFDIR",
                     size: values["st_size"].flatMap { Int64($0) } ?? 0, modified: nanos.map { Date(timeIntervalSince1970: $0 / 1e9) })
    }

    private func names(_ api: API, _ c: Ref, _ path: String) throws -> [String] {
        var dir: Ref?
        try check(api.dirOpen(c, path, &dir), "dir.open")
        guard let dir else { throw LinkError(stage: "dir.handle", code: -1) }
        defer { _ = api.dirClose(c, dir) }
        var out: [String] = []
        while true {
            try Task.checkCancellation()
            var n: UnsafeMutablePointer<CChar>?
            try check(api.dirRead(c, dir, &n), "dir.read")
            guard let p = n else { return out }
            let s = String(cString: p)
            if s != "." && s != ".." && !s.contains("/") { out.append(s) }
        }
    }

    // Listing names is a single directory operation. Stat only rows requested by a pane.
    func liveNames(_ url: URL, showHidden: Bool) throws -> [String] {
        let start = PhoneTrace.now
        lock.lock(); defer { lock.unlock() }
        let wait = PhoneTrace.ms(start)
        do {
            let entries = try retrying("names") {
                let (api, c) = try connection()
                return try names(api, c, remote(url))
            }.filter { showHidden || !$0.hasPrefix(".") }
            trace.log("live.names", "count=\(entries.count) waitMs=\(wait) ms=\(PhoneTrace.ms(start))")
            return entries
        } catch {
            if error is LinkError { needsRefresh = true }
            trace.log(error is CancellationError ? "live.cancel" : "live.failed")
            throw error
        }
    }

    private final class Lane: @unchecked Sendable {
        let handle: Ref
        var entries: [Entry] = []
        var error: Error?
        var worst = 0
        init(_ handle: Ref) { self.handle = handle }
    }

    /// The caller owns the AFC lock until both lanes join. Never share a handle between lanes.
    func metadata(_ urls: [URL], sorting: Bool) throws -> [Entry] {
        let start = PhoneTrace.now
        try yieldToPreviews()
        lock.lock()
        defer { lock.unlock() }
        let wait = PhoneTrace.ms(start)
        return try retrying("metadata", delays: [1, 2]) {
            let (api, c) = try connection()
            let lanes = [Lane(c)] + (second.map { [Lane($0)] } ?? [])
            try Task.checkCancellation()
            let paths = urls.map(remote)
            DispatchQueue.concurrentPerform(iterations: lanes.count) { i in
                let lane = lanes[i]
                do {
                    for j in stride(from: i, to: paths.count, by: lanes.count) {
                        let t = PhoneTrace.now
                        lane.entries.append(try self.info(api, lane.handle, paths[j]))
                        lane.worst = max(lane.worst, PhoneTrace.ms(t))
                    }
                } catch { lane.error = error }
            }
            if lanes.count > 1, lanes.contains(where: { $0.error != nil }) {
                parallelFailed = true
                trace.log("parallel.fallback", "retrying with one connection")
            }
            for lane in lanes {
                if let error = lane.error { throw error }
            }
            let elapsed = PhoneTrace.ms(start)
            let rate = urls.count * 1000 / max(1, elapsed)
            trace.log("live.batch", "mode=\(sorting ? "sort" : "visible") lanes=\(lanes.count) count=\(urls.count) waitMs=\(wait) ms=\(elapsed) rowsPerSec=\(rate) maxStatMs=\(lanes.map(\.worst).max() ?? 0)")
            return lanes.flatMap { $0.entries }
        }
    }

    func resetParallel() {
        DispatchQueue.global(qos: .utility).async {
            self.lock.lock(); defer { self.lock.unlock() }
            self.parallelFailed = false
            self.close()
            self.trace.log("parallel.setting", "enabled=\(UserDefaults.standard.bool(forKey: "phoneParallel"))", state: "Ready to reconnect")
        }
    }

    func list(_ url: URL, visibleOnly: Bool = false,
              progress: (([Entry], Int) -> Void)? = nil) throws -> [Entry] {
        let start = PhoneTrace.now
        trace.log("list.start", "depth=\(url.pathComponents.count - 2)")
        lock.lock(); defer { lock.unlock() }
        let path = remote(url)
        do {
            let all = try retrying("list") {
                let (api, c) = try connection()
                return try names(api, c, path)
            }.filter { !visibleOnly || !$0.hasPrefix(".") }
            trace.log("list.names", "count=\(all.count) ms=\(PhoneTrace.ms(start))")
            var out: [Entry] = []
            var worst = 0
            let origin = active
            let id = identity()
            var last = PhoneTrace.now
            for name in all {
                let t = PhoneTrace.now
                let entry = try retrying("stat") {
                    let (api, c) = try connection()
                    if active !== origin && (id == nil || identity() != id) {
                        throw Failure(message: "Device changed. Refresh the folder with ⌘R.")
                    }
                    return try info(api, c, path + "/" + name)
                }
                out.append(entry)
                worst = max(worst, PhoneTrace.ms(t))
                if out.count == 24 || PhoneTrace.now - last > 2 {
                    trace.log("list.progress", "read=\(out.count)/\(all.count) maxStatMs=\(worst)")
                    progress?(out, all.count)
                    last = PhoneTrace.now
                }
            }
            trace.log("list.done", "count=\(out.count) ms=\(PhoneTrace.ms(start)) maxStatMs=\(worst)")
            return out
        } catch {
            if let link = error as? LinkError, !link.stage.hasPrefix("stat.") { needsRefresh = true }
            trace.log(error is CancellationError ? "list.cancel" : "list.failed")
            throw error
        }
    }

    private func identity() -> String? {
        guard let d = active?.raw, let value = Phone.api?.identifier?(d)?.takeRetainedValue() else { return nil }
        return value as String
    }

    func files(_ url: URL) throws -> [(url: URL, size: Int64, modified: Date?)] {
        lock.lock(); defer { lock.unlock() }
        let me = try retrying("stat") {
            let (api, c) = try connection()
            return try info(api, c, remote(url))
        }
        if !me.isDir { return [(url, me.size, me.modified)] }
        return try list(url).flatMap { e -> [(URL, Int64, Date?)] in
            let child = url.appendingPathComponent(e.name)
            return e.isDir ? try files(child).map { ($0.url, $0.size, $0.modified) } : [(child, e.size, e.modified)]
        }
    }

    private func withFile<T>(_ path: String, _ body: (API, Ref, Int) throws -> T) throws -> T {
        let (api, c) = try connection()
        var ref = 0
        try check(api.fileOpen(c, path, 1, &ref), "file.open")
        guard ref != 0 else { throw LinkError(stage: "file.handle", code: -1) }
        defer { _ = api.fileClose(c, ref) } // unwind before invalidating the connection
        return try body(api, c, ref)
    }

    private func read(_ api: API, _ c: Ref, _ ref: Int, into bytes: inout [UInt8]) throws -> Int {
        let start = PhoneTrace.now
        defer {
            let elapsed = PhoneTrace.ms(start)
            if elapsed >= 1000 { trace.log("read.slow", "ms=\(elapsed)") }
        }
        var n = bytes.count
        try check(bytes.withUnsafeMutableBytes { api.fileRead(c, ref, $0.baseAddress!, &n) }, "file.read")
        guard n >= 0, n <= bytes.count else { throw LinkError(stage: "file.length", code: -1) }
        return n
    }

    static func jpegHeaderComplete(_ data: Data) -> Bool {
        guard data.starts(with: [0xff, 0xd8]) else { return false }
        let bytes = [UInt8](data)
        var i = 2
        while i + 3 < bytes.count && bytes[i] == 0xff {
            if bytes[i + 1] == 0xff { i += 1; continue }
            if bytes[i + 1] == 0xda || bytes[i + 1] == 0xd9 { return true }
            let length = Int(bytes[i + 2]) * 256 + Int(bytes[i + 3])
            guard length >= 2 else { return false }
            i += 2 + length
        }
        return false
    }

    struct PreviewPositionError: Error {}

    struct PreviewSeed {
        let data: Data
        fileprivate let source: String?
        fileprivate let entry: Entry
        fileprivate let path: String
    }

    /// Stop as soon as ImageIO can decode a thumbnail or the format rules out more header data.
    func prefix(_ url: URL, inspect: (Data, Bool) -> Bool) throws -> PreviewSeed {
        let start = PhoneTrace.now
        acquireForPreview()
        defer { lock.unlock() }
        let wait = PhoneTrace.ms(start)
        return try retrying("preview", delays: []) {
            let path = remote(url)
            return try withFile(path) { api, c, ref in
                let entry = try info(api, c, path)
                var data = Data()
                defer { trace.log("preview.prefix", "bytes=\(data.count) waitMs=\(wait) ms=\(PhoneTrace.ms(start))") }
                for limit in [32768, 65536, 131072, 262144] {
                    let end = min(limit, Int(clamping: entry.size))
                    while data.count < end {
                        try Task.checkCancellation()
                        var bytes = [UInt8](repeating: 0, count: end - data.count)
                        let n = try read(api, c, ref, into: &bytes)
                        guard n > 0 else { throw LinkError(stage: "preview.short", code: -1) }
                        data.append(contentsOf: bytes.prefix(n))
                    }
                    try Task.checkCancellation()
                    let complete = Int64(data.count) == entry.size
                    if inspect(data, complete) || complete { break }
                }
                return PreviewSeed(data: data, source: identity(), entry: entry, path: path)
            }
        }
    }

    func download(_ url: URL, to target: URL, preview: Bool = false, seed: PreviewSeed? = nil,
                  checkpoint: () throws -> Void = {}, chunk: (Int) throws -> Void) throws {
        if preview { acquireForPreview() } else { lock.lock() }
        defer { lock.unlock() }
        try Task.checkCancellation()
        try checkpoint()
        let path = remote(url)
        let start = PhoneTrace.now
        let kind = preview ? "preview" : "copy"
        trace.log(kind + ".start")
        let fm = FileManager.default
        let part = target.deletingLastPathComponent().appendingPathComponent(".tc-\(UUID().uuidString).part")
        guard fm.createFile(atPath: part.path, contents: nil) else { throw Failure(message: "Cannot create temporary file") }
        defer { try? fm.removeItem(at: part) }
        let out = try FileHandle(forWritingTo: part)
        defer { try? out.close() }
        var original: Entry?
        var sourceID: String?
        var offset: Int64 = 0
        var buffer = [UInt8](repeating: 0, count: 1 << 18)
        var last = start
        var reused = 0
        var finished = false
        defer {
            let ms = PhoneTrace.ms(start)
            let transferred = offset - Int64(reused)
            let speed = Double(transferred) / Double(max(1, ms)) / 1000
            trace.log(kind + (finished ? ".done" : ".stopped"),
                      "bytes=\(offset) reused=\(reused) ms=\(ms) MBps=\(String(format: "%.2f", speed))")
        }
        try retrying(kind, delays: preview ? [] : [1, 2, 4, 8, 15, 30], checkpoint: checkpoint) {
            try withFile(path) { api, c, ref in
                let file = try info(api, c, path)
                if let original {
                    guard let sourceID, sourceID == identity(), original.size == file.size,
                          original.modified != nil, original.modified == file.modified else {
                        trace.log("resume.refused")
                        throw Failure(message: "Cannot verify the original iPhone file. Start a new copy.")
                    }
                } else {
                    sourceID = identity()
                    original = file
                    trace.log(kind + ".size", "bytes=\(file.size)")
                }
                if preview, let seed, seed.path == path, let id = seed.source, id == sourceID,
                   seed.entry.size == file.size, seed.entry.modified != nil, seed.entry.modified == file.modified,
                   let seek = api.seek, let tell = api.tell {
                    var position: UInt64 = 0
                    let skip = UInt64(seed.data.count)
                    if seek(c, ref, skip, 0, 0) == 0, tell(c, ref, &position) == 0, position == skip {
                        try out.write(contentsOf: seed.data)
                        reused = seed.data.count
                        offset = Int64(reused)
                    } else {
                        trace.log("preview.seekFailed")
                        throw PreviewPositionError()
                    }
                } else if offset > 0 {
                    var position: UInt64 = 0
                    guard let seek = api.seek, let tell = api.tell,
                          seek(c, ref, UInt64(offset), 0, 0) == 0,
                          tell(c, ref, &position) == 0, position == UInt64(offset) else {
                        trace.log("resume.unsupported")
                        throw Failure(message: "Cannot verify the iPhone resume position. Start a new copy.")
                    }
                    trace.log("resume", "offset=\(offset)")
                }
                while true {
                    try Task.checkCancellation()
                    try checkpoint()
                    let n = try read(api, c, ref, into: &buffer)
                    if n == 0 { break }
                    guard offset + Int64(n) <= file.size else { throw Failure(message: "The iPhone file grew during transfer") }
                    try out.write(contentsOf: buffer.prefix(n))
                    offset += Int64(n)
                    try chunk(n)
                    if PhoneTrace.now - last > 3 {
                        trace.log(kind + ".progress", "bytes=\(offset)/\(file.size) ms=\(PhoneTrace.ms(start))")
                        last = PhoneTrace.now
                    }
                }
                guard offset == file.size else { throw LinkError(stage: "file.short", code: -1) }
            }
        }
        try out.close()
        try Task.checkCancellation()
        try checkpoint()
        if fm.fileExists(atPath: target.path) {
            let values = try target.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else { throw Failure(message: "Unsafe destination") }
            _ = try fm.replaceItemAt(target, withItemAt: part, options: .usingNewMetadataOnly)
        } else {
            try fm.moveItem(at: part, to: target)
        }
        finished = true
    }
}

/// "+ iPhone" in the drive bar while no phone is there: says how to get it to appear.
struct AddPhoneButton: View {
    var small = false                        // just the signs, when the drive bar is short of room
    @State private var showing = false

    var body: some View {
        Button { showing.toggle() } label: {
            HStack(spacing: 4) {
                Image(systemName: "plus")
                if small { Image(systemName: "iphone") } else { Text("iPhone") }
            }
            .padding(.horizontal, small ? 6 : 9).padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6).strokeBorder(tcBlue.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
            .foregroundColor(tcBlue)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("Add your iPhone")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Add your iPhone").font(.headline)
                Text("Needed once:")
                Text("1.  Connect it with a cable, unlock it and tap Trust.")
                Text("2.  In Finder choose the iPhone in the sidebar, tick\n     “Show this iPhone when on Wi-Fi” and click Apply.")
                Text("Afterwards, keep the Mac and the iPhone on the same Wi-Fi.\nIt appears here by itself as a drive with your photos.")
                    .foregroundColor(.secondary)
                Divider()
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Looking for an iPhone…").foregroundColor(.secondary)
                }
                Button("Open Finder") { NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser) }
                PhoneReportButton()
            }
            .fixedSize()
            .padding(16)
        }
    }
}
