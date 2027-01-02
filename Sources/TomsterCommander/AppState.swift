import AppKit
import SwiftUI

enum Side { case left, right }

/// Lets the files dragged out of a pane be copied, linked or opened by the receiving app (VLC, Finder, mail…).
final class DragSource: NSObject, NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .move, .link, .generic]
    }
}

final class MenuAction: NSObject {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func fire(_ sender: Any?) { run() }
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    let left = Pane(key: "leftDir")
    let right = Pane(key: "rightDir")
    @Published var active: Side = (UserDefaults.standard.string(forKey: "activeSide") == "right") ? .right : .left {
        didSet { UserDefaults.standard.set(active == .left ? "left" : "right", forKey: "activeSide") }
    }
    @Published var status = "Ready" { didSet { scheduleStatusReset() } }
    private var statusToken = 0

    /// Messages fade back to "Ready" (which is not shown), errors stay a bit longer.
    private func scheduleStatusReset() {
        guard status != "Ready", !status.hasSuffix("…") else { return }
        statusToken += 1
        let token = statusToken
        let delay: Double = (status.hasPrefix("Error") || status.hasPrefix("Cannot")) ? 20 : 6
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated { if self?.statusToken == token { self?.status = "Ready" } }
        }
    }
    @Published var fkeysOn = false
    @Published var fontSize: Double = {
        let v = UserDefaults.standard.double(forKey: "fontSize")
        return v == 0 ? 12 : v
    }() {
        didSet { UserDefaults.standard.set(fontSize, forKey: "fontSize") }
    }
    @Published var volumes: [Volume] = Volumes.all()
    @Published var showSetup = false
    let queue = JobQueue()
    @Published var showQueue = false {
        didSet { if !showQueue { flushFinished() } }
    }
    private var finishedShown: [Job] = []        // done jobs kept in the open pop-up until it closes
    private func flushFinished() { for j in finishedShown { queue.remove(j) }; finishedShown = [] }
    /// A finished job leaves the queue; while the pop-up is open it stays until the pop-up goes, so it never shows empty.
    private func retire(_ job: Job) {
        if showQueue { finishedShown.append(job); if queuePoppedUp { closeQueueSoon() } } else { queue.remove(job) }
    }
    private var queueCloser: DispatchWorkItem?
    private(set) var queuePoppedUp = false          // it opened by itself, so it also goes away by itself

    /// Closes the queue pop-up a second from now, fading it out, unless the pointer is on it.
    func closeQueueSoon() {
        keepQueueOpen()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.fadeOutQueue() } }
        queueCloser = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }
    private func queueWindows() -> [NSWindow] {
        NSApp.windows.filter { String(describing: type(of: $0)).contains("Popover") && $0.isVisible }
    }
    private func fadeOutQueue() {
        let wins = queueWindows()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.5
            for w in wins { w.animator().alphaValue = 0 }
        }
        let done = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.showQueue = false; self?.queuePoppedUp = false
                for w in wins { w.alphaValue = 1 }
            }
        }
        queueCloser = done
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: done)
    }
    func keepQueueOpen() {
        queueCloser?.cancel(); queueCloser = nil
        for w in queueWindows() where w.alphaValue < 1 {      // the pointer came back during the fade
            NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.1; w.animator().alphaValue = 1 }
        }
    }
    /// Opened by the button or for a failure: it stays until it is dismissed.
    func pinQueue() { keepQueueOpen(); queuePoppedUp = false }
    @Published var showLog = false
    /// Font button: changes the list font of the active pane only.
    func cycleFont() { current.cycleFont() }
    let log = ActionLog()
    @Published var shortcuts: [Shortcut] = ShortcutStore.load() { didSet { ShortcutStore.save(shortcuts) } }
    @Published var editing: ShortcutDraft?
    let perms = Permissions()
    private var monitor: Any?
    private var mouseMonitor: Any?
    private var scrollMonitor: Any?
    private var menuOpen = false
    var hoverRow: (side: Side, id: String)?          // the row under the pointer (set by the row views)
    private var dragRow: (side: Side, id: String)?
    private(set) var clickShift = false              // Shift held when the mouse went down
    private var dragOrigin: NSPoint = .zero
    private let dragSource = DragSource()
    private var refreshTimer: Timer?

    private var stamps: [String: Date] = [:]
    private var lastFull = Date.distantPast

    /// Every 10 s while the app is active each panel checks its folder's modified date (a very cheap look) and
    /// re-reads it only if that changed; a full re-read also happens when the app is switched to, and at least
    /// once a minute (the date does not change when a file inside only grows). Nothing runs in the background,
    /// during a name edit, a job or a sheet, or on a phone, an archive or the ⌘B view.
    private func quietRefresh(force: Bool = false) {
        guard NSApp.isActive, NSApp.modalWindow == nil, NSApp.keyWindow?.attachedSheet == nil, !queue.hasActive else { return }
        let full = force || Date().timeIntervalSince(lastFull) >= 59
        if full { lastFull = Date(); volumes = Volumes.all() }
        for p in [left, right] where !p.loading && p.renamingID == nil && !p.branch
            && !Phone.isPhone(p.dir) && Archive.realFolder(p.dir) == p.dir {
            let path = p.dir.path, key = (p === left ? "L" : "R") + path
            Task { [weak self, weak p] in
                let m = await Task.detached { (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date }.value
                guard let self, let p, !p.loading, p.renamingID == nil, p.dir.path == path else { return }
                if full || m != self.stamps[key] {
                    self.stamps[key] = m
                    p.reload(select: p.selectedItem.flatMap { $0.isParent ? nil : $0.url })
                }
            }
        }
    }

    private init() {
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.volumes = Volumes.all() }
            }
        }
        // Quiet refresh while the app is active, so changes made elsewhere show up (see quietRefresh).
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.quietRefresh() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.quietRefresh(force: true) }
        }
        Phone.shared.onChange = { [weak self] name in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.volumes = Volumes.all()
                if let name {
                    self.status = "\(name) is here"
                    for p in [self.left, self.right] where Phone.isPhone(p.dir) && !p.loading { p.reload() }   // back again: show it fresh
                } else {
                    let home = FileManager.default.homeDirectoryForCurrentUser
                    for p in [self.left, self.right] where Phone.isPhone(p.dir) { p.go(to: home) }
                }
            }
        }
        Phone.shared.renamed = { [weak self] in
            MainActor.assumeIsolated { self?.volumes = Volumes.all() }
        }
        Phone.shared.browsing = { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return false }
                return Phone.isPhone(self.left.dir) || Phone.isPhone(self.right.dir)
            }
        }
        Phone.shared.recovered = { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                for p in [self.left, self.right] where Phone.isPhone(p.dir) && !p.loading && p.note != nil {
                    p.reload()
                }
            }
        }
        for (event, label) in [(NSWorkspace.willSleepNotification, "mac.sleep"),
                               (NSWorkspace.didWakeNotification, "mac.wake")] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: event, object: nil, queue: .main) { _ in
                PhoneTrace.shared.log(label)
            }
        }
        Phone.shared.watch()
        queue.onFinish = { [weak self] job in MainActor.assumeIsolated { self?.jobFinished(job) } }
        queue.onTick = { [weak self] in MainActor.assumeIsolated { self?.refreshDestinations() } }
        queue.onStartFromIdle = { [weak self] in MainActor.assumeIsolated {
            guard let self, !self.showQueue else { return }          // already open: leave it as it is
            self.showQueue = true; self.queuePoppedUp = true; self.closeQueueSoon()
        } }
    }

    // MARK: Queue and refresh

    private func jobFinished(_ job: Job) {
        log.add(job: job)
        // A job cannot modify the read-only phone. Keep its listing and scroll position.
        for pane in [left, right] where !Phone.isPhone(pane.dir) {
            pane.folderSizes = [:]
            pane.reload()
        }
        volumes = Volumes.all()
        let stuck = job.control.noTrash          // a drive with no Trash that was not recognised beforehand: ask again
        if !stuck.isEmpty {
            DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.confirmErase(stuck, noTrash: true) } }
        }
        switch job.state {
        case .done: status = "\(job.kind.verb) finished: \(job.title)"; retire(job)       // the log keeps it
        case .failed:
            status = "Error: \(job.error ?? "the job failed")"
            if job.control.noTrash.isEmpty { pinQueue(); showQueue = true }     // a failure stays on screen
        case .cancelled: status = "\(job.kind.verb) cancelled"; retire(job)
        default: break
        }
    }

    /// While a transfer runs, keep the pane that shows its destination up to date.
    private func refreshDestinations() {
        let dests = Set(queue.activeJobs.compactMap { $0.destDir?.path })
        for p in [left, right] where dests.contains(p.dir.path) { p.reload() }
    }

    func refresh() {
        volumes = Volumes.all()
        left.folderSizes = [:]; right.folderSizes = [:]
        left.reload(); right.reload()
        status = "Refreshed"
    }

    func volume(for pane: Pane) -> Volume? { Volumes.owner(of: pane.dir, in: volumes) }

    var current: Pane { active == .left ? left : right }
    var other: Pane { active == .left ? right : left }

    // MARK: Keyboard

    func installKeyMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            return MainActor.assumeIsolated { HoverGate.reset(); return self.handle(e) } ? nil : e
        }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            MainActor.assumeIsolated { HoverGate.reset() }
            return e
        }
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] e in
            if let self { MainActor.assumeIsolated { self.handleMouse(e) } }
            return e
        }
    }

    // MARK: Drag out (to VLC, Finder, mail …)

    private func handleMouse(_ e: NSEvent) {
        switch e.type {
        case .leftMouseDown:
            endRenameIfClickedAway(e)
            clickShift = e.modifierFlags.contains(.shift)
            dragRow = (NSApp.modalWindow == nil && NSApp.keyWindow?.attachedSheet == nil) ? hoverRow : nil
            dragOrigin = e.locationInWindow
        case .leftMouseDragged:
            guard let row = dragRow,
                  hypot(e.locationInWindow.x - dragOrigin.x, e.locationInWindow.y - dragOrigin.y) > 6 else { return }
            dragRow = nil
            startDrag(row, event: e)
        default:
            dragRow = nil
        }
    }

    /// A click anywhere but in the name being edited closes the editor (the name is kept, as when pressing Return).
    private func endRenameIfClickedAway(_ e: NSEvent) {
        guard left.renamingID != nil || right.renamingID != nil, let win = e.window else { return }
        if let hit = win.contentView?.hitTest(e.locationInWindow), hit is NSTextView || hit is NSTextField { return }
        win.makeFirstResponder(nil)
        DispatchQueue.main.async { [weak self] in
            self?.left.renamingID = nil; self?.right.renamingID = nil      // in case the editor had lost focus already
        }
    }

    private func startDrag(_ row: (side: Side, id: String), event: NSEvent) {
        guard let view = NSApp.keyWindow?.contentView else { return }
        let pane = row.side == .left ? left : right
        guard let grabbed = pane.items.first(where: { $0.id == row.id }), !grabbed.isParent else { return }
        var items = pane.items.filter { pane.marked.contains($0.id) && !$0.isParent }
        if !items.contains(where: { $0.id == grabbed.id }) { items = [grabbed] }      // unmarked row: drag just that one
        FastTip.shared.hide(); HoverPreview.shared.hide()
        if items.contains(where: { Archive.isInside($0.url) || Phone.isPhone($0.url) }) { status = "Copy the files to this Mac first (F5), then drag them"; return }
        let p = view.convert(event.locationInWindow, from: nil)
        let dragItems: [NSDraggingItem] = items.enumerated().map { (i, it) in
            let d = NSDraggingItem(pasteboardWriter: it.url as NSURL)
            let icon: NSImage = it.isDir ? NSWorkspace.shared.icon(forFile: it.url.path) : IconCache.icon(for: it)
            let off = CGFloat(min(i, 10)) * 3
            d.setDraggingFrame(NSRect(x: p.x - 14 + off, y: p.y - 14 - off, width: 28, height: 28), contents: icon)
            return d
        }
        let session = view.beginDraggingSession(with: dragItems, event: event, source: dragSource)
        session.draggingFormation = .stack
        status = items.count == 1 ? "Dragging \(items[0].url.lastPathComponent)" : "Dragging \(items.count) files"
    }

    /// Called by the real F-keys (via the key monitor) and by the remapped media keys (via FKeyTap).
    func fkey(_ n: Int, cmd: Bool = false, shift: Bool = false) {
        if menuOpen || NSApp.keyWindow is AuxWindow { return }
        if NSApp.keyWindow?.sheetParent != nil || NSApp.keyWindow?.attachedSheet != nil { return }
        if cmd {
            if n == 1 { showDrives(.left) } else if n == 2 { showDrives(.right) }
            return
        }
        switch n {
        case 3: lister(edit: false)
        case 4: lister(edit: true)
        case 5: copyOrMove(move: false)
        case 6: copyOrMove(move: true)
        case 7: newFolder()
        case 8: shift ? deletePermanently() : delete()
        default: break
        }
    }

    private func handle(_ e: NSEvent) -> Bool {
        if NSApp.keyWindow is AuxWindow { return false }
        if NSApp.modalWindow != nil || NSApp.keyWindow?.firstResponder is NSText { return false }
        if NSApp.keyWindow?.sheetParent != nil || NSApp.keyWindow?.attachedSheet != nil { return false }   // typing in a sheet
        let mods = e.modifierFlags.intersection([.command, .control, .option, .shift])
        if mods.contains(.command), mods.isSubset(of: [.command, .shift]) {   // Cmd +, Cmd -, Cmd 0
            switch e.keyCode {
            case 24, 69: fontSize = min(24, fontSize + 1); return true
            case 27, 78: fontSize = max(9, fontSize - 1); return true
            case 29, 82: fontSize = 12; return true
            case 15 where mods == [.command]: refresh(); return true                 // Cmd+R
            case 47 where mods == [.command, .shift]: toggleHidden(); return true   // Cmd+Shift+.
            case 0 where mods == [.command]: current.markAll(); return true         // Cmd+A
            case 11 where mods == [.command]: current.toggleBranch(); return true   // Cmd+B
            case 3 where mods == [.command]: openFind(); return true                // Cmd+F
            case 122 where mods == [.command]: fkey(1, cmd: true); return true     // Cmd+F1
            case 120 where mods == [.command]: fkey(2, cmd: true); return true     // Cmd+F2
            default: return false
            }
        }
        if mods == [.shift] {                       // Shift+arrows: select a range
            switch e.keyCode {
            case 126: current.move(-1, extend: true)
            case 125: current.move(1, extend: true)
            case 116: current.move(-current.pageStep, extend: true)
            case 121: current.move(current.pageStep, extend: true)
            case 123: current.move(-current.sideStep, extend: true)
            case 115: current.move(-1_000_000, extend: true)
            case 124: current.move(current.sideStep, extend: true)
            case 119: current.move(1_000_000, extend: true)
            case 100: if !e.isARepeat { fkey(8, shift: true) }
            default: return false
            }
            return true
        }
        if mods == [.option], e.keyCode == 98 { openFind(); return true }          // Alt+F7, as in Total Commander
        guard mods.isEmpty else { return false }
        switch e.keyCode {
        case 126: current.move(-1)
        case 125: current.move(1)
        case 116: current.move(-current.pageStep)          // Page Up
        case 121: current.move(current.pageStep)           // Page Down
        case 123: current.move(-current.sideStep)   // Left: a column back in two-column view, else the top
        case 124: current.move(current.sideStep)    // Right: a column on in two-column view, else the bottom
        case 115: current.move(-1_000_000)   // Home
        case 119: current.move(1_000_000)    // End
        case 36, 76: current.open()          // Return / Enter
        case 48: active = (active == .left) ? .right : .left   // Tab
        case 51: current.up()                // Backspace
        case 49: current.toggleMark()        // Space: mark, and size of a folder
        case 53: current.clearMarks()        // Esc
        case 99: if !e.isARepeat { fkey(3) }
        case 118: if !e.isARepeat { fkey(4) }
        case 96: if !e.isARepeat { fkey(5) }
        case 97: if !e.isARepeat { fkey(6) }
        case 98: if !e.isARepeat { fkey(7) }
        case 100: if !e.isARepeat { fkey(8) }
        default: return false
        }
        return true
    }

    // MARK: Drives

    /// Switch a pane to a drive. If the other pane is already on that drive, mirror it exactly
    /// (same folder, cursor on the same item); otherwise go to the folder last used on that drive.
    func switchDrive(_ side: Side, to v: Volume) {
        active = side
        let pane = side == .left ? left : right
        let other = side == .left ? right : left
        if Volumes.rootPath(of: other.dir) == v.url.path {
            var sel: URL?
            if let it = other.selectedItem, !it.isParent { sel = it.url }
            pane.go(to: other.dir, select: sel)
            return
        }
        pane.switchDrive(to: v)
    }

    /// The Mac share sheet (Mail, Messages, AirDrop…) for the marked files or the one under the cursor.
    func share() {
        let urls = targets(current).filter { !$0.isParent }.map { $0.url }
        guard !urls.isEmpty, !Phone.isPhone(current.dir), let view = NSApp.keyWindow?.contentView else { return }
        let picker = NSSharingServicePicker(items: urls)
        let at = view.convert(view.window!.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        picker.show(relativeTo: NSRect(x: at.x, y: at.y, width: 1, height: 1), of: view, preferredEdge: .minY)
    }

    func showDrives(_ side: Side) {
        guard !menuOpen, let win = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        active = side
        let pane = side == .left ? left : right
        let here = volume(for: pane)
        var keep: [MenuAction] = []
        let menu = NSMenu()
        for v in volumes {
            var title = v.name
            if let f = v.free { title += "    \(ByteCountFormatter.string(fromByteCount: f, countStyle: .file)) free" }
            let act = MenuAction { [weak self] in MainActor.assumeIsolated { self?.switchDrive(side, to: v) } }
            keep.append(act)
            let item = NSMenuItem(title: title, action: #selector(MenuAction.fire(_:)), keyEquivalent: "")
            item.target = act
            item.state = (v.id == here?.id) ? .on : .off
            menu.addItem(item)
        }
        let titlebar = win.frame.height - win.contentLayoutRect.height
        let x = win.frame.minX + (side == .left ? 0 : win.frame.width / 2) + 8
        let y = win.frame.maxY - titlebar - 4
        menuOpen = true
        // The menu opens with its top row highlighted: once it is up, press Down once.
        let t = Timer(timeInterval: 0.05, repeats: false) { _ in
            for down in [true, false] {
                if let ev = NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [.numericPad, .function],
                                             timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                                             characters: String(UnicodeScalar(NSDownArrowFunctionKey)!),
                                             charactersIgnoringModifiers: String(UnicodeScalar(NSDownArrowFunctionKey)!),
                                             isARepeat: false, keyCode: 125) { NSApp.postEvent(ev, atStart: false) }
            }
        }
        RunLoop.main.add(t, forMode: .common); RunLoop.main.add(t, forMode: .eventTracking)
        menu.popUp(positioning: nil, at: NSPoint(x: x, y: y), in: nil)
        menuOpen = false
        _ = keep
    }

    func toggleHidden() {
        let on = !UserDefaults.standard.bool(forKey: "showHidden")
        UserDefaults.standard.set(on, forKey: "showHidden")
        left.reload(); right.reload()
        status = on ? "Showing hidden files" : "Hiding hidden files"
    }

    // MARK: Shortcuts

    func addShortcut() {
        let dir = Archive.realFolder(current.dir)
        let name = dir.lastPathComponent.isEmpty ? "Root" : dir.lastPathComponent
        editing = ShortcutDraft(shortcut: Shortcut(name: name, path: dir.path, icon: "star.fill"), isNew: true)
    }

    /// The active pane jumps to the shortcut's folder.
    func go(_ s: Shortcut) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: s.path, isDirectory: &isDir), isDir.boolValue else {
            status = "Cannot find “\(s.name)” (\(s.path)) — is the drive connected?"
            return
        }
        current.go(to: URL(fileURLWithPath: s.path))
    }

    // MARK: NTFS writing

    func enableWriting(_ v: Volume) {
        if v.ntfsWritable == true { status = "Writing is already on for \(v.name)"; return }
        if queue.hasActive { status = "Cannot remount while jobs are running"; return }
        guard confirm("Enable writing on “\(v.name)”?",
                      "The drive is unmounted for a moment and mounted again with writing on. Close any files open on it first.",
                      ok: "Enable") else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let moved = [left, right].compactMap { p in Volumes.owner(of: p.dir, in: volumes)?.ntfsWritable != nil ? (p, p.dir) : nil }
        for (p, _) in moved { p.go(to: home) }
        status = "Enabling writing…"
        Task {
            let url = v.url, name = v.name
            let err = await Task.detached { NTFS.enableWriting(url, name: name) }.value
            volumes = Volumes.all()
            for (p, dir) in moved where FileManager.default.fileExists(atPath: dir.path) { p.go(to: dir) }
            status = err.map { "Cannot enable writing: \($0)" } ?? "Writing is on"
        }
    }

    // MARK: Eject

    func eject(_ v: Volume) {
        if queue.hasActive {
            let a = NSAlert()
            a.messageText = "Jobs are still running"
            a.informativeText = "Wait for the queue to finish, or cancel the jobs, before ejecting a drive."
            a.addButton(withTitle: "OK")
            a.runModal()
            return
        }
        guard confirm("Eject “\(v.name)”?",
                      "The drive will be unmounted and ejected. Make sure nothing is still copying to or from it.",
                      ok: "Eject") else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser
        for p in [left, right] where Volumes.owner(of: p.dir, in: volumes)?.id == v.id { p.go(to: home) }
        status = "Ejecting \(v.name)…"
        let url = v.url, name = v.name
        Task {
            let err: String? = await Task.detached {
                do { try NSWorkspace.shared.unmountAndEjectDevice(at: url); return nil } catch {
                    // FUSE / network-style mounts (e.g. NTFS via FUSE-T): plain unmount
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: "/sbin/umount")
                    p.arguments = [url.path]
                    try? p.run(); p.waitUntilExit()
                    return p.terminationStatus == 0 ? nil : error.localizedDescription
                }
            }.value
            volumes = Volumes.all()
            status = err.map { "Cannot eject \(name): \($0)" } ?? "Ejected \(name) – safe to unplug"
        }
    }

    // MARK: Context menu helpers

    func select(_ side: Side, _ idx: Int) {
        active = side
        let pane = side == .left ? left : right
        pane.click(idx)
        if let it = pane.selectedItem, !pane.marked.contains(it.id) { pane.clearMarks() }   // right-click on an unmarked item acts on it alone
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([Archive.locate(url)?.archive ?? url]) }

    func copyPath(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
        status = "Path copied"
    }

    func openFind() { FindWindow.shared.open(folder: Archive.realFolder(current.dir), otherFolder: Archive.realFolder(other.dir)) }

    // MARK: VLC

    static let vlc = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "org.videolan.vlc")

    /// Videos, music and folders: what VLC can take.
    static func playable(_ item: FileItem) -> Bool {
        if item.isDir { return !item.isParent }
        if ["mkv", "avi", "wmv", "flv", "webm", "ts", "m2ts", "vob", "ogm", "rmvb", "divx", "flac", "ogg", "opus"].contains(item.ext.lowercased()) { return true }
        let cat = Cat.of(item.url)
        return cat == .videos || cat == .music
    }

    /// Hands the marked items (or the one under the cursor) to VLC as one playlist, in list order.
    func playInVLC() {
        guard let vlc = AppState.vlc else { status = "Cannot find VLC — install it from videolan.org"; return }
        let urls = targets(current).filter(AppState.playable).map { $0.url }
        guard !urls.isEmpty else { status = "Cannot play — no videos or music selected"; return }
        if urls.contains(where: { Archive.isInside($0) || Phone.isPhone($0) }) { status = "Cannot play from an archive or the iPhone — copy the files to this Mac first (F5)"; return }
        NSWorkspace.shared.open(urls, withApplicationAt: vlc, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let error else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { AppState.shared.status = "Error: \(error.localizedDescription)" } }
        }
        status = urls.count == 1 ? "Playing \(urls[0].lastPathComponent) in VLC" : "Playing \(urls.count) items in VLC"
    }

    /// "Select special": mark by a mask typed into a small window.
    func selectSpecial() {
        let pane = current
        let alert = NSAlert()
        alert.messageText = "Select special"
        alert.informativeText = "*.jpg;*.png   report*   or just part of a name"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = "*.*"
        alert.accessoryView = field
        alert.addButton(withTitle: "Select")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        selectAllWhenShown(field)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let n = pane.mark(matching: field.stringValue)
        status = n == 1 ? "Selected 1 item" : "Selected \(n) items"
    }

    /// Asks for the password of every locked archive the items come from. False: give up.
    private func unlock(_ urls: [URL]) -> Bool {
        var wanted: [URL: [String]] = [:]
        for u in urls { if let l = Archive.locate(u), !l.inner.isEmpty { wanted[l.archive, default: []].append(l.inner) } }
        for (archive, inners) in wanted {
            guard (try? Archive.locked(archive, inners))?.isEmpty == false else { continue }
            guard Archive.canDecrypt(archive) else { status = "Cannot unpack: password-protected RAR and 7z are not supported yet"; return false }
            var wrong = false
            while true {
                if Archive.password(archive) != nil {
                    do { try Archive.checkPassword(archive, inners); break }
                    catch { Archive.setPassword(nil, archive); wrong = true }
                }
                let a = NSAlert()
                a.messageText = wrong ? "That password did not work" : "Password needed"
                a.informativeText = archive.lastPathComponent
                let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
                a.accessoryView = field
                a.addButton(withTitle: "OK")
                a.addButton(withTitle: "Cancel")
                a.window.initialFirstResponder = field
                guard a.runModal() == .alertFirstButtonReturn else { return false }
                Archive.setPassword(field.stringValue, archive)
            }
        }
        return true
    }

    /// Fetches one file from the iPhone into a temporary folder and opens it.
    func openFromPhone(_ url: URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("TomsterCommander/" + UUID().uuidString)
        let out = dir.appendingPathComponent(url.lastPathComponent)
        status = "Fetching \(url.lastPathComponent)…"
        Task {
            let err: String? = await Task.detached {
                do {
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    try Phone.shared.download(url, to: out) { _ in }
                    return nil
                } catch { return error.localizedDescription }
            }.value
            if let err { status = "Error: \(err)"; return }
            status = "Opened a copy of \(url.lastPathComponent)"
            NSWorkspace.shared.open(out)
        }
    }

    /// Unpacks one file to a temporary folder and opens it. Changes made to it are not written back.
    func openFromArchive(_ url: URL) {
        guard let loc = Archive.locate(url), unlock([url]) else { return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("TomsterCommander/" + UUID().uuidString)
        let out = dir.appendingPathComponent(url.lastPathComponent)
        status = "Unpacking \(url.lastPathComponent)…"
        Task {
            let err: String? = await Task.detached {
                do {
                    try Archive.extract(loc.archive, targets: [(loc.inner, out)], checkpoint: {},
                                        startFile: { _, _, _ in }, wrote: { _ in }, endFile: {})
                    return nil
                } catch { return error.localizedDescription }
            }.value
            if let err { status = "Error: \(err)"; return }
            status = "Opened a temporary copy of \(url.lastPathComponent)"
            NSWorkspace.shared.open(out)
        }
    }

    /// Archives can be read but not changed.
    private func refuseInArchive(_ dir: URL) -> Bool {
        if Phone.isPhone(dir) { status = "The iPhone is read-only — copy the files off it with F5"; return true }
        guard Archive.locate(dir) != nil else { return false }
        status = "Cannot change an archive — copy the files out with F5"
        return true
    }

    func rename() {
        guard let item = current.selectedItem, !item.isParent, !refuseInArchive(current.dir) else { return }
        current.renamingID = item.id
    }

    func performRename(_ item: FileItem, _ raw: String, in pane: Pane) {
        let name = raw.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !name.contains("/"), name != item.url.lastPathComponent else { return }
        if refuseInArchive(pane.dir) { return }
        let target = item.url.deletingLastPathComponent().appendingPathComponent(name)
        // Changing only the capitals finds the file itself under the new name: that is not a clash.
        let sameItem = name.lowercased() == item.url.lastPathComponent.lowercased() && fileID(item.url) == fileID(target)
        if !sameItem, fileID(target) != nil {
            // Asked a moment later, so the name editor is gone before the pop-up opens.
            DispatchQueue.main.async { [self] in
                guard confirm("Replace “\(name)”?",
                              "“\(name)” already exists here. If you replace it, the old one is moved to the Trash.",
                              ok: "Replace") else { status = "Not renamed"; return }
                move(item, to: target, replacing: true, in: pane)
            }
            return
        }
        move(item, to: target, replacing: false, in: pane)
    }

    /// Identifies what is at a path (a link itself, not what it points to); nil when there is nothing.
    private func fileID(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.systemFileNumber] as? Int
    }

    private func move(_ item: FileItem, to target: URL, replacing: Bool, in pane: Pane) {
        let name = target.lastPathComponent
        do {
            if replacing {
                var trashed: NSURL?
                try FileManager.default.trashItem(at: target, resultingItemURL: &trashed)
                log.add(LogEntry(date: Date(), action: "Delete", what: name, from: target.path, to: (trashed as URL?)?.path ?? "Trash", result: "ok", detail: "Replaced by a rename", bytes: 0))
            }
            // POSIX rename, because FileManager refuses a change of capitals only.
            guard Darwin.rename(item.url.path, target.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            pane.reload(select: target)
            (pane === left ? right : left).reload()
            log.add(LogEntry(date: Date(), action: "Rename", what: item.url.lastPathComponent + " → " + name, from: item.url.path, to: target.path, result: "ok", detail: "", bytes: 0))
            status = "Renamed to \(name)"
        } catch {
            pane.reload()
            status = "Error: \(error.localizedDescription)"
        }
    }

    // MARK: Operations

    private func confirm(_ title: String, _ info: String, ok: String) -> Bool {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = info
        a.addButton(withTitle: ok)
        a.addButton(withTitle: "Cancel")
        return a.runModal() == .alertFirstButtonReturn
    }

    private func finish(_ label: String, _ work: @escaping @Sendable () throws -> Void) {
        status = label + "…"
        Task {
            let err: String? = await Task.detached {
                do { try work(); return nil } catch { return error.localizedDescription }
            }.value
            left.folderSizes = [:]; right.folderSizes = [:]
            left.reload()
            right.reload()
            status = err.map { "Error: \($0)" } ?? "Done: \(label)"
        }
    }

    /// Marked items in the pane, or just the item under the cursor.
    func targets(_ pane: Pane) -> [FileItem] {
        let m = pane.items.filter { pane.marked.contains($0.id) && !$0.isParent }
        if !m.isEmpty { return m }
        if let s = pane.selectedItem, !s.isParent { return [s] }
        return []
    }

    func copyOrMove(move: Bool) {
        transfer(targets(current), to: other.dir, move: move, from: current)
    }

    /// Files dropped on a panel: copy into its folder, or move with Shift.
    func dropped(_ urls: [URL], onto side: Side, move: Bool, into folder: URL? = nil) {
        let target = side == .left ? left : right
        let items: [FileItem] = urls.compactMap { u in
            guard FileManager.default.fileExists(atPath: u.path) else { return nil }
            let r = try? u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
            return FileItem(url: u, name: u.lastPathComponent, isDir: r?.isDirectory ?? false,
                            size: r?.fileSize.map(Int64.init), modified: r?.contentModificationDate)
        }
        active = side
        transfer(items, to: folder ?? target.dir, move: move, from: [left, right].first { p in
            items.contains { p.marked.contains($0.id) } })
    }

    func transfer(_ items: [FileItem], to destDir: URL, move: Bool, from source: Pane?) {
        guard !items.isEmpty else { return }
        let verb = move ? "Move" : "Copy"
        if Phone.isPhone(destDir) { status = "Cannot \(verb.lowercased()) onto the iPhone — it is read-only here"; return }
        if move && items.contains(where: { Phone.isPhone($0.url) }) { status = "Cannot move off the iPhone — use F5 to copy"; return }
        if Archive.locate(destDir) != nil { status = "Cannot \(verb.lowercased()) into an archive — open a normal folder in the other panel"; return }
        if move && items.contains(where: { Archive.locate($0.url) != nil }) { status = "Cannot move out of an archive — use F5 to copy"; return }
        if !FileManager.default.isWritableFile(atPath: destDir.path) {
            let vol = Volumes.rootPath(of: destDir)
            let name = vol == "/" ? "this folder" : URL(fileURLWithPath: vol).lastPathComponent
            status = "\(name) is read-only — can't \(verb.lowercased()) there. Remount it read-write (e.g. with NFTS Mount) and try again."
            return
        }
        var jobs: [(URL, URL, Bool)] = []          // source, target, replace existing
        for item in items {
            let src = item.url
            if src.deletingLastPathComponent().path == destDir.path {
                status = "Source and target are the same folder"; return
            }
            if item.isDir && (destDir.path == src.path || destDir.path.hasPrefix(src.path + "/")) {
                status = "Cannot \(verb.lowercased()) a folder into itself"; return
            }
            let target = destDir.appendingPathComponent(src.lastPathComponent)
            jobs.append((src, target, FileManager.default.fileExists(atPath: target.path)))
        }
        let conflicts = jobs.filter { $0.2 }.count
        if conflicts > 0 {
            let title = conflicts == 1 ? "“\(items.first { _ in true }!.url.lastPathComponent)” already exists in the target folder."
                                       : "\(conflicts) items already exist in the target folder."
            guard confirm(title, "The existing ones will be moved to the Trash.", ok: "Replace") else { return }
        }
        guard unlock(items.map { $0.url }) else { return }
        let what = items.count == 1 ? items[0].url.lastPathComponent : "\(items.count) items"
        let dest = destDir.lastPathComponent.isEmpty ? "/" : destDir.lastPathComponent
        source?.clearMarks()
        queue.add(kind: move ? .move : .copy, title: "\(verb) \(what) → \(dest)",
                  items: jobs.map { JobItem(src: $0.0, dst: $0.1, replace: $0.2) }, destDir: destDir)
        status = "Added to the queue: \(verb) \(what)"
    }

    func delete() {
        let items = targets(current)
        guard !items.isEmpty, !refuseInArchive(current.dir) else { return }
        // a drive without a Trash: say at once that deleting there is for good
        if !Phone.isPhone(current.dir) && items.allSatisfy({ Self.hasNoTrash($0.url) }) { deletePermanently(noTrash: true); return }
        let title = items.count == 1 ? "Move “\(items[0].url.lastPathComponent)” to the Trash?"
                                     : "Move \(items.count) items to the Trash?"
        let info = items.count == 1 ? items[0].url.path : "From \(current.dir.path)"
        guard confirm(title, info, ok: "Move to Trash") else { return }
        let urls = items.map { $0.url }
        current.clearMarks()
        queue.add(kind: .trash, title: items.count == 1 ? "Delete \(urls[0].lastPathComponent)" : "Delete \(urls.count) items",
                  items: urls.map { JobItem(src: $0, dst: nil, replace: false) }, destDir: nil)
    }

    private static func hasNoTrash(_ url: URL) -> Bool {
        do { _ = try FileManager.default.url(for: .trashDirectory, in: .userDomainMask, appropriateFor: url, create: false); return false }
        catch let e as NSError { return e.domain == NSCocoaErrorDomain && e.code == NSFeatureUnsupportedError }
    }

    /// Shift+F8: past the Trash, for drives that have none or to free the space at once.
    func deletePermanently(noTrash: Bool = false) {
        let items = targets(current)
        guard !items.isEmpty, !refuseInArchive(current.dir) else { return }
        if Phone.isPhone(current.dir) { status = "Cannot delete on the iPhone — it is read-only here"; return }
        // a mounted drive listed as a folder would lose everything on it
        if let drive = items.first(where: { (try? $0.url.resourceValues(forKeys: [.isVolumeKey]))?.isVolume == true }) {
            status = "\(drive.url.lastPathComponent) is a drive — it is not deleted"; return
        }
        confirmErase(items.map { $0.url }, noTrash: noTrash)
    }

    private func confirmErase(_ urls: [URL], noTrash: Bool) {
        guard let first = urls.first else { return }
        let alert = NSAlert()
        alert.alertStyle = .critical
        let what = urls.count == 1 ? "“\(first.lastPathComponent)”" : "\(urls.count) items"
        alert.messageText = noTrash ? "This drive has no Trash. Delete \(what) permanently?" : "Permanently delete \(what)?"
        alert.informativeText = (urls.count == 1 ? first.path : "From \(first.deletingLastPathComponent().path)")
            + "\n\nThis cannot be undone."
        let del = alert.addButton(withTitle: "Delete Permanently")
        del.hasDestructiveAction = true
        del.keyEquivalent = "\r"
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.window.defaultButtonCell = del.cell as? NSButtonCell
        // macOS does not let Return press a destructive button by itself. Enter on the number pad counts too,
        // also with Shift still held from Shift+F8.
        let enter = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            guard e.keyCode == 36 || e.keyCode == 76, !e.isARepeat, e.window === alert.window else { return e }
            MainActor.assumeIsolated { del.performClick(nil) }
            return nil
        }
        defer { if let enter { NSEvent.removeMonitor(enter) } }
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        queue.add(kind: .erase, title: urls.count == 1 ? "Delete \(first.lastPathComponent)" : "Delete \(urls.count) items",
                  items: urls.map { JobItem(src: $0, dst: nil, replace: false) }, destDir: nil)
    }

    /// The text in a prompt is already selected when it appears, so typing replaces it completely.
    private func selectAllWhenShown(_ field: NSTextField) {
        let t = Timer(timeInterval: 0.02, repeats: false) { _ in
            field.window?.makeFirstResponder(field)
            field.selectText(nil)
        }
        RunLoop.main.add(t, forMode: .common)
        RunLoop.main.add(t, forMode: .modalPanel)
    }

    func newFolder() {
        let pane = current
        if refuseInArchive(pane.dir) { return }
        let alert = NSAlert()
        alert.messageText = "New folder"
        alert.informativeText = "Created in \(pane.dir.path)"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = "New Folder"
        alert.accessoryView = field
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        selectAllWhenShown(field)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !name.contains("/") else { status = "Invalid folder name"; return }
        let url = pane.dir.appendingPathComponent(name, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            pane.branch = false
            pane.reload(select: url)
            other.reload()
            log.add(LogEntry(date: Date(), action: "New folder", what: name, from: pane.dir.path, to: url.path, result: "ok", detail: "", bytes: 0))
            status = "Created \(name)"
        } catch {
            status = "Error: \(error.localizedDescription)"
        }
    }
}
