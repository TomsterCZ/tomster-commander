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
    private var device: UnsafeMutableRawPointer?
    private var devices: [UnsafeMutableRawPointer] = []
    private var service: UnsafeMutableRawPointer?
    private var afc: UnsafeMutableRawPointer?
    private var subscription: UnsafeMutableRawPointer?

    // MARK: The system library

    private typealias Ref = UnsafeMutableRawPointer
    private struct API {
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
        let api = API(subscribe: f("AMDeviceNotificationSubscribe"), connect: f("AMDeviceConnect"), disconnect: f("AMDeviceDisconnect"),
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
        guard subscription == nil, let api = Phone.api else { return }
        var sub: Ref?
        _ = api.subscribe({ info, _ in
            // the notification is a struct: the device first, then what happened (1 connected, 2 gone)
            let device = info.load(as: UnsafeMutableRawPointer.self)
            let what = info.load(fromByteOffset: MemoryLayout<UnsafeMutableRawPointer>.size, as: UInt32.self)
            Phone.shared.changed(device, connected: what == 1, gone: what == 2)
        }, 0, 0, nil, &sub)
        subscription = sub
    }

    /// The same phone can be announced twice (cable and Wi-Fi), so every announcement is kept.
    private func changed(_ d: Ref, connected: Bool, gone: Bool) {
        guard connected || gone else { return }
        if connected { _ = Unmanaged<AnyObject>.fromOpaque(d).retain() }
        DispatchQueue.global(qos: .userInitiated).async {
            self.lock.lock()
            if connected { self.devices.append(d) } else { self.devices.removeAll { $0 == d } }
            if gone && self.device == d { self.close(); self.device = nil }
            if self.device == nil { self.device = self.devices.first }
            // shown as soon as it is there; a locked or sleeping phone says so when it is opened
            let name = self.device.map { self.name(of: $0) ?? self.name ?? "iPhone" }
            self.lock.unlock()
            DispatchQueue.main.async { self.announce(name) }
        }
    }

    /// Main thread: a phone that is there is announced at once, a missing one only after a long wait.
    private func announce(_ found: String?) {
        giveUp?.cancel()
        giveUp = nil
        if let found {
            name = found
            onChange?(found)
        } else if name != nil {
            let work = DispatchWorkItem { [weak self] in self?.name = nil; self?.onChange?(nil) }
            giveUp = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Phone.patience, execute: work)
        }
    }

    /// A connection that went stale while the phone slept is thrown away and made again, once.
    private func retrying<T>(_ body: () throws -> T) throws -> T {
        do { return try body() } catch {
            close()
            Thread.sleep(forTimeInterval: 1.5)
            return try body()
        }
    }

    /// Runs `body` inside a trusted session with the phone.
    private func session<T>(_ d: Ref, _ body: (API) throws -> T) throws -> T {
        guard let api = Phone.api else { throw Failure(message: "This macOS cannot talk to the iPhone") }
        guard api.connect(d) == 0 else { throw Failure(message: "The iPhone does not answer — wake it and keep it on the same Wi-Fi") }
        defer { _ = api.disconnect(d) }
        guard api.isPaired(d) == 1, api.validate(d) == 0 else { throw Failure(message: "The iPhone does not trust this Mac yet — connect it once by cable and tap Trust") }
        guard api.startSession(d) == 0 else { throw Failure(message: "Unlock the iPhone and try again") }
        defer { _ = api.stopSession(d) }
        return try body(api)
    }

    private func name(of d: Ref) -> String? {
        try? session(d) { api in (api.copyValue(d, nil, "DeviceName" as CFString)?.takeRetainedValue() as? String) ?? "iPhone" }
    }

    // MARK: Files

    private func connection() throws -> (API, Ref) {
        if let api = Phone.api, let afc { return (api, afc) }
        guard let d = device else { throw Failure(message: "The iPhone is asleep or out of reach — wake it, then press ⌘R") }
        return try session(d) { api in
            var svc: Ref?
            guard api.startService(d, "com.apple.afc" as CFString, nil, &svc) == 0, let svc,
                  let c = api.afcCreate(nil, api.socket(svc), 0, 0, 0) else { throw Failure(message: "Unlock the iPhone and try again") }
            if let tls = api.secureContext(svc) { _ = api.afcSecure(c, tls) }
            service = svc
            afc = c
            if let real = api.copyValue(d, nil, "DeviceName" as CFString)?.takeRetainedValue() as? String {
                DispatchQueue.main.async { if self.name != real { self.name = real; self.onChange?(real) } }
            }
            return (api, c)
        }
    }

    private func close() {
        if let afc { _ = Phone.api?.afcClose(afc) }
        afc = nil
        service = nil
    }

    /// /iPhone/x/y -> the path on the phone, under the camera roll folder.
    private func remote(_ url: URL) -> String { "/DCIM" + String(url.path.dropFirst(Phone.root.count)) }

    private func info(_ api: API, _ c: Ref, _ path: String) -> Entry? {
        var kv: Ref?
        guard api.infoOpen(c, path, &kv) == 0, let kv else { return nil }
        defer { _ = api.infoClose(kv) }
        var values: [String: String] = [:]
        var k: UnsafeMutablePointer<CChar>?, v: UnsafeMutablePointer<CChar>?
        while api.infoRead(kv, &k, &v) == 0, let key = k, let value = v { values[String(cString: key)] = String(cString: value) }
        let nanos = values["st_mtime"].flatMap(Double.init)
        return Entry(name: (path as NSString).lastPathComponent, isDir: values["st_ifmt"] == "S_IFDIR",
                     size: values["st_size"].flatMap { Int64($0) } ?? 0, modified: nanos.map { Date(timeIntervalSince1970: $0 / 1e9) })
    }

    private func names(_ api: API, _ c: Ref, _ path: String) throws -> [String] {
        var dir: Ref?
        guard api.dirOpen(c, path, &dir) == 0, let dir else { close(); throw Failure(message: "Cannot read the iPhone — unlock it and try again") }
        defer { _ = api.dirClose(c, dir) }
        var out: [String] = [], n: UnsafeMutablePointer<CChar>?
        while api.dirRead(c, dir, &n) == 0, let p = n {
            let s = String(cString: p)
            if s != "." && s != ".." { out.append(s) }
        }
        return out
    }

    /// The content of one folder. `progress` reports how many files have been looked at.
    func list(_ url: URL, progress: ((Int, Int) -> Void)? = nil) throws -> [Entry] {
        lock.lock(); defer { lock.unlock() }
        let path = remote(url)
        let (api, c, all) = try retrying { () -> (API, Ref, [String]) in
            let (api, c) = try connection()
            return (api, c, try names(api, c, path))
        }
        var out: [Entry] = []
        for (i, name) in all.enumerated() {
            if Task.isCancelled { break }
            if let e = info(api, c, path + "/" + name) { out.append(e) }
            if i % 100 == 0 { progress?(i, all.count) }
        }
        return out
    }

    /// Every file at or below `url`, with its size.
    func files(_ url: URL) throws -> [(url: URL, size: Int64, modified: Date?)] {
        lock.lock(); defer { lock.unlock() }
        let (api, c) = try connection()
        guard let me = info(api, c, remote(url)) else { throw Failure(message: "\(url.lastPathComponent) is no longer on the iPhone") }
        if !me.isDir { return [(url, me.size, me.modified)] }
        return try list(url).flatMap { e -> [(URL, Int64, Date?)] in
            let child = url.appendingPathComponent(e.name)
            return e.isDir ? try files(child).map { ($0.url, $0.size, $0.modified) } : [(child, e.size, e.modified)]
        }
    }

    /// Copies one file off the phone, in pieces; `chunk` gets each piece's size and may throw to stop.
    func download(_ url: URL, to target: URL, chunk: (Int) throws -> Void) throws {
        lock.lock(); defer { lock.unlock() }
        var ref = 0
        let (api, c) = try retrying { () -> (API, Ref) in
            let (api, c) = try connection()
            guard api.fileOpen(c, remote(url), 1, &ref) == 0, ref != 0 else { throw Failure(message: "Cannot read \(url.lastPathComponent) from the iPhone") }
            return (api, c)
        }
        defer { _ = api.fileClose(c, ref) }
        guard FileManager.default.createFile(atPath: target.path, contents: nil), let out = FileHandle(forWritingAtPath: target.path) else {
            throw Failure(message: "Cannot write to \(target.deletingLastPathComponent().lastPathComponent)")
        }
        var complete = false
        defer { try? out.close(); if !complete { try? FileManager.default.removeItem(at: target) } }
        var buffer = [UInt8](repeating: 0, count: 1 << 18)
        while true {
            var n = buffer.count
            let code = buffer.withUnsafeMutableBytes { api.fileRead(c, ref, $0.baseAddress!, &n) }
            guard code == 0 else { close(); throw Failure(message: "The connection to the iPhone was lost") }
            if n == 0 { break }
            try out.write(contentsOf: buffer[0..<n])
            try chunk(n)
        }
        complete = true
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
            }
            .fixedSize()
            .padding(16)
        }
    }
}
