import AVFoundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// The world map of journeys: reads position and time from the photos and videos of a folder and draws the
/// stops as curved arrows in time order. The page and its Natural Earth layers live in Resources/map.
/// Nothing leaves the Mac.
enum TravelData {
    struct Shot: Hashable {
        let taken: String; let lat, lon: Double     // taken: "yyyy-MM-dd HH:mm:ss"
        var file = URL(fileURLWithPath: "/")
        var zone = 0.0          // hours ahead of UTC, when the camera recorded it
        // the same picture saved twice is one shot, wherever the copies are
        static func == (a: Shot, b: Shot) -> Bool { a.taken == b.taken && a.lat == b.lat && a.lon == b.lon }
        func hash(into h: inout Hasher) { h.combine(taken); h.combine(lat); h.combine(lon) }
    }
    static let previews = 60          // pictures shown when the pointer rests on a stop

    static func mediaFiles(_ folder: URL) -> [URL] {
        guard let en = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.contentTypeKey],
                                                      options: [.skipsHiddenFiles]) else { return [] }
        var out: [URL] = []
        for case let u as URL in en {
            if Task.isCancelled { break }
            guard let t = UTType(filenameExtension: u.pathExtension) else { continue }
            // packages such as a Photos library are walked into as well
            if t.conforms(to: .image) || t.conforms(to: .movie) { out.append(u) }
        }
        return out
    }

    static func shot(_ url: URL) async -> Shot? {
        var found = await read(url)
        found?.file = url
        return found
    }

    private static func read(_ url: URL) async -> Shot? {
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true { return await video(url) }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let gps = p[kCGImagePropertyGPSDictionary] as? [CFString: Any],
              let lat = gps[kCGImagePropertyGPSLatitude] as? Double, let lon = gps[kCGImagePropertyGPSLongitude] as? Double,
              let exif = p[kCGImagePropertyExifDictionary] as? [CFString: Any],
              var taken = exif[kCGImagePropertyExifDateTimeOriginal] as? String, taken.count >= 19 else { return nil }
        taken = taken.prefix(10).replacingOccurrences(of: ":", with: "-") + taken.dropFirst(10)
        var shot = make(taken,
                    (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S" ? -lat : lat,
                    (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W" ? -lon : lon)
        if let offset = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String {        // "+02:00"
            let parts = offset.dropFirst().split(separator: ":").compactMap { Double($0) }
            if parts.count == 2 { shot?.zone = (parts[0] + parts[1] / 60) * (offset.hasPrefix("-") ? -1 : 1) }
        }
        return shot
    }

    private static func video(_ url: URL) async -> Shot? {
        let asset = AVURLAsset(url: url)
        guard let meta = try? await asset.load(.metadata),
              let item = AVMetadataItem.metadataItems(from: meta, filteredByIdentifier: .quickTimeMetadataLocationISO6709).first,
              let iso = try? await item.load(.stringValue),
              let date = try? await asset.load(.creationDate)?.load(.dateValue) else { return nil }
        // "+50.0755+014.4378+200/" : latitude then longitude, each with its sign
        var numbers: [Double] = [], current = ""
        for c in iso {
            if c == "+" || c == "-" || c == "/" { if let v = Double(current) { numbers.append(v) }; current = "" }
            if c != "/" { current.append(c) }
        }
        guard numbers.count >= 2 else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = TimeZone(identifier: "UTC")          // the video's time is already absolute
        return make(f.string(from: date), numbers[0], numbers[1])
    }

    private static func make(_ taken: String, _ lat: Double, _ lon: Double) -> Shot? {
        guard taken >= "2003", abs(lat) <= 90, abs(lon) <= 180, !(lat == 0 && lon == 0) else { return nil }
        return Shot(taken: taken, lat: lat, lon: lon)
    }

    // MARK: Stops

    private static func km(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
        let r = Double.pi / 180
        let x = pow(sin((c - a) * r / 2), 2) + cos(a * r) * cos(c * r) * pow(sin((d - b) * r / 2), 2)
        return 12742 * asin(min(1, x.squareRoot()))
    }

    /// A jump this long in this little time was flown. Very long jumps count as flights even when
    /// days passed between the two photos.
    static func isFlight(km: Double, hours: Double) -> Bool {
        km >= 1500 || (km >= 250 && km / max(hours, 0.25) >= 180)
    }

    /// Every position is a point of the route, rounded to 0.01° (about 1 km). Only photos taken one after
    /// another at the same rounded spot share a point, so a long walk stays a route.
    /// Each row: [lat, lon, first day, last day, photos, country, pictures for hover, arrived by air].
    static func stops(_ shots: [Shot], countries: Countries) -> (rows: [[Any]], files: [[URL]]) {
        struct Stop { let lat, lon: Double; var first, last, count: Int; let country: String; var files: [URL]; var left: Double; let air: Bool }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX"); format.dateFormat = "yyyy-MM-dd HH:mm:ss"; format.timeZone = TimeZone(identifier: "UTC")
        let epoch = format.date(from: "2000-01-01 00:00:00")!
        var out: [Stop] = [], cells: [String: String] = [:]
        for s in shots.sorted(by: { $0.taken < $1.taken }) {
            guard let local = format.date(from: s.taken) else { continue }
            let day = Int((local.timeIntervalSince(epoch) / 86_400).rounded(.down))
            let time = local.timeIntervalSince(epoch) / 3600 - s.zone          // clock time brought to UTC
            let lat = (s.lat * 100).rounded() / 100, lon = (s.lon * 100).rounded() / 100
            if var last = out.last, last.lat == lat, last.lon == lon {
                last.count += 1; last.last = day; last.left = time
                if last.files.count < previews { last.files.append(s.file) }
                out[out.count - 1] = last
            } else {
                var air = false
                if let last = out.last { air = isFlight(km: km(last.lat, last.lon, lat, lon), hours: time - last.left) }
                // one country lookup for each 0.05° square is plenty
                let cell = "\((lat * 20).rounded()),\((lon * 20).rounded())"
                let country = cells[cell] ?? countries.code(lat, lon)
                cells[cell] = country
                out.append(Stop(lat: lat, lon: lon, first: day, last: day, count: 1, country: country, files: [s.file], left: time, air: air))
            }
        }
        let rows: [[Any]] = out.map { [$0.lat, $0.lon, $0.first, $0.last, $0.count, $0.country, $0.files.count, $0.air ? 1 : 0] }
        return (rows, out.map { $0.files })
    }

    /// Which country a position is in, from the map's own outlines.
    struct Countries {
        private struct Ring { let id: String; let points: [Double]; let box: (Double, Double, Double, Double) }
        private var rings: [Ring] = []

        init(_ file: URL) {
            guard let data = try? Data(contentsOf: file),
                  let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
            for c in list {
                guard let id = c["id"] as? String, let all = c["r"] as? [[Double]] else { continue }
                for p in all where p.count >= 6 {
                    let xs = stride(from: 0, to: p.count, by: 2).map { p[$0] }, ys = stride(from: 1, to: p.count, by: 2).map { p[$0] }
                    rings.append(Ring(id: id, points: p, box: (xs.min()!, ys.min()!, xs.max()!, ys.max()!)))
                }
            }
        }

        func code(_ lat: Double, _ lon: Double) -> String {
            for r in rings where lon >= r.box.0 && lon <= r.box.2 && lat >= r.box.1 && lat <= r.box.3 {
                var inside = false, j = r.points.count - 2
                for i in stride(from: 0, to: r.points.count - 1, by: 2) {
                    let (xi, yi, xj, yj) = (r.points[i], r.points[i + 1], r.points[j], r.points[j + 1])
                    if (yi > lat) != (yj > lat), lon < (xj - xi) * (lat - yi) / (yj - yi) + xi { inside.toggle() }
                    j = i
                }
                if inside { return r.id }
            }
            // on a beach or a pier, just outside the outline: take the closest coast within about 30 km
            var best = "", limit = 0.3 * 0.3
            for r in rings where lon >= r.box.0 - 0.3 && lon <= r.box.2 + 0.3 && lat >= r.box.1 - 0.3 && lat <= r.box.3 + 0.3 {
                for i in stride(from: 0, to: r.points.count - 1, by: 2) {
                    let d = pow(r.points[i] - lon, 2) + pow(r.points[i + 1] - lat, 2)
                    if d < limit { limit = d; best = r.id }
                }
            }
            return best
        }
    }
}

@MainActor
final class TravelModel: ObservableObject {
    @Published var folder: URL?
    @Published var page: String?          // the finished map
    @Published var picking: URL?          // the folder shown by the chooser, nil when the map is shown
    var photos: [[URL]] = []              // per stop, for the pictures on hover
    weak var web: WKWebView?
    @Published var progress: Double?      // of a video being made
    @Published var saving = false         // the "Saving video" pop-up is open
    @Published var videoName = ""
    @Published var note = ""
    @Published private(set) var destination: URL?     // where the video goes
    var video: VideoWriter?
    private var filmed = false            // the video is complete and only has to be moved

    /// Opens the pop-up that asks where the video should be saved.
    func exportVideo() {
        guard web != nil, !saving else { return }
        let day = DateFormatter(); day.dateFormat = "yyyy-MM-dd"
        videoName = "Travel map \(folder?.lastPathComponent ?? "") \(day.string(from: Date())).mp4"
        note = ""; saving = true
        picking = Archive.realFolder(AppState.shared.current.dir)
    }

    /// The place is chosen: film the playback of the map as it is filtered now, then put it there.
    func saveVideo(to dir: URL) {
        guard saving, progress == nil else { return }
        guard FileManager.default.isWritableFile(atPath: dir.path) else { note = "Cannot save there: the folder is read-only"; return }
        destination = dir; picking = nil; note = ""
        if filmed { moveVideo(); return }
        guard let web else { return }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("travel-\(UUID().uuidString).mp4")
        guard let writer = try? VideoWriter(temp, width: 1920, height: 1080, fps: 30) else { fail("Cannot start the video"); return }
        video = writer; progress = 0
        web.callAsyncJavaScript("return await exportVideo(1920, 1080, 30)", in: nil, in: .page) { [weak self] result in
            MainActor.assumeIsolated {
                guard let self, self.video === writer else { return }
                if case .failure(let e) = result { self.fail("Video failed: \(e.localizedDescription)"); return }
                Task {
                    let done = await writer.finish()
                    guard self.video === writer else { return }          // cancelled meanwhile
                    guard done else { self.fail("Video failed"); return }
                    self.filmed = true
                    self.moveVideo()
                }
            }
        }
    }

    private func fail(_ message: String) { cancelVideo(); note = message }

    func cancelVideo() {
        video?.cancel(); video = nil; filmed = false; progress = nil; destination = nil
        if saving { saving = false; picking = nil }
    }

    /// Moves the finished video into the chosen folder, never over an existing file, and returns to the map.
    private func moveVideo() {
        guard let video, let dir = destination else { return }
        progress = nil
        var name = videoName.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "/", with: "-")
        if name.isEmpty { name = "Travel map" }
        if !name.lowercased().hasSuffix(".mp4") { name += ".mp4" }
        var target = dir.appendingPathComponent(name), n = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = dir.appendingPathComponent("\(name.dropLast(4)) \(n).mp4"); n += 1
        }
        do {
            try FileManager.default.moveItem(at: video.url, to: target)
            self.video = nil; filmed = false; saving = false; destination = nil
            note = "Saved \(target.lastPathComponent)"
            AppState.shared.refresh()
        } catch {
            note = "Cannot save there: \(error.localizedDescription)"
            picking = dir                                                // ask again, the video is kept
        }
    }
    @Published var status = ""
    @Published var busy = false
    private var task: Task<Void, Never>?

    static var resources: URL? { Bundle.main.url(forResource: "map", withExtension: nil) }

    func load(_ folder: URL) {
        task?.cancel()
        cancelVideo(); note = ""
        self.folder = folder; page = nil; busy = true; picking = nil; photos = []
        status = "Looking for photos and videos…"
        task = Task {
            let files = await Task.detached { TravelData.mediaFiles(folder) }.value
            var shots: [TravelData.Shot] = [], done = 0
            // always sixteen in flight, so one slow video does not hold up the others
            await withTaskGroup(of: TravelData.Shot?.self) { group in
                var next = 0
                func feed() { if next < files.count { let u = files[next]; next += 1; group.addTask { await TravelData.shot(u) } } }
                for _ in 0..<16 { feed() }
                for await s in group {
                    done += 1
                    if let s { shots.append(s) }
                    if Task.isCancelled { group.cancelAll(); break }
                    feed()
                    if done % 25 == 0 || done == files.count {
                        status = "Reading \(done.formatted()) of \(files.count.formatted()) · \(shots.count.formatted()) with a position"
                    }
                }
            }
            if Task.isCancelled { return }
            let unique = Array(Set(shots))          // the same picture saved twice counts once
            guard let res = TravelModel.resources, !unique.isEmpty else {
                busy = false
                status = files.isEmpty ? "No photos or videos in this folder."
                                       : "None of the \(files.count.formatted()) files here carries a GPS position and date."
                return
            }
            status = "Drawing the map…"
            let built = await Task.detached { () -> (String, [[URL]])? in
                let stops = TravelData.stops(unique, countries: .init(res.appendingPathComponent("data/countries-10m.json")))
                let data: [String: Any] = ["stops": stops.rows, "epoch": "2000-01-01", "points": unique.count]
                guard let json = try? JSONSerialization.data(withJSONObject: data),
                      let page = try? String(contentsOf: res.appendingPathComponent("index.html"), encoding: .utf8) else { return nil }
                return (page.replacingOccurrences(of: "/*__DATA__*/null", with: String(decoding: json, as: UTF8.self))
                    .replacingOccurrences(of: "__PRIVACY__", with: "Exact positions · stays on this Mac"), stops.files)
            }.value
            if Task.isCancelled { return }
            photos = built?.1 ?? []
            page = built?.0
            busy = false
            status = built == nil ? "The map files are missing from the app." : ""
        }
    }

    func stop() { task?.cancel(); busy = false; cancelVideo() }
}

