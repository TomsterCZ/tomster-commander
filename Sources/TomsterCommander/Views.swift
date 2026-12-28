import SwiftUI
import UniformTypeIdentifiers

// MARK: Look

private let folderYellow = Color(red: 0.96, green: 0.77, blue: 0.19)
/// Total Commander's light grey chrome.
private let tcGray = Color(red: 0.925, green: 0.914, blue: 0.847)
/// The calm steel-sky blue of the macOS menu bar (#4E8DBD).
let tcBlue = Color(red: 0.31, green: 0.55, blue: 0.74)

/// Widths of the Size and Modified columns follow the font size, so Name gets everything else.
func sizeColWidth(_ f: Double) -> Double { f * 4.9 }
func dateColWidth(_ f: Double) -> Double { f * 8.9 }
func extColWidth(_ f: Double) -> Double { f * 3.4 }
/// Columns follow the list font but never get narrower than their (fixed-size) header needs.
func extW(_ lf: Double, _ base: Double) -> Double { max(extColWidth(lf), base * 2.2 + 12) }
func sizeW(_ lf: Double, _ base: Double) -> Double { max(sizeColWidth(lf), base * 2.6 + 12) }
func dateW(_ lf: Double, _ base: Double) -> Double { max(dateColWidth(lf), base * 4.6 + 12) }

/// Tahoma, the classic Windows UI font Total Commander uses.
func tcFont(_ size: Double, bold: Bool = false) -> Font {
    .custom(bold ? "Tahoma-Bold" : "Tahoma", size: size)
}

/// Total Commander style folder: yellow, tab at the top left, thin brown outline.
struct FolderIcon: View {
    var body: some View {
        Canvas { ctx, size in
            let sx = size.width / 16, sy = size.height / 13
            func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * sx, y: y * sy) }
            var body = Path()
            body.move(to: P(0.5, 2.5)); body.addLine(to: P(5.5, 2.5)); body.addLine(to: P(6.8, 4))
            body.addLine(to: P(15.5, 4)); body.addLine(to: P(15.5, 12.5)); body.addLine(to: P(0.5, 12.5)); body.closeSubpath()
            let g = Gradient(colors: [Color(red: 1.0, green: 0.95, blue: 0.62), Color(red: 0.96, green: 0.78, blue: 0.22)])
            ctx.fill(body, with: .linearGradient(g, startPoint: P(0, 2), endPoint: P(0, 12.5)))
            ctx.stroke(body, with: .color(Color(red: 0.72, green: 0.52, blue: 0.08)), lineWidth: 1)
            var hi = Path(); hi.move(to: P(1.5, 5.5)); hi.addLine(to: P(14.5, 5.5))
            ctx.stroke(hi, with: .color(Color(red: 1.0, green: 0.97, blue: 0.78)), lineWidth: 1)
        }
    }
}

/// Unified silver button with a soft vertical gradient; brightens with a blue edge on hover.
struct GlossButtonStyle: ButtonStyle {
    var size: Double = 12
    var tinted = false            // a soft blue surface for the main action of a window
    func makeBody(configuration: Configuration) -> some View {
        GlossButtonBody(configuration: configuration, size: size, tinted: tinted)
    }
}

