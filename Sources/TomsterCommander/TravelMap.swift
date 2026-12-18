import AVFoundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import WebKit

/// The world map of journeys: reads position and time from the photos and videos of a folder and draws the
/// stops as curved arrows in time order. The page and its Natural Earth layers live in Resources/map.
/// Nothing leaves the Mac.
enum TravelData {
    struct Shot: Hashable { let taken: String; let lat, lon: Double }     // taken: "yyyy-MM-dd HH:mm:ss"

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
        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true { return await video(url) }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let gps = p[kCGImagePropertyGPSDictionary] as? [CFString: Any],
              let lat = gps[kCGImagePropertyGPSLatitude] as? Double, let lon = gps[kCGImagePropertyGPSLongitude] as? Double,
              let exif = p[kCGImagePropertyExifDictionary] as? [CFString: Any],
              var taken = exif[kCGImagePropertyExifDateTimeOriginal] as? String, taken.count >= 19 else { return nil }
        taken = taken.prefix(10).replacingOccurrences(of: ":", with: "-") + taken.dropFirst(10)
        return make(taken,
                    (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S" ? -lat : lat,
                    (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W" ? -lon : lon)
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

    /// Consecutive photos less than 25 km apart are one stop: [lat, lon, first day, last day, photos, country].
    static func stops(_ shots: [Shot], countries: Countries) -> [[Any]] {
        struct Stop { var lat, lon: Double; var first, last, count: Int; let country: String }
        let cal = DateFormatter()
        cal.locale = Locale(identifier: "en_US_POSIX"); cal.dateFormat = "yyyy-MM-dd"; cal.timeZone = TimeZone(identifier: "UTC")
        let epoch = cal.date(from: "2000-01-01")!
        var out: [Stop] = []
        for s in shots.sorted(by: { $0.taken < $1.taken }) {
            guard let date = cal.date(from: String(s.taken.prefix(10))) else { continue }
            let day = Int(date.timeIntervalSince(epoch) / 86_400)
            if var last = out.last, km(last.lat, last.lon, s.lat, s.lon) < 25 {
                last.count += 1; last.last = day
                last.lat += (s.lat - last.lat) / Double(last.count)
                last.lon += (s.lon - last.lon) / Double(last.count)
                out[out.count - 1] = last
            } else {
                out.append(Stop(lat: s.lat, lon: s.lon, first: day, last: day, count: 1, country: countries.code(s.lat, s.lon)))
            }
        }
        return out.map { [($0.lat * 1000).rounded() / 1000, ($0.lon * 1000).rounded() / 1000, $0.first, $0.last, $0.count, $0.country] }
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
    @Published var status = ""
    @Published var busy = false
    private var task: Task<Void, Never>?

    static var resources: URL? { Bundle.main.url(forResource: "map", withExtension: nil) }

    func load(_ folder: URL) {
        task?.cancel()
        self.folder = folder; page = nil; busy = true
        status = "Looking for photos and videos…"
        task = Task {
            let files = await Task.detached { TravelData.mediaFiles(folder) }.value
            var shots: [TravelData.Shot] = [], done = 0
            // a handful at a time, so a slow drive is not flooded
            for start in stride(from: 0, to: files.count, by: 8) {
                if Task.isCancelled { return }
                await withTaskGroup(of: TravelData.Shot?.self) { group in
                    for u in files[start..<min(start + 8, files.count)] { group.addTask { await TravelData.shot(u) } }
                    for await s in group { done += 1; if let s { shots.append(s) } }
                }
                status = "Reading \(done.formatted()) of \(files.count.formatted()) · \(shots.count.formatted()) with a position"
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
            let html = await Task.detached { () -> String? in
                let stops = TravelData.stops(unique, countries: .init(res.appendingPathComponent("data/countries-10m.json")))
                let data: [String: Any] = ["stops": stops, "epoch": "2000-01-01", "points": unique.count]
                guard let json = try? JSONSerialization.data(withJSONObject: data),
                      let page = try? String(contentsOf: res.appendingPathComponent("index.html"), encoding: .utf8) else { return nil }
                return page.replacingOccurrences(of: "/*__DATA__*/null", with: String(decoding: json, as: UTF8.self))
                    .replacingOccurrences(of: "__PRIVACY__", with: "Exact positions · stays on this Mac")
            }.value
            if Task.isCancelled { return }
            page = html
            busy = false
            status = html == nil ? "The map files are missing from the app." : ""
        }
    }

    func stop() { task?.cancel(); busy = false }
}

/// Serves the page and its map layers to the web view (a page opened from a file may not fetch them).
private final class MapScheme: NSObject, WKURLSchemeHandler {
    var page = ""

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let url = task.request.url!
        let name = String(url.path.drop(while: { $0 == "/" }))
        let body: Data?
        if name == "index.html" {
            body = Data(page.utf8)
        } else if name.hasPrefix("data/"), !name.contains(".."), let res = Bundle.main.url(forResource: "map", withExtension: nil) {
            body = try? Data(contentsOf: res.appendingPathComponent(name))
        } else {
            body = nil
        }
        let type = name.hasSuffix(".json") ? "application/json" : "text/html; charset=utf-8"
        task.didReceive(HTTPURLResponse(url: url, statusCode: body == nil ? 404 : 200, httpVersion: nil,
                                        headerFields: ["Content-Type": type])!)
        task.didReceive(body ?? Data())
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

private struct MapWeb: NSViewRepresentable {
    let page: String

    func makeCoordinator() -> MapScheme { MapScheme() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(context.coordinator, forURLScheme: "tcmap")
        let view = WKWebView(frame: .zero, configuration: config)
        context.coordinator.page = page
        view.load(URLRequest(url: URL(string: "tcmap://map/index.html")!))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}
}

struct TravelView: View {
    @ObservedObject var model: TravelModel
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button("Choose folder…") { TravelWindow.shared.choose() }
                    .buttonStyle(GlossButtonStyle(size: state.fontSize)).fixedSize()
                Text(model.folder?.path.replacingOccurrences(of: "/", with: "\\") ?? "").lineLimit(1).truncationMode(.head)
                Spacer()
            }
            if let page = model.page {
                MapWeb(page: page).id(page.hashValue).card(radius: 12)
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

    /// Asks for a folder, then shows its journeys.
    func choose() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.prompt = "Draw map"
        p.message = "Choose a folder with photos and videos"
        p.directoryURL = model.folder ?? Archive.realFolder(AppState.shared.current.dir)
        guard p.runModal() == .OK, let url = p.url else { return }
        show()
        model.load(url)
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