/// Serves the page, its map layers and, as the pointer asks for them, small versions of the photos.
private final class MapScheme: NSObject, WKURLSchemeHandler {
    var page = ""
    var photos: [[URL]] = []
    private var live: Set<ObjectIdentifier> = []          // requests the view still waits for
    private var waiting: [ObjectIdentifier: Operation] = [:]
    private var stop = -1                                  // the point the pointer is on
    private let queue: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 10; q.qualityOfService = .userInitiated; return q }()
    private static let cache = NSCache<NSURL, NSData>()

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let url = task.request.url!
        let name = String(url.path.drop(while: { $0 == "/" }))
        let id = ObjectIdentifier(task)
        live.insert(id)
        let parts = name.split(separator: "/")
        if parts.count == 3, parts[0] == "thumb", let stop = Int(parts[1]), let n = Int(parts[2]),
           photos.indices.contains(stop), photos[stop].indices.contains(n) {
            let file = photos[stop][n]
            if stop != self.stop {                        // moved to another point: forget the old one's queue
                self.stop = stop
                waiting.values.forEach { $0.cancel() }
                waiting = [:]
            }
            let work = BlockOperation { [weak self] in
                let data = MapScheme.thumbnail(file)
                DispatchQueue.main.async { self?.waiting[id] = nil; self?.send(task, id, url, data, "image/jpeg") }
            }
            waiting[id] = work
            queue.addOperation(work)
            return
        }
        var body: Data?
        if name == "index.html" {
            body = Data(page.utf8)
        } else if name.hasPrefix("data/"), !name.contains(".."), let res = Bundle.main.url(forResource: "map", withExtension: nil) {
            body = try? Data(contentsOf: res.appendingPathComponent(name))
        }
        send(task, id, url, body, name.hasSuffix(".json") ? "application/json" : "text/html; charset=utf-8")
    }

    private func send(_ task: WKURLSchemeTask, _ id: ObjectIdentifier, _ url: URL, _ body: Data?, _ type: String) {
        guard live.remove(id) != nil else { return }      // the pointer moved on
        task.didReceive(HTTPURLResponse(url: url, statusCode: body == nil ? 404 : 200, httpVersion: nil,
                                        headerFields: ["Content-Type": type])!)
        task.didReceive(body ?? Data())
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        let id = ObjectIdentifier(task)
        live.remove(id)
        waiting.removeValue(forKey: id)?.cancel()
    }

    private static func thumbnail(_ file: URL) -> Data? {
        if let hit = cache.object(forKey: file as NSURL) { return hit as Data }
        var image: CGImage?
        if UTType(filenameExtension: file.pathExtension)?.conforms(to: .movie) == true {
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: file))
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 160, height: 160)
            image = try? gen.copyCGImage(at: CMTime(seconds: 1, preferredTimescale: 600), actualTime: nil)
        } else if let src = CGImageSourceCreateWithURL(file as CFURL, nil) {
            image = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageIfAbsent: true,      // the camera's own small copy when there is one
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 160] as CFDictionary)
        }
        guard let image, let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.75])
        else { return nil }
        cache.setObject(data as NSData, forKey: file as NSURL)
        return data
    }
}