private struct GlossButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let size: Double
    var tinted = false
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let r: CGFloat = 7
        let pressed = configuration.isPressed
        let blue = tcBlue
        configuration.label
            .font(tcFont(size))
            .foregroundColor(Color(white: 0.20))
            .padding(.vertical, 6).padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: r)
                        .fill(LinearGradient(
                            colors: tinted ? (pressed ? [Color(red: 0.62, green: 0.77, blue: 0.89), Color(red: 0.72, green: 0.84, blue: 0.93)]
                                                      : [Color(red: hover ? 0.90 : 0.85, green: hover ? 0.95 : 0.92, blue: 1.0),
                                                         Color(red: hover ? 0.71 : 0.66, green: hover ? 0.84 : 0.80, blue: hover ? 0.95 : 0.92)])
                                   : pressed ? [Color(white: 0.82), Color(white: 0.90)]
                                             : [Color(white: hover ? 1.0 : 0.985), Color(white: hover ? 0.92 : 0.88)],
                            startPoint: .top, endPoint: .bottom))
                    RoundedRectangle(cornerRadius: r - 1)            // soft inner highlight
                        .strokeBorder(LinearGradient(colors: [Color.white.opacity(pressed ? 0 : 0.70), Color.white.opacity(0)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1)
                        .padding(1)
                    RoundedRectangle(cornerRadius: r)
                        .strokeBorder(hover ? blue.opacity(0.55) : tinted ? blue.opacity(0.6) : Color(white: 0.77), lineWidth: 1)
                }
            )
            .shadow(color: hover ? blue.opacity(0.22) : Color.black.opacity(0.08), radius: hover ? 4 : 1, x: 0, y: 1)
            .offset(y: pressed ? 1 : 0)
            .opacity(enabled ? 1 : 0.45)
            .onHover { hover = $0 }
            .animation(.easeOut(duration: 0.12), value: hover)
    }
}

/// Soft rounded translucent container.
struct Card: ViewModifier {
    var radius: CGFloat = 10
    var border: Color = Color.primary.opacity(0.10)
    var borderWidth: CGFloat = 1
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius).fill(tcGray))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(border, lineWidth: borderWidth))
            .clipShape(RoundedRectangle(cornerRadius: radius))
    }
}

extension View {
    func card(radius: CGFloat = 10, border: Color = Color.primary.opacity(0.10), width: CGFloat = 1) -> some View {
        modifier(Card(radius: radius, border: border, borderWidth: width))
    }
}

/// Lets the desktop show faintly through the window.
struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .underWindowBackground
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// Blue title bar like Total Commander's, sitting behind the traffic-light buttons.
final class TitleGradientView: NSView {
    private let grad = CAGradientLayer()
    private let label: NSTextField

    init(frame: NSRect, title: String) {
        label = NSTextField(labelWithString: title)
        super.init(frame: frame)
        wantsLayer = true
        grad.colors = [NSColor(red: 0.39, green: 0.64, blue: 0.82, alpha: 1).cgColor,
                       NSColor(red: 0.29, green: 0.54, blue: 0.73, alpha: 1).cgColor]
        grad.startPoint = CGPoint(x: 0.5, y: 1)
        grad.endPoint = CGPoint(x: 0.5, y: 0)
        layer?.addSublayer(grad)
        label.font = NSFont(name: "Tahoma", size: 13) ?? .systemFont(ofSize: 13)
        label.textColor = .white
        addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }   // keep the window draggable

    override func layout() {
        super.layout()
        grad.frame = bounds
        label.sizeToFit()
        label.frame.origin = CGPoint(x: (bounds.width - label.frame.width) / 2, y: (bounds.height - label.frame.height) / 2)
    }
}

struct WindowTransparency: NSViewRepresentable {
    var title = "Tomster Commander"
    func makeNSView(context: Context) -> NSView { ChromeInstaller(title: title) }
    func updateNSView(_ v: NSView, context: Context) {}
}

/// Styles the window as soon as the view lands in it (a hand-made window may not be there any earlier).
private final class ChromeInstaller: NSView {
    private let title: String
    init(title: String) { self.title = title; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            guard let self, let w = self.window else { return }
            w.isOpaque = false
            w.backgroundColor = .clear
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.styleMask.insert(.fullSizeContentView)
            if let bar = w.standardWindowButton(.closeButton)?.superview,
               !bar.subviews.contains(where: { $0 is TitleGradientView }) {
                let g = TitleGradientView(frame: bar.bounds, title: self.title)
                g.autoresizingMask = [.width, .height]
                bar.addSubview(g, positioned: .below, relativeTo: nil)
            }
            // every window comes back at the size and place it was left in
            let memory = "Commander " + self.title
            if w.frameAutosaveName != memory {
                w.setFrameUsingName(memory)
                w.setFrameAutosaveName(memory)
            }
        }
    }
}

