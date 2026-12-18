import SwiftUI

struct PhoneReportView: View {
    @State private var report = PhoneTrace.shared.report()
    @State private var copied = false
    @AppStorage("phoneDisableHeartbeat") private var disabled = false
    @AppStorage("phoneParallel") private var parallel = false
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("iPhone diagnostics").font(.title2.bold())
                Spacer()
                Button("Test connection") { Phone.shared.probe(manual: true) }
                Button("Clear") {
                    PhoneTrace.shared.clear()
                    report = PhoneTrace.shared.report()
                    copied = false
                }
                Button(copied ? "Copied" : "Copy report") {
                    report = PhoneTrace.shared.report()
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(report, forType: .string)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                }.keyboardShortcut("c", modifiers: [.command, .shift])
            }
            Toggle("Check the connection every 15 seconds while browsing the iPhone",
                   isOn: Binding(get: { !disabled }, set: { disabled = !$0 }))
            Toggle("Experimental • Use two iPhone connections for metadata", isOn: $parallel)
                .onChange(of: parallel) { _ in Phone.shared.resetParallel() }
            ScrollView([.horizontal, .vertical]) {
                Text(report).font(.system(.caption, design: .monospaced)).textSelection(.enabled).padding(10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: .textBackgroundColor))
            Text("In memory only. No photo names, device names, network addresses or identifiers. Copy before quitting.")
                .foregroundColor(.secondary).font(.caption)
        }
        .padding(16).frame(minWidth: 660, minHeight: 360)
        .onReceive(timer) { _ in report = PhoneTrace.shared.report() }
    }
}

@MainActor
final class PhoneReportWindow: NSObject, NSWindowDelegate {
    static let shared = PhoneReportWindow()
    private var window: AuxWindow?

    func open() {
        if window == nil {
            let w = AuxWindow(contentRect: NSRect(x: 0, y: 0, width: 830, height: 520),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "iPhone Diagnostics"
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.contentView = NSHostingView(rootView: PhoneReportView())
            w.center()
            window = w
        }
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { window = nil }
}

struct PhoneReportButton: View {
    var body: some View {
        Button("iPhone Diagnostics…") { PhoneReportWindow.shared.open() }
    }
}
