import AppKit
import SwiftUI
import WebKit

/// Spire Sprinter, the tower-climbing game, in its own window. The game's files travel in
/// Resources/spire (from github.com/TomsterCZ/spire-sprinter).
@MainActor
final class SpireWindow: NSObject, WKScriptMessageHandler {
    static let shared = SpireWindow()
    private var window: AuxWindow?     // AuxWindow: the file panels leave its keys alone
    private var web: WKWebView?
    private var observers: [NSObjectProtocol] = []

    func open() {
        if let window { window.makeKeyAndOrderFront(nil); return }
        guard let page = Bundle.main.resourceURL?.appendingPathComponent("spire/index.html"),
              FileManager.default.fileExists(atPath: page.path) else { return }
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(self, name: "app")

        let height = min((NSScreen.main?.visibleFrame.height ?? 900) - 40, 960)
        let size = NSRect(x: 0, y: 0, width: height * 0.9, height: height)
        let view = WKWebView(frame: size, configuration: config)
        view.underPageBackgroundColor = .black
        view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())

        let w = AuxWindow(contentRect: size, styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = "Spire Sprinter"
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = .black
        w.collectionBehavior = [.fullScreenPrimary]
        w.contentMinSize = NSSize(width: 420, height: 560)
        w.isReleasedWhenClosed = false
        w.contentView = view
        w.center()
        window = w
        web = view

        let center = NotificationCenter.default
        observers = [
            // the game pauses while you are in another window
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.send("blur") }
            },
            center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.send("focus") }
            },
            // closing throws the game away, so its music stops too
            center.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.close() }
            },
        ]
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(view)
    }

    private func send(_ event: String) {
        web?.evaluateJavaScript("dispatchEvent(new Event('\(event)'))")
    }

    private func close() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        web?.configuration.userContentController.removeScriptMessageHandler(forName: "app")
        window?.contentView = nil
        web = nil
        window = nil
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.body as? String == "fullscreen" { window?.toggleFullScreen(nil) }
        if message.body as? String == "close" { window?.performClose(nil) }
    }
}

/// Nutmeg the squirrel's face for the button next to the globe, in the one colour of the other buttons.
struct NutmegIcon: View {
    var body: some View {
        Canvas { g, size in
            g.scaleBy(x: size.width / 32, y: size.height / 32)
            func shape(_ points: [(CGFloat, CGFloat)]) {
                var path = Path()
                path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                path.closeSubpath()
                g.fill(path, with: .color(tcBlue))
            }
            func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) {
                g.fill(Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)), with: .color(tcBlue))
            }
            for side: CGFloat in [-1, 1] {                                   // tufted ears
                shape([(16 + side * 10, 9), (16 + side * 14, 0), (16 + side * 7, 6)])
                shape([(16 + side * 3, 11), (16 + side * 11, 3), (16 + side * 13.5, 18)])
            }
            oval(16, 19.5, 13.5, 12)
            g.blendMode = .destinationOut                                    // eyes, nose and teeth cut out
            for side: CGFloat in [-1, 1] { oval(16 + side * 5.5, 17, 2.7, 3.2) }
            oval(16, 22.5, 2.6, 1.9)
            g.fill(Path(CGRect(x: 13.6, y: 26, width: 2, height: 3.6)), with: .color(.black))
            g.fill(Path(CGRect(x: 16.4, y: 26, width: 2, height: 3.6)), with: .color(.black))
        }
    }
}