/// The look every Commander window shares: blue title bar, grey translucent chrome, same margins.
struct CommanderChrome: ViewModifier {
    let title: String
    func body(content: Content) -> some View {
        content
            .padding(EdgeInsets(top: 18, leading: 10, bottom: 8, trailing: 10))
            .background(tcGray.opacity(0.94).ignoresSafeArea())
            .background(VisualEffect().ignoresSafeArea())
            .background(WindowTransparency(title: title))
            .preferredColorScheme(.light)
    }
}

// MARK: Views

struct ContentView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 8) {
            ShortcutBar()
            HStack(spacing: 8) {
                PaneView(pane: state.left, side: .left)
                PaneView(pane: state.right, side: .right)
            }
            // messages float over the panels, so nothing in the window moves when they come and go
            .overlay(alignment: .bottom) { message.padding(.bottom, state.fontSize * 1.8 + 8) }
            .animation(.easeOut(duration: 0.2), value: state.status)
            HStack(spacing: 8) {
                fButton("F3 View") { state.lister(edit: false) }
                fButton("F4 Edit") { state.lister(edit: true) }
                fButton("F5 Copy") { state.copyOrMove(move: false) }
                fButton("F6 Move") { state.copyOrMove(move: true) }
                fButton("F7 New folder") { state.newFolder() }
                fButton("F8 Delete") { state.delete() }
                fButton("⇧F8 Delete forever") { state.deletePermanently() }
                fButton("⌘B Branch") { state.current.toggleBranch() }
                fButton("⌘F1 / ⌘F2 Drives") { state.showDrives(state.active) }
            }
        }
        .modifier(CommanderChrome(title: "Tomster Commander"))
        .frame(minWidth: 900, minHeight: 500)
        .onAppear { state.installKeyMonitor() }
        .sheet(isPresented: $state.showSetup) { SetupView(perms: state.perms).environmentObject(state) }
    }

    @ViewBuilder
    private var message: some View {
        if state.status != "Ready" {
            Text(state.status).lineLimit(2).multilineTextAlignment(.center)
                .font(tcFont(state.fontSize))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color.white))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(tcBlue.opacity(0.6), lineWidth: 1))
                .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                .padding(.horizontal, 30)
                .allowsHitTesting(false)          // clicks go through to the files underneath
                .transition(.opacity)
        }
    }

    private func fButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).lineLimit(1).minimumScaleFactor(0.8) }
            .buttonStyle(GlossButtonStyle(size: state.fontSize))
    }
}

struct PaneView: View {
    @ObservedObject var pane: Pane
    private var lf: Double { state.fontSize + pane.fontOffset }
    let side: Side
    @EnvironmentObject var state: AppState
    private var isActive: Bool { state.active == side }

