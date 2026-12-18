import AppKit
import SwiftUI

/// NTFS drives are read-only in macOS. If the user has a mount helper installed (one that may run through
/// `sudo` without a password), a pen next to the drive switches writing on.
enum NTFS {
    static let helper = "/usr/local/bin/mount-elements"
    static var hasHelper: Bool { FileManager.default.isExecutableFile(atPath: helper) }

    /// nil when the drive is not NTFS, else whether it can be written to.
    static func writable(_ url: URL) -> Bool? {
        var s = statfs()
        guard statfs(url.path, &s) == 0 else { return nil }
        func text<T>(_ field: T) -> String {
            withUnsafeBytes(of: field) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }
        let type = text(s.f_fstypename), from = text(s.f_mntfromname)
        guard type == "ntfs" || from.hasPrefix("fuse-t:") else { return nil }
        return s.f_flags & UInt32(MNT_RDONLY) == 0
    }

    /// Runs the helper, which remounts every NTFS drive with writing on. Returns an error text or nil.
    static func enableWriting() -> String? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        p.arguments = ["-n", helper]
        p.standardOutput = out
        p.standardError = out
        do { try p.run() } catch { return error.localizedDescription }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        if p.terminationStatus == 0 { return nil }
        return text.split(separator: "\n").last.map(String.init) ?? "the mount helper failed"
    }
}

/// The pen beside the eject symbol: lit while the drive is writable.
struct PenButton: View {
    let writable: Bool
    let on: Bool                     // the drive chip is highlighted
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "pencil")
                .font(.system(size: 14, weight: .heavy))
                .foregroundColor(hover ? Color(red: 1.0, green: 0.62, blue: 0.10)
                                 : writable ? (on ? Color(red: 1.0, green: 0.86, blue: 0.30) : Color(red: 0.90, green: 0.48, blue: 0.05))
                                            : (on ? .white : .primary))
                .opacity(writable || hover ? 1 : 0.45)
                .scaleEffect(hover ? 1.18 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(writable ? "Writing is on" : "Read-only — click to enable writing")
    }
}
