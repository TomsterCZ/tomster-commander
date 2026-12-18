import AppKit
import SwiftUI

/// NTFS drives are read-only in macOS. The pen next to such a drive mounts it again with writing on, using the
/// ntfs-3g driver on top of FUSE-T (both installed separately). macOS asks for an administrator password.
enum NTFS {
    /// A helper the user may have set up to do this without a password; used when it is there.
    static let helper = "/usr/local/bin/mount-elements"

    static var driver: String? {
        ["/usr/local/bin/ntfs-3g", "/opt/homebrew/bin/ntfs-3g"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    static var hasFuse: Bool {
        ["/usr/local/lib/libfuse-t.dylib", "/Library/Application Support/fuse-t"].contains { FileManager.default.fileExists(atPath: $0) }
    }
    /// What still has to be installed before writing can work, nil when nothing.
    static var missing: String? {
        if FileManager.default.isExecutableFile(atPath: helper) { return nil }
        let parts = [hasFuse ? nil : "FUSE-T (fuse-t.org)", driver == nil ? "ntfs-3g built for FUSE-T" : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " and ")
    }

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

    /// Remounts the drive at `url` with writing on. Returns an error text or nil. Blocks while macOS asks for the password.
    static func enableWriting(_ url: URL, name: String) -> String? {
        if FileManager.default.isExecutableFile(atPath: helper) {
            return run("/usr/bin/sudo", ["-n", helper])
        }
        var s = statfs()
        guard let driver, statfs(url.path, &s) == 0 else { return "the drive or the NTFS driver is not there" }
        let device = withUnsafeBytes(of: s.f_mntfromname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        guard device.hasPrefix("/dev/disk") else { return "this drive cannot be remounted" }
        // Arguments travel separately from the script, so a drive's name is never read as a command.
        let ask = [
            "on run argv",
            "set cmd to \"/bin/zsh -f -c\"",
            "repeat with a in argv",
            "set cmd to cmd & \" \" & quoted form of (a as text)",
            "end repeat",
            "do shell script cmd with prompt \"Tomster Commander wants to enable writing on an NTFS drive.\" with administrator privileges",
            "end run",
        ]
        return run("/usr/bin/osascript", ask.flatMap { ["-e", $0] }
                   + [script, "ntfs", device, name, driver, String(getuid()), String(getgid())])
    }

    /// $1 device, $2 drive name, $3 driver, $4 user, $5 group. If mounting fails, the drive is put back read-only.
    static let script = """
    set -u
    name=${2//\\//-}
    [[ -z "$name" || "$name" == "." || "$name" == ".." ]] && name=${1:t}
    point="/Volumes/$name"
    /usr/sbin/diskutil info "$1" | /usr/bin/grep -q "NTFS" || { print "not an NTFS drive"; exit 1; }
    /usr/sbin/diskutil unmount "$1" >/dev/null || { print "the drive is busy - close the files open on it"; exit 1; }
    /bin/mkdir -p "$point"
    if "$3" "$1" "$point" -o local -o auto_xattr -o noatime -o uid=$4 -o gid=$5 -o volname="$name" && /bin/sleep 1 && /bin/ls "$point" >/dev/null; then
      exit 0
    fi
    /sbin/umount -f "$point" 2>/dev/null
    /usr/sbin/diskutil mount "$1" >/dev/null
    print "the drive could not be mounted for writing"
    exit 1
    """

    private static func run(_ tool: String, _ arguments: [String]) -> String? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = out
        p.standardError = out
        do { try p.run() } catch { return error.localizedDescription }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        if p.terminationStatus == 0 { return nil }
        if text.contains("-128") { return "cancelled" }
        return text.split(whereSeparator: \.isNewline).last.map(String.init) ?? "mounting failed"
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