private struct MapWeb: NSViewRepresentable {
    let page: String
    let photos: [[URL]]
    let model: TravelModel

    func makeCoordinator() -> MapScheme { MapScheme() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(context.coordinator, forURLScheme: "tcmap")
        config.userContentController.addScriptMessageHandler(VideoFrames(model), contentWorld: .page, name: "video")
        let view = WKWebView(frame: .zero, configuration: config)
        context.coordinator.page = page
        context.coordinator.photos = photos
        view.load(URLRequest(url: URL(string: "tcmap://map/index.html")!))
        model.web = view
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}
}

/// Choosing a folder the Commander way: drive buttons, the blue path bar, folders only.
private struct FolderPicker: View {
    @ObservedObject var model: TravelModel
    @EnvironmentObject var state: AppState
    let dir: URL
    var saving = false
    @State private var folders: [FileItem] = []
    @State private var cursor = 0             // 0 is "..", when there is one
    @State private var monitor: Any?

    private var hasUp: Bool { !Volumes.isRoot(dir) }
    private var count: Int { folders.count + (hasUp ? 1 : 0) }
    private func folder(at i: Int) -> FileItem? { let k = i - (hasUp ? 1 : 0); return folders.indices.contains(k) ? folders[k] : nil }
    private var target: URL { folder(at: cursor)?.url ?? dir }

