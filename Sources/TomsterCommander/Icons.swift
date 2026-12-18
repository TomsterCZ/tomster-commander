import AppKit
import UniformTypeIdentifiers

/// Icon of the app that opens a file (like Total Commander's associated-program icons).
enum IconCache {
    private static var byExt: [String: NSImage] = [:]
    private static var byPath: [String: NSImage] = [:]

    static func icon(for item: FileItem) -> NSImage {
        let url = item.url
        let ext = url.pathExtension.lowercased()
        if Archive.isInside(url) || Phone.isPhone(url) {          // not a real file on disk: go by the extension alone
            let type = UTType(filenameExtension: ext) ?? .data          // the same app icon a real file would get
            return make(NSWorkspace.shared.urlForApplication(toOpen: type).map { NSWorkspace.shared.icon(forFile: $0.path) }
                        ?? NSWorkspace.shared.icon(for: type))
        }
        if ext == "app" { return cached(path: url.path) { NSWorkspace.shared.icon(forFile: url.path) } }
        if !ext.isEmpty, let c = byExt[ext] { return c }
        if ext.isEmpty { return cached(path: url.path) { fallback(url) } }
        let img = make(NSWorkspace.shared.urlForApplication(toOpen: url).map { NSWorkspace.shared.icon(forFile: $0.path) } ?? fallback(url))
        byExt[ext] = img
        return img
    }

    private static func fallback(_ url: URL) -> NSImage { NSWorkspace.shared.icon(forFile: url.path) }

    private static func cached(path: String, _ build: () -> NSImage) -> NSImage {
        if let c = byPath[path] { return c }
        let img = make(build())
        byPath[path] = img
        return img
    }

    private static func make(_ src: NSImage) -> NSImage {
        let img = (src.copy() as? NSImage) ?? src
        img.size = NSSize(width: 16, height: 16)
        return img
    }
}