    var body: some View {
        VStack(spacing: 0) {
            DriveBar(pane: pane, side: side)
            Divider().opacity(0.6)

            HStack {
                Text(pane.dir.path.replacingOccurrences(of: "/", with: "\\")).lineLimit(1).truncationMode(.head)
                if pane.branch { Text("· all files, all levels").opacity(0.75) }
                if pane.loading { Text("· loading…").opacity(0.75) }
                Spacer()
            }
            .font(tcFont(state.fontSize))
            .foregroundColor(isActive ? .white : Color(red: 0.22, green: 0.36, blue: 0.50))
            .padding(.horizontal, 10).frame(height: state.fontSize * 2)
            .background(LinearGradient(
                colors: isActive ? [Color(red: 0.38, green: 0.63, blue: 0.81), Color(red: 0.29, green: 0.53, blue: 0.72)]
                                 : [Color(red: 0.80, green: 0.88, blue: 0.94), Color(red: 0.73, green: 0.83, blue: 0.91)],
                startPoint: .top, endPoint: .bottom))

            HStack(spacing: 2) {
                Color.clear.frame(width: 18, height: 1)
                header("Name", .name, .leading)
                if pane.compact {
                    header("Ext", .ext, .leading).frame(width: state.fontSize * 3)
                    header("Size", .size, .leading).frame(width: state.fontSize * 3.4)
                    header("Modified", .date, .leading).frame(width: state.fontSize * 5.4)
                } else {
                    header("Ext", .ext, .leading).frame(width: extW(lf, state.fontSize))
                    header("Size", .size, .leading).frame(width: sizeW(lf, state.fontSize))
                    header("Modified", .date, .leading).frame(width: dateW(lf, state.fontSize))
                }
            }
            .font(tcFont(state.fontSize - 1))
            .foregroundColor(.secondary)
            .padding(.horizontal, 10).frame(height: state.fontSize * 1.6)
            Divider().opacity(0.6)

            ScrollViewReader { proxy in
                Group { if pane.compact {
                    // Two columns visible: filled top to bottom, further columns to the right. Never scrolls down.
                    GeometryReader { g in
                        let rows = max(1, Int((g.size.height - 4) / (lf * 1.42)))
                        let columns = (pane.items.count + rows - 1) / rows
                        let _ = { pane.columnRows = rows }()
                        ScrollView(.horizontal) {
                            LazyHStack(alignment: .top, spacing: 0) {
                                ForEach(0..<columns, id: \.self) { c in
                                    VStack(spacing: 0) {
                                        ForEach(Array(pane.items.enumerated())[(c * rows)..<min((c + 1) * rows, pane.items.count)], id: \.element.id) { idx, item in
                                            rowView(idx, item)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .frame(width: g.size.width / 2)
                                    .overlay(alignment: .trailing) { Rectangle().fill(Color.black.opacity(0.08)).frame(width: 1) }
                                    .id("column \(c)")
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(pane.items.enumerated()), id: \.element.id) { idx, item in rowView(idx, item) }
                        }
                        .padding(.vertical, 2)
                    }
                } }
                .background(Color.white)
                .contextMenu {
                    Button("New Folder") { state.active = side; state.newFolder() }
                    Button("Show Folder in Finder") { NSWorkspace.shared.open(Archive.realFolder(pane.dir)) }
                    Button("Copy Folder Path") { state.copyPath(pane.dir) }
                    Button("Refresh") { pane.reload() }
                    Button("Show / Hide Hidden Files  ⌘⇧.") { state.toggleHidden() }
                }
                .onChange(of: pane.selected) { _ in scrollToSelection(proxy) }
                .onChange(of: pane.generation) { _ in scrollToSelection(proxy) }
                .onChange(of: state.active) { _ in if isActive { scrollToSelection(proxy) } }   // Tab: show the cursor where it was
                .onChange(of: pane.compact) { _ in DispatchQueue.main.async { scrollToSelection(proxy) } }
            }

            if let note = pane.note {
                Text(note).font(tcFont(state.fontSize - 1)).foregroundColor(.orange).padding(4)
            }
            Divider().opacity(0.6)
            HStack {
                Text([pane.selectionText, pane.summary].compactMap { $0 }.joined(separator: "   |   "))
                Spacer()
                if side == .right && !state.fkeysOn {
                    Button("F-keys need Accessibility permission — set up…") { state.showSetup = true }
                        .buttonStyle(.plain).foregroundColor(.orange).lineLimit(1)
                }
            }
            .font(tcFont(state.fontSize - 1))
            .foregroundColor(.secondary)
            .padding(.horizontal, 10).frame(height: state.fontSize * 1.8)
        }
        .card(radius: 12, border: Color.primary.opacity(isActive ? 0.30 : 0.10), width: 1)
        .frame(maxWidth: .infinity)
        .onDrop(of: [.fileURL], delegate: PaneDrop(state: state, side: side))
    }

    /// A column header: the whole cell (full width and height) is the click target.
    private func header(_ title: String, _ key: SortKey, _ alignment: Alignment) -> some View {
        HStack(spacing: 3) {
            Text(title)
            if pane.sortKey == key {
                Image(systemName: pane.sortAscending ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .bold))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .foregroundColor(pane.sortKey == key ? .black : .secondary)
        .contentShape(Rectangle())
        .onTapGesture { state.active = side; pane.sort(by: key) }
    }

    @ViewBuilder
    private func rowMenu(idx: Int, item: FileItem) -> some View {
        if item.isParent {
            Button("New Folder") { state.active = side; state.newFolder() }
        } else {
            Button("Open") { state.select(side, idx); pane.open() }
            if AppState.vlc != nil && (AppState.playable(item) || (pane.marked.contains(item.id) && pane.items.contains { pane.marked.contains($0.id) && AppState.playable($0) })) {
                Button("Play in VLC") { state.select(side, idx); state.playInVLC() }
            }
            Button("Show in Finder") { state.reveal(item.url) }
            Button("Copy Path") { state.copyPath(item.url) }
            Button("Share…") { state.select(side, idx); state.share() }
            Divider()
            Button("Copy to Other Panel") { state.select(side, idx); state.copyOrMove(move: false) }
            Button("Move to Other Panel") { state.select(side, idx); state.copyOrMove(move: true) }
            Button("Rename…") { state.select(side, idx); state.rename() }
            Divider()
            Button("New Folder") { state.active = side; state.newFolder() }
            Divider()
            Button("Move to Trash") { state.select(side, idx); state.delete() }
            Button("Delete Permanently…") { state.select(side, idx); state.deletePermanently() }
        }
    }

    @ViewBuilder
    private func rowView(_ idx: Int, _ item: FileItem) -> some View {
        RowView(item: item, selected: idx == pane.selected, active: isActive, fontSize: lf,
                marked: pane.marked.contains(item.id), folderSize: pane.folderSizes[item.id],
                computing: pane.computing.contains(item.id), baseFont: state.fontSize, compact: pane.compact,
                editing: pane.renamingID == item.id,
                onRename: { name in pane.renamingID = nil; state.active = side; state.performRename(item, name, in: pane) },
                onCancelRename: { pane.renamingID = nil })
            .id(item.id)
            .overlay {
                if pane.dropTarget == item.id {
                    Rectangle().fill(Color.accentColor.opacity(0.22))
                        .overlay(Rectangle().stroke(Color.accentColor, lineWidth: 2)).allowsHitTesting(false)
                }
            }
            .modifier(RowDropModifier(enabled: item.isDir, delegate: RowDrop(state: state, pane: pane, side: side, item: item)))
            .onAppear { if !item.isParent && Phone.isPhone(item.url) { pane.phoneRow(item.id, visible: true) } }
            .onDisappear { if !item.isParent && Phone.isPhone(item.url) { pane.phoneRow(item.id, visible: false) } }
            .onTapGesture(count: 2) { FastTip.shared.hide(); HoverPreview.shared.hide(); state.active = side; pane.click(idx); pane.open() }
            .onTapGesture {
                FastTip.shared.hide(); HoverPreview.shared.hide()
                if state.clickShift { state.active = side; pane.shiftClick(idx); pane.lastClickID = nil; return }
                // slow second click on the already selected row: edit the name
                let slow = pane.selected == idx && state.active == side && pane.lastClickID == item.id
                    && Date().timeIntervalSince(pane.lastClickTime) > NSEvent.doubleClickInterval
                    && Date().timeIntervalSince(pane.lastClickTime) < 3
                state.active = side; pane.click(idx)
                pane.lastClickID = item.id; pane.lastClickTime = Date()
                if slow && !item.isParent && pane.renamingID == nil { pane.renamingID = item.id }
            }
            .contextMenu { rowMenu(idx: idx, item: item) }
            .onHover { inside in
                if inside { state.hoverRow = (side, item.id) }
                else if state.hoverRow?.id == item.id { state.hoverRow = nil }
            }

    }

    private func scrollToSelection(_ proxy: ScrollViewProxy) {
        guard pane.items.indices.contains(pane.selected) else { return }
        if pane.compact { proxy.scrollTo("column \(pane.selected / max(1, pane.columnRows))") }
        else { proxy.scrollTo(pane.items[pane.selected].id) }
    }
}

/// Eject symbol that lights up when the pointer is over it.
struct EjectButton: View {
    let on: Bool
    let name: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: (on || hover) ? "eject.fill" : "eject")
                .foregroundColor(hover ? Color(red: 1.0, green: 0.62, blue: 0.10) : (on ? .white : .primary))
                .opacity(hover || on ? 1 : 0.6)
                .shadow(color: hover ? Color.orange.opacity(0.9) : .clear, radius: 4)
                .scaleEffect(hover ? 1.18 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .help("Eject \(name) safely")
    }
}

struct DriveBar: View {
    @ObservedObject var pane: Pane
    let side: Side
    @EnvironmentObject var state: AppState

    var body: some View {
        let here = state.volume(for: pane)
        // free and total size always stand next to the bar: when room runs short they get shorter, then the drives scroll
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { chips(here); Spacer(minLength: 6); space() }
            HStack(spacing: 6) { chips(here, small: true); Spacer(minLength: 6); space() }              // "+" shrinks first
            HStack(spacing: 6) { chips(here, small: true); Spacer(minLength: 6); space(short: true) }
            HStack(spacing: 6) { ScrollView(.horizontal, showsIndicators: false) { chips(here, small: true) }; space(short: true) }
        }
        .font(tcFont(state.fontSize - 1))
        .padding(.horizontal, 8)
        .frame(height: state.fontSize * 2.3)
    }

    private func chips(_ here: Volume?, small: Bool = false) -> some View {
        HStack(spacing: 5) {
            ForEach(state.volumes) { v in
                let on = v.id == here?.id
                HStack(spacing: 5) {
                    Button { state.switchDrive(side, to: v) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: v.phone ? "iphone" : v.ejectable ? "externaldrive.fill" : "internaldrive.fill")
                            Text(v.name).lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                    if let writable = v.ntfsWritable {
                        PenButton(writable: writable, on: on) { state.enableWriting(v) }
                    }
                    if v.phone {
                        Button { PhoneReportWindow.shared.open() } label: { Image(systemName: "waveform.path.ecg") }
                            .buttonStyle(.plain).help("iPhone diagnostics")
                    }
                    if v.ejectable { EjectButton(on: on, name: v.name) { state.eject(v) } }
                }
                .padding(.horizontal, 9).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? tcBlue : tcBlue.opacity(0.22)))
                .foregroundColor(on ? .white : .primary)
                .fixedSize()
            }
            if !state.volumes.contains(where: \.phone) { AddPhoneButton(small: small) }   // gone once the phone is a drive
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private func space(short: Bool = false) -> some View {
        if !pane.freeText.isEmpty {
            HStack(spacing: 8) {
                Text(short ? pane.freeText.replacingOccurrences(of: " free of ", with: " of ") : pane.freeText)
                    .foregroundColor(.secondary).lineLimit(1).fixedSize()
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.10))
                    GeometryReader { g in
                        Capsule().fill(pane.usedFraction > 0.9 ? Color(red: 0.85, green: 0.30, blue: 0.25) : tcBlue)
                            .frame(width: g.size.width * CGFloat(pane.usedFraction))
                    }
                }
                .frame(width: 54, height: 6)
                .help(pane.freeText)
            }
        }
    }
}