    var body: some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                HStack(spacing: 5) {
                    ForEach(state.volumes) { v in
                        let on = v.id == Volumes.owner(of: dir, in: state.volumes)?.id
                        Button { model.picking = v.url } label: {
                            Label(v.name, systemImage: v.ejectable ? "externaldrive.fill" : "internaldrive.fill")
                                .padding(.horizontal, 9).padding(.vertical, 3)
                                .background(RoundedRectangle(cornerRadius: 6).fill(on ? tcBlue : tcBlue.opacity(0.22)))
                                .foregroundColor(on ? .white : .primary)
                        }.buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(8)
                HStack { Text(dir.path.replacingOccurrences(of: "/", with: "\\")).lineLimit(1).truncationMode(.head); Spacer() }
                    .foregroundColor(.white).padding(.horizontal, 10).frame(height: state.fontSize * 2)
                    .background(LinearGradient(colors: [Color(red: 0.38, green: 0.63, blue: 0.81), Color(red: 0.29, green: 0.53, blue: 0.72)],
                                               startPoint: .top, endPoint: .bottom))
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(0..<count, id: \.self) { i in row(i).id(i) }
                        }.padding(.vertical, 2)
                    }
                    .background(Color.white)
                    .onChange(of: cursor) { proxy.scrollTo($0) }
                }
            }
            .card(radius: 12, border: Color.primary.opacity(0.30))
            if saving {
                HStack(spacing: 8) {
                    Text("Name:")
                    TextField("Name", text: $model.videoName).textFieldStyle(.roundedBorder)
                }
                if !model.note.isEmpty { Text(model.note).foregroundColor(.red) }
            }
            HStack(spacing: 12) {
                let place = target.lastPathComponent == "/" ? "the top of the drive" : "“\(target.lastPathComponent)”"
                Button(saving ? "Save video in \(place)" : "Draw map of \(place)") { saving ? model.saveVideo(to: target) : model.load(target) }
                    .buttonStyle(GlossButtonStyle(size: state.fontSize, tinted: true))
                Button("Cancel") { cancel() }
            }
            .buttonStyle(GlossButtonStyle(size: state.fontSize))
        }
        .task(id: dir) {
            let here = dir
            folders = await Task.detached { Loader.list(here, recursive: false).items.filter { $0.isDir } }.value
            cursor = 0
        }
        .onAppear { monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in key(e) ? nil : e } }
        .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    }

    private func row(_ i: Int) -> some View {
        let item = folder(at: i), on = i == cursor
        return HStack(spacing: 6) {
            if item == nil { Image(systemName: "arrow.turn.left.up").frame(width: 18) }
            else { FolderIcon().frame(width: state.fontSize * 1.25, height: state.fontSize).frame(width: 18) }
            Text(item.map { "[\($0.name)]" } ?? "[..]").lineLimit(1)
            Spacer()
        }
        .foregroundColor(on ? .white : .black)
        .padding(.horizontal, 10).frame(height: state.fontSize * 1.42)
        .background(on ? RoundedRectangle(cornerRadius: 5).fill(tcBlue).padding(.horizontal, 4) : nil)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { open(i) }
        .onTapGesture { cursor = i }
    }

    private func open(_ i: Int) { model.picking = folder(at: i)?.url ?? dir.deletingLastPathComponent() }

    private func cancel() {
        if saving { model.cancelVideo(); return }
        model.picking = nil
        if model.page == nil && !model.busy { NSApp.keyWindow?.close() }
    }

    /// The same keys as in the panels.
    private func key(_ e: NSEvent) -> Bool {
        guard NSApp.keyWindow?.title == "Travel Map", !(NSApp.keyWindow?.firstResponder is NSText),     // typing the name
              !e.modifierFlags.contains(.command) else { return false }
        switch e.keyCode {
        case 126: cursor = max(0, cursor - 1)
        case 125: cursor = min(max(0, count - 1), cursor + 1)
        case 36, 76: open(cursor)
        case 51: if hasUp { model.picking = dir.deletingLastPathComponent() }
        case 53: cancel()
        default: return false
        }
        return true
    }
}

