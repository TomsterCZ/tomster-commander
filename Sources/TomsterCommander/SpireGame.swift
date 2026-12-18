import AppKit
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