struct RowView: View {
    let item: FileItem
    let selected: Bool
    let active: Bool
    let fontSize: Double
    let marked: Bool
    let folderSize: Int64?
    let computing: Bool
    var baseFont: Double = 12
    var compact = false
    var editing = false
    @State private var nameWidth: CGFloat = 0
    var onRename: (String) -> Void = { _ in }
    var onCancelRename: () -> Void = {}

    private var sizeText: String {
        if item.isParent { return "" }
        if item.phonePending { return "…" }
        if item.isDir {
            if let s = folderSize { return formatSize(s) }
            return computing ? "…" : "<DIR>"
        }
        return formatSize(item.size ?? 0)
    }

    private static let df: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "dd.MM.yyyy HH:mm"; return f
    }()

    @State private var hoverID = UUID()

    var body: some View {
        let hot = selected && active
        let markRed = hot ? Color(red: 1.0, green: 0.55, blue: 0.55) : Color.red
        let fg: Color = marked ? markRed : (hot ? .white : .black)
        let sec: Color = marked ? markRed : (hot ? .white : .black)
        let title = item.isDir ? "[\(item.name)]" : (compact ? item.name : item.baseName)
        let hasExtColumn = !compact && !item.isDir && !item.isParent     // a folder's name runs on into the Ext column
        HStack(spacing: 2) {
            Group {
                if item.isDir && !item.isParent {
                    FolderIcon().frame(width: fontSize * 1.25, height: fontSize)
                } else if item.isParent {
                    Image(systemName: "arrow.turn.left.up").foregroundColor(hot ? .white : .black)
                } else {
                    Image(nsImage: IconCache.icon(for: item)).resizable().frame(width: fontSize * 1.3, height: fontSize * 1.3)
                }
            }
            .frame(width: 18)
            if editing {
                RenameField(text: item.name, fontSize: fontSize, onCommit: onRename, onCancel: onCancelRename)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if hasExtColumn { Color.clear.frame(width: extW(fontSize, baseFont)) }
            } else {
                Text(title).foregroundColor(fg)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GeometryReader { g in
                        Color.clear.onAppear { nameWidth = g.size.width }
                            .onChange(of: g.size.width) { nameWidth = $0 }
                    })
                if hasExtColumn {
                    Text(item.ext).foregroundColor(sec).lineLimit(1).truncationMode(.tail)
                        .frame(width: extW(fontSize, baseFont), alignment: .leading)
                }
            }
            if !compact {
                Text(sizeText).foregroundColor(sec).frame(width: sizeW(fontSize, baseFont), alignment: .leading)
                Text(item.modified.map { Self.df.string(from: $0) } ?? "").monospacedDigit().lineLimit(1)
                    .foregroundColor(sec).frame(width: dateW(fontSize, baseFont), alignment: .leading)
            }
        }
        .font(tcFont(fontSize))
        .padding(.horizontal, 10)
        .frame(height: fontSize * 1.42)
        .background(rowBackground)
        .contentShape(Rectangle())
        .onContinuousHover { phase in                 // full name and preview, only after the mouse has moved
            switch phase {
            case .active:
                guard HoverGate.moved(), HoverGate.shownFor != hoverID else { return }
                HoverGate.shownFor = hoverID
                FastTip.shared.hide(); HoverPreview.shared.hide()
                guard !item.isParent else { return }
                if isTruncated(title) { FastTip.shared.show(item.name) }
                if !item.isDir && !Archive.isInside(item.url) { HoverPreview.shared.show(item.url) }
            case .ended:
                if HoverGate.shownFor == hoverID { HoverGate.shownFor = nil; FastTip.shared.hide(); HoverPreview.shared.hide() }
            }
        }
    }

    /// The full-name tooltip is only useful when the visible name is cut off.
    private func isTruncated(_ s: String) -> Bool {
        let font = NSFont(name: "Tahoma", size: fontSize) ?? .systemFont(ofSize: fontSize)
        return (s as NSString).size(withAttributes: [.font: font]).width > nameWidth - 1
    }

    @ViewBuilder
    private var rowBackground: some View {
        if selected && active {
            RoundedRectangle(cornerRadius: 5).fill(tcBlue).padding(.horizontal, 4)
        } else if selected {
            RoundedRectangle(cornerRadius: 5).fill(Color.gray.opacity(0.28)).padding(.horizontal, 4)
        } else {
            Color.clear
        }
    }
}