/// The pop-up of a video export: first where to save it, then the saving itself.
private struct SaveVideoPopup: View {
    @ObservedObject var model: TravelModel
    @EnvironmentObject var state: AppState

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).contentShape(Rectangle())
            VStack(spacing: 10) {
                Text("Saving video").font(tcFont(state.fontSize * 1.4)).bold()
                if let dir = model.picking {
                    Text("Select where you want to save the video.")
                    FolderPicker(model: model, dir: dir, saving: true)
                } else {
                    Text("Saving the video to “\(model.destination?.lastPathComponent ?? "")”… \(Int((model.progress ?? 1) * 100))%")
                        .lineLimit(1).truncationMode(.middle)
                    ProgressView(value: model.progress ?? 1).tint(tcBlue)
                    Button("Cancel") { model.cancelVideo() }.buttonStyle(GlossButtonStyle(size: state.fontSize))
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(16)
            .frame(maxWidth: 620, maxHeight: model.picking == nil ? nil : 560)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .windowBackgroundColor)))
            .shadow(radius: 24)
            .padding(20)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct TravelView: View {
    @ObservedObject var model: TravelModel
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button("Choose folder…") { model.picking = model.folder ?? Archive.realFolder(state.current.dir) }
                    .buttonStyle(GlossButtonStyle(size: state.fontSize)).fixedSize()
                    .disabled(model.picking != nil || model.saving)
                Text(model.folder?.path.replacingOccurrences(of: "/", with: "\\") ?? "").lineLimit(1).truncationMode(.head)
                Spacer()
                Text(model.note).lineLimit(1).foregroundColor(.secondary)
                    .opacity(model.saving ? 0 : 1)          // while the pop-up is open it shows the note itself
                Button("Export video…") { model.exportVideo() }
                    .buttonStyle(GlossButtonStyle(size: state.fontSize)).fixedSize()
                    .disabled(model.page == nil || model.picking != nil || model.saving)
            }
            if let page = model.page {
                // the map stays alive under the chooser, so it keeps its filters
                ZStack {
                    MapWeb(page: page, photos: model.photos, model: model).id(page.hashValue).card(radius: 12)
                        .opacity(model.picking == nil || model.saving ? 1 : 0)
                        .allowsHitTesting(model.picking == nil && !model.saving)
                    if model.saving { SaveVideoPopup(model: model) }
                    else if let dir = model.picking { FolderPicker(model: model, dir: dir) }
                }
            } else if let dir = model.picking {
                FolderPicker(model: model, dir: dir)
            } else {
                VStack(spacing: 12) {
                    if model.busy { ProgressView() }
                    Text(model.status).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).card(radius: 12)
            }
        }
        .font(tcFont(state.fontSize))
        .modifier(CommanderChrome(title: "Travel Map"))
        .frame(minWidth: 800, minHeight: 520)
    }
}

@MainActor
final class TravelWindow {
    static let shared = TravelWindow()
    private var window: AuxWindow?
    let model = TravelModel()

    /// Opens the window on the folder chooser, starting where the active panel is.
    func choose() {
        let here = Archive.realFolder(AppState.shared.current.dir)
        model.stop()
        show()
        model.picking = here
    }

    private func show() {
        if window == nil {
            let w = AuxWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 780),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Travel Map"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: TravelView(model: model).environmentObject(AppState.shared))
            w.center()
            window = w
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.model.stop() }
            }
        }
        window?.makeKeyAndOrderFront(nil)
    }
}
