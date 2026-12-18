import SwiftUI
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import QuickLookThumbnailing

/// Hover preview: a thumbnail for images, a 10-frame strip for videos. Generated lazily, off the main thread.
@MainActor
final class PreviewModel: ObservableObject {
    @Published var image: NSImage?
    @Published var frames: [NSImage?] = []
    @Published var caption = ""
}

@MainActor
final class HoverPreview {
    static let shared = HoverPreview()
    private var panel: NSPanel?
    private let model = PreviewModel()
    private var work: DispatchWorkItem?
    private var task: Task<Void, Never>?
    private var cache: [String: NSImage] = [:]
    private var videoCache: [String: [NSImage?]] = [:]

    enum Kind { case image, video }

    static func kind(of url: URL) -> Kind? {
        guard let t = UTType(filenameExtension: url.pathExtension.lowercased()) else { return nil }
        if t.conforms(to: .movie) || t.conforms(to: .video) { return .video }
        if t.conforms(to: .image) { return .image }
        return nil
    }

    func show(_ url: URL, after delay: Double = 0.4) {
        hide()
        guard let kind = Self.kind(of: url) else { return }
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.start(url, kind) } }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    func hide() {
        work?.cancel(); work = nil
        task?.cancel(); task = nil
        panel?.orderOut(nil)
        model.image = nil; model.frames = []
    }

    private func start(_ url: URL, _ kind: Kind) {
        let key = url.path
        model.image = nil; model.frames = []; model.caption = url.lastPathComponent
        switch kind {
        case .image:
            if let c = cache[key] { model.image = c; present(); return }
            task = Task { [weak self] in
                var img: NSImage?
                let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 380, height: 380), scale: 2, representationTypes: .thumbnail)
                if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { img = rep.nsImage }
                if img == nil {
                    let cg = await Task.detached(priority: .userInitiated) { Self.thumbnail(url, max: 420) }.value
                    if let cg { img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)) }
                }
                guard let self, !Task.isCancelled, let img else { return }
                self.cache[key] = img
                self.model.image = img
                self.present()
            }
        case .video:
            if let c = videoCache[key] { model.frames = c; present(); return }
            model.frames = Array(repeating: nil, count: 10)
            present()
            task = Task { [weak self] in
                let asset = AVURLAsset(url: url)
                var got = 0
                if (try? await asset.load(.isPlayable)) == true,
                   let dur = try? await asset.load(.duration), dur.seconds.isFinite, dur.seconds > 0 {
                    let gen = AVAssetImageGenerator(asset: asset)
                    gen.appliesPreferredTrackTransform = true
                    gen.maximumSize = CGSize(width: 240, height: 240)
                    gen.requestedTimeToleranceBefore = .positiveInfinity      // nearest keyframe: much faster
                    gen.requestedTimeToleranceAfter = .positiveInfinity
                    let times = (0..<10).map { CMTime(seconds: dur.seconds * (Double($0) + 0.5) / 10, preferredTimescale: 600) }
                    for await result in gen.images(for: times) {
                        if Task.isCancelled { return }
                        if case .success(let rt, let cg, _) = result, let self {
                            let idx = times.firstIndex { abs($0.seconds - rt.seconds) < 0.001 } ?? 0
                            self.model.frames[idx] = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                            got += 1
                        }
                    }
                }
                if got == 0, !Task.isCancelled, let self { await self.ffmpegFrames(url) }   // formats macOS cannot decode (mkv, avi, wmv …)
                if let self, !Task.isCancelled, self.model.frames.contains(where: { $0 != nil }) {
                    self.videoCache[key] = self.model.frames
                    if self.videoCache.count > 30 { self.videoCache.removeAll() }
                }
            }
        }
        if cache.count > 80 { cache.removeAll() }
    }

    private static let ffmpegPath: String? = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    /// Fallback through ffmpeg (if installed) for containers/codecs AVFoundation cannot read.
    private func ffmpegFrames(_ url: URL) async {
        guard let ff = Self.ffmpegPath else { model.caption = "No preview: install ffmpeg (brew install ffmpeg) for this format"; return }
        let probe = ff.replacingOccurrences(of: "ffmpeg", with: "ffprobe")
        let dur: Double = await Task.detached {
            Self.run(probe, ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", url.path]).flatMap {
                Double(String(data: $0, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
            } ?? 0
        }.value
        guard dur > 0 else { return }
        await withTaskGroup(of: (Int, NSImage?).self) { group in
            var next = 0
            func add() {
                guard next < 10 else { return }
                let i = next; next += 1
                group.addTask {
                    if Task.isCancelled { return (i, nil) }
                    let t = dur * (Double(i) + 0.5) / 10
                    let d = Self.run(ff, ["-v", "error", "-ss", String(format: "%.2f", t), "-i", url.path, "-an", "-sn", "-frames:v", "1",
                                          "-vf", "scale=240:-2", "-q:v", "5", "-f", "mjpeg", "pipe:1"])
                    return (i, d.flatMap { NSImage(data: $0) })
                }
            }
            for _ in 0..<4 { add() }
            for await (i, img) in group {
                if Task.isCancelled { group.cancelAll(); break }
                if let img { model.frames[i] = img }
                add()
            }
        }
    }

    nonisolated private static func run(_ exe: String, _ args: [String]) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return data.isEmpty ? nil : data
    }

    nonisolated private static func thumbnail(_ url: URL, max: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: max]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    private func present() {
        let p: NSPanel
        if let e = panel { p = e } else {
            p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
            p.level = .statusBar; p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .transient]
            let host = NSHostingView(rootView: PreviewView(model: model))
            p.contentView = host
            panel = p
        }
        guard let host = p.contentView as? NSHostingView<PreviewView> else { return }
        let size = host.fittingSize
        let mouse = NSEvent.mouseLocation
        var origin = NSPoint(x: mouse.x + 14, y: mouse.y - size.height - 40)
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main {
            let f = screen.visibleFrame
            if origin.x + size.width > f.maxX - 6 { origin.x = mouse.x - size.width - 14 }      // flip to the left of the pointer
            if origin.y < f.minY + 6 { origin.y = mouse.y + 24 }                                // flip above the pointer
            origin.x = min(max(origin.x, f.minX + 6), f.maxX - size.width - 6)                  // and always keep it fully on screen
            origin.y = min(max(origin.y, f.minY + 6), f.maxY - size.height - 6)
        }
        p.setFrame(NSRect(origin: origin, size: size), display: true)
        p.orderFrontRegardless()
    }
}

struct PreviewView: View {
    @ObservedObject var model: PreviewModel
    var body: some View {
        VStack(spacing: 6) {
            if let img = model.image {
                let k = min(1, 420 / max(img.size.width, img.size.height, 1))
                Image(nsImage: img).resizable()
                    .frame(width: img.size.width * k, height: img.size.height * k)
            } else if !model.frames.isEmpty {
                VStack(spacing: 3) {
                    ForEach(0..<2, id: \.self) { r in
                        HStack(spacing: 3) {
                            ForEach(0..<5, id: \.self) { c in
                                let f = model.frames.indices.contains(r * 5 + c) ? model.frames[r * 5 + c] : nil
                                ZStack {
                                    Color.black.opacity(0.85)
                                    if let f { Image(nsImage: f).resizable().aspectRatio(contentMode: .fill) }
                                }
                                .frame(width: 118, height: 70).clipped()
                            }
                        }
                    }
                }
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.97)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.gray.opacity(0.5), lineWidth: 1))
        .padding(2)
    }
}