/// Inline name editor for a row: all of the name (extension included) is selected; Return renames, Esc cancels.
struct RenameField: NSViewRepresentable {
    let text: String
    let fontSize: Double
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coord { Coord(self) }

    func makeNSView(context: Context) -> NSTextField {
        let f = NSTextField(string: text)
        f.font = NSFont(name: "Tahoma", size: fontSize) ?? .systemFont(ofSize: fontSize)
        f.isBordered = true
        f.bezelStyle = .squareBezel
        f.focusRingType = .none
        f.drawsBackground = true
        f.backgroundColor = .white
        f.textColor = .black
        f.delegate = context.coordinator
        f.lineBreakMode = .byClipping
        DispatchQueue.main.async {
            f.window?.makeFirstResponder(f)
            f.currentEditor()?.selectAll(nil)
        }
        return f
    }

    func updateNSView(_ f: NSTextField, context: Context) { context.coordinator.parent = self }

    @MainActor final class Coord: NSObject, NSTextFieldDelegate {
        var parent: RenameField
        private var done = false
        init(_ p: RenameField) { parent = p }

        nonisolated func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
            MainActor.assumeIsolated {
                if sel == #selector(NSResponder.insertNewline(_:)) {
                    finish(control.stringValue); return true
                }
                if sel == #selector(NSResponder.cancelOperation(_:)) {
                    finish(nil); return true
                }
                return false
            }
        }

        nonisolated func controlTextDidEndEditing(_ n: Notification) {      // clicked elsewhere
            MainActor.assumeIsolated { if let f = n.object as? NSTextField { finish(f.stringValue) } }
        }

        private func finish(_ value: String?) {
            guard !done else { return }
            done = true
            if let value { parent.onCommit(value) } else { parent.onCancel() }
        }
    }
}


