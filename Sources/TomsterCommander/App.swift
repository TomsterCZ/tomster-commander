import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        FKeyTap.shared.onFKey = { n, cmd in MainActor.assumeIsolated { AppState.shared.fkey(n, cmd: cmd) } }
        FKeyTap.shared.onStateChange = { on in MainActor.assumeIsolated { AppState.shared.fkeysOn = on } }
        FKeyTap.shared.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {   // first run: offer the guided setup
            MainActor.assumeIsolated {
                let st = AppState.shared
                st.perms.refresh()
                if !(st.perms.accessibility && st.perms.fullDisk) && !UserDefaults.standard.bool(forKey: "setupDismissed") {
                    st.showSetup = true
                }
            }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Do not let a quit silently abandon running copies.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let n = MainActor.assumeIsolated { AppState.shared.queue.activeJobs.count }
        if n == 0 { return .terminateNow }
        let a = NSAlert()
        a.messageText = n == 1 ? "A job is still running" : "\(n) jobs are still running"
        a.informativeText = "Quitting now stops them. Files already copied stay where they are, but the rest will not be transferred."
        a.addButton(withTitle: "Keep Running")
        a.addButton(withTitle: "Quit Anyway")
        return a.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}

@main
struct TomsterCommanderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        Window("Tomster Commander", id: "main") {
            ContentView().environmentObject(AppState.shared)
        }
        .defaultSize(width: 1100, height: 650)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Setup & Permissions…") { AppState.shared.showSetup = true }
                PhoneReportButton()
            }
        }
        Window("iPhone Diagnostics", id: "phone-report") {
            PhoneReportView()
        }
        .defaultSize(width: 830, height: 520)
    }
}
