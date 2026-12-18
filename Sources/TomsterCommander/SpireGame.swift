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
    }
}

/// Nutmeg the squirrel's face, for the button next to the globe.
struct NutmegIcon: View {
    var body: some View {
        Canvas { g, size in
            g.scaleBy(x: size.width / 32, y: size.height / 32)
            let fur = Color(red: 0.88, green: 0.49, blue: 0.20), dark = Color(red: 0.55, green: 0.27, blue: 0.08)
            let cream = Color(red: 1.0, green: 0.90, blue: 0.75), ink = Color(red: 0.14, green: 0.06, blue: 0.13)
            func shape(_ color: Color, _ points: [(CGFloat, CGFloat)]) {
                var path = Path()
                path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                path.closeSubpath()
                g.fill(path, with: .color(color))
            }
            func oval(_ color: Color, _ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) {
                g.fill(Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)), with: .color(color))
            }
            for side: CGFloat in [-1, 1] {                                   // tufted ears
                shape(dark, [(16 + side * 10, 8), (16 + side * 13, 0), (16 + side * 8, 5)])
                shape(fur, [(16 + side * 3, 11), (16 + side * 11, 3), (16 + side * 13, 18)])
                shape(Color(red: 1.0, green: 0.62, blue: 0.66), [(16 + side * 6, 11), (16 + side * 10, 7), (16 + side * 10.5, 14)])
            }
            oval(fur, 16, 19, 13.5, 12)
            oval(cream, 16, 23.5, 10, 7.5)
            for side: CGFloat in [-1, 1] {
                oval(ink, 16 + side * 5.5, 17, 2.7, 3.2)
                oval(.white, 16 + side * 5.5 - 0.9, 15.8, 0.9, 0.9)
            }
            oval(dark, 16, 21.5, 2.3, 1.7)
            g.fill(Path(CGRect(x: 14, y: 25, width: 1.8, height: 3.2)), with: .color(.white))
            g.fill(Path(CGRect(x: 16.2, y: 25, width: 1.8, height: 3.2)), with: .color(.white))
        }
    }
}
