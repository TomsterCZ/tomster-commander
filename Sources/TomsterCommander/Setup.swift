import AppKit
import ApplicationServices
import SwiftUI

/// Live state of the two permissions the app can use.
@MainActor
final class Permissions: ObservableObject {
    @Published var accessibility = false
    @Published var fullDisk = false
    private var timer: Timer?

    func refresh() {
        accessibility = AXIsProcessTrusted()
        // Only readable with Full Disk Access; reading it also makes the app appear in that list.
        fullDisk = FileHandle(forReadingAtPath: "/Library/Application Support/com.apple.TCC/TCC.db") != nil
    }

    func startPolling() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func stopPolling() { timer?.invalidate(); timer = nil }

    func requestAccessibility() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    static func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    static func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open -n \"\(Bundle.main.bundlePath)\""]
        try? p.run()
        NSApp.terminate(nil)
    }
}

/// First-run guide: one big button that walks through the permission pages.
struct SetupView: View {
    @ObservedObject var perms: Permissions
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 72, height: 72)
                .onDrag { NSItemProvider(object: Bundle.main.bundleURL as NSURL) }
                .help("Drag this icon into the list in System Settings")
            Text("Set up Tomster Commander").font(tcFont(18, bold: true))
            Text("Two permissions make everything work. Click the big button and the right System Settings pages open one after the other.")
                .font(tcFont(12)).multilineTextAlignment(.center).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 10) {
                step("Accessibility", "Lets the top-row keys act as F5–F8. Without it you can still use fn+F5…", perms.accessibility)
                step("Full Disk Access", "Browse every folder and drive without a question for each one (optional).", perms.fullDisk)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.04)))

            if !perms.accessibility {
                big("Open Accessibility settings") {
                    perms.requestAccessibility()
                    Permissions.openSettings("Privacy_Accessibility")
                }
                hint("Switch on “Tomster Commander” in the list. This window moves on by itself.")
            } else if !perms.fullDisk {
                big("Open Full Disk Access settings") { Permissions.openSettings("Privacy_AllFiles") }
                hint("Switch on “Tomster Commander”. If it isn't listed, drag the icon above into the list, or click + and pick it from Applications.")
                Button("I've switched it on — restart the app") { Permissions.relaunch() }
                    .buttonStyle(GlossButtonStyle())
            } else {
                Text("✓ Everything is set up").font(tcFont(14, bold: true)).foregroundColor(Color(red: 0.12, green: 0.55, blue: 0.25))
                big("Close") { close() }
            }
            if !(perms.accessibility && perms.fullDisk) {
                Button("Skip for now") { close() }.buttonStyle(.plain).foregroundColor(.secondary).font(tcFont(11))
            }
        }
        .padding(24)
        .frame(width: 470)
        .background(Color(red: 0.97, green: 0.97, blue: 0.95))
        .onAppear { perms.startPolling() }
        .onDisappear { perms.stopPolling() }
        .onChange(of: perms.accessibility) { granted in
            if granted && !perms.fullDisk { Permissions.openSettings("Privacy_AllFiles") }   // move on automatically
        }
    }

    private func close() {
        UserDefaults.standard.set(true, forKey: "setupDismissed")
        state.showSetup = false
    }

    private func step(_ title: String, _ detail: String, _ ok: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 18))
                .foregroundColor(ok ? Color(red: 0.12, green: 0.62, blue: 0.28) : Color.gray.opacity(0.6))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(tcFont(13, bold: true))
                Text(detail).font(tcFont(11)).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private func big(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(tcFont(14, bold: true)).foregroundColor(.white)
                .frame(maxWidth: .infinity).padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 9).fill(LinearGradient(
                    colors: [Color(red: 0.38, green: 0.63, blue: 0.81), Color(red: 0.27, green: 0.51, blue: 0.70)],
                    startPoint: .top, endPoint: .bottom)))
        }
        .buttonStyle(.plain)
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(tcFont(11)).foregroundColor(.secondary).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}
