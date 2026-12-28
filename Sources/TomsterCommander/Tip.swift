import AppKit

/// Lets hover pop-ups open only when the mouse itself moves, not when rows slide under a resting pointer.
@MainActor
enum HoverGate {
    private static var last = NSEvent.mouseLocation
    static var shownFor: UUID?               // the row whose pop-ups are open or on their way

    /// Whether the pointer is somewhere else than it was last time.
    static func moved() -> Bool {
        let now = NSEvent.mouseLocation
        defer { last = now }
        return now != last
    }

    /// The keyboard or the scroll wheel changes what is shown: close the pop-ups until the mouse moves again.
    static func reset() {
        last = NSEvent.mouseLocation
        shownFor = nil
        FastTip.shared.hide(); HoverPreview.shared.hide()
    }
}

/// Quick tooltip (half a second) in place of the slow system one.
@MainActor
final class FastTip {
    static let shared = FastTip()
    private var panel: NSPanel?
    private let label = NSTextField(labelWithString: "")
    private var work: DispatchWorkItem?

    func show(_ text: String, after delay: Double = 0.5) {
        cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.present(text) } }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    func hide() {
        cancel()
        panel?.orderOut(nil)
    }

    private func cancel() { work?.cancel(); work = nil }

    private func build() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .transient]
        let v = NSView()
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor(calibratedRed: 0.99, green: 0.98, blue: 0.90, alpha: 1).cgColor
        v.layer?.cornerRadius = 5
        v.layer?.borderWidth = 1
        v.layer?.borderColor = NSColor(calibratedWhite: 0.55, alpha: 1).cgColor
        label.font = NSFont(name: "Tahoma", size: 12) ?? .systemFont(ofSize: 12)
        label.textColor = NSColor(calibratedWhite: 0.1, alpha: 1)
        label.lineBreakMode = .byClipping
        v.addSubview(label)
        p.contentView = v
        return p
    }

    private func present(_ text: String) {
        let p = panel ?? build()
        panel = p
        label.stringValue = text
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + 16, height: label.frame.height + 8)
        label.frame.origin = NSPoint(x: 8, y: 4)
        let mouse = NSEvent.mouseLocation
        var origin = NSPoint(x: mouse.x + 12, y: mouse.y - size.height - 16)
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            let f = screen.visibleFrame
            origin.x = min(max(origin.x, f.minX + 4), f.maxX - size.width - 4)
            if origin.y < f.minY + 4 { origin.y = mouse.y + 20 }
            origin.y = min(max(origin.y, f.minY + 4), f.maxY - size.height - 4)
        }
        p.setFrame(NSRect(origin: origin, size: size), display: true)
        p.orderFrontRegardless()
    }
}