/// Files dropped on a panel (from the other panel, Finder …) are copied into its folder; with Shift held they are moved.
struct PaneDrop: DropDelegate {
    let state: AppState
    let side: Side

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.fileURL]) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: NSEvent.modifierFlags.contains(.shift) ? .move : .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        let move = NSEvent.modifierFlags.contains(.shift)
        return loadDroppedURLs(info) { urls in state.dropped(urls, onto: side, move: move) }
    }
}

/// Reads the file URLs of a drop, then calls `done` on the main actor.
func loadDroppedURLs(_ info: DropInfo, done: @escaping @MainActor ([URL]) -> Void) -> Bool {
    let providers = info.itemProviders(for: [.fileURL])
    guard !providers.isEmpty else { return false }
    let group = DispatchGroup()
    let found = Locked<[URL]>([])
    for p in providers {
        group.enter()
        p.loadItem(forTypeIdentifier: "public.file-url", options: nil) { data, _ in
            if let d = data as? Data, let u = URL(dataRepresentation: d, relativeTo: nil) { found.append(u) }
            else if let u = data as? URL { found.append(u) }
            group.leave()
        }
    }
    group.notify(queue: .main) { MainActor.assumeIsolated { done(found.value) } }
    return true
}

/// A folder row is a drop target of its own: it lights up while a drag hovers over it, and the files go into it
/// (copied, or moved with Shift held when you let go).
struct RowDrop: DropDelegate {
    let state: AppState
    let pane: Pane
    let side: Side
    let item: FileItem

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.fileURL]) }
    func dropEntered(info: DropInfo) { MainActor.assumeIsolated { pane.dropTarget = item.id } }
    func dropExited(info: DropInfo) { MainActor.assumeIsolated { if pane.dropTarget == item.id { pane.dropTarget = nil } } }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: NSEvent.modifierFlags.contains(.shift) ? .move : .copy)
    }
    func performDrop(info: DropInfo) -> Bool {
        let move = NSEvent.modifierFlags.contains(.shift)
        MainActor.assumeIsolated { pane.dropTarget = nil }
        let folder = item.url
        return loadDroppedURLs(info) { urls in state.dropped(urls, onto: side, move: move, into: folder) }
    }
}

struct RowDropModifier: ViewModifier {
    let enabled: Bool
    let delegate: RowDrop
    @ViewBuilder func body(content: Content) -> some View {
        if enabled { content.onDrop(of: [.fileURL], delegate: delegate) } else { content }
    }
}

final class Locked<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var v: T
    init(_ v: T) { self.v = v }
    var value: T { lock.lock(); defer { lock.unlock() }; return v }
}
extension Locked where T == [URL] {
    func append(_ u: URL) { lock.lock(); v.append(u); lock.unlock() }
}
