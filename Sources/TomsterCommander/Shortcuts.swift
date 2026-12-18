import AppKit
import SwiftUI

struct Shortcut: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var path: String
    var icon: String
}

struct ShortcutDraft: Identifiable {
    var shortcut: Shortcut
    var isNew: Bool
    var id: UUID { shortcut.id }
}

enum ShortcutStore {
    static func load() -> [Shortcut] {
        if let data = UserDefaults.standard.data(forKey: "shortcuts"),
           let list = try? JSONDecoder().decode([Shortcut].self, from: data) { return list }
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            Shortcut(name: "Home", path: home.path, icon: "house.fill"),
            Shortcut(name: "Desktop", path: home.appendingPathComponent("Desktop").path, icon: "display"),
            Shortcut(name: "Documents", path: home.appendingPathComponent("Documents").path, icon: "doc.text.fill"),
            Shortcut(name: "Downloads", path: home.appendingPathComponent("Downloads").path, icon: "arrow.down.circle.fill"),
            Shortcut(name: "Applications", path: "/Applications", icon: "square.grid.2x2.fill"),
        ]
    }

    static func save(_ list: [Shortcut]) {
        if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: "shortcuts") }
    }
}

/// Row of folder shortcuts above the panes; click one and the active pane jumps there.
struct ShortcutBar: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        HStack(spacing: 8) {
            chips
            Button { state.refresh() } label: { roundIcon { Image(systemName: "arrow.clockwise").font(.system(size: state.fontSize - 1, weight: .semibold)) } }
                .buttonStyle(.plain).help("Refresh  ⌘R")
            sep
            HStack(spacing: 4) {                                   // selecting in the active panel
                Button { state.openFind() } label: {
                    roundIcon { Image(systemName: "magnifyingglass").font(.system(size: state.fontSize - 1, weight: .semibold)) }
                }.buttonStyle(.plain).help("Find files  ⌘F / ⌥F7")
                action("checkmark.square.fill", "Select all  ⌘A") { state.current.markAll() }
                action("square.dashed", "Deselect all  Esc") { state.current.clearMarks() }
                action("asterisk", "Select special — mark by a mask such as *.jpg") { state.selectSpecial() }
            }
            sep
            HStack(spacing: 4) {                                   // look of the active pane's list
                Button { state.cycleFont() } label: {
                    roundIcon {
                        HStack(spacing: 0) {
                            Text("A").font(.system(size: 9, weight: .semibold))
                            Text("A").font(.system(size: 13, weight: .semibold))
                        }
                    }
                }.buttonStyle(.plain).help("List font of the active panel: 5 sizes")
                Button { state.current.compact.toggle() } label: { roundIcon { TwoColumnsIcon() } }
                    .buttonStyle(.plain).help("Active panel: names only, two columns")
            }
            sep
            HStack(spacing: 4) {
                Button { AnalyzerWindow.shared.open() } label: {
                    roundIcon { Image(systemName: "square.grid.2x2.fill").font(.system(size: state.fontSize - 1, weight: .semibold)) }
                }.buttonStyle(.plain).help("Disk analyzer — what takes the space")
                Button { TravelWindow.shared.choose() } label: {
                    GlobeIcon().frame(width: state.fontSize * 2.1, height: state.fontSize * 2.1)
                }.buttonStyle(.plain).help("Travel map — draw the journeys in a folder of photos")
            }
            sep
            HStack(spacing: 4) {
                LogButton()
                QueueButton(queue: state.queue)
            }
        }
        .frame(height: state.fontSize * 2.6)
        .sheet(item: $state.editing) { d in ShortcutEditor(draft: d).environmentObject(state) }
    }

    private func action(_ symbol: String, _ tip: String, run: @escaping () -> Void) -> some View {
        Button(action: run) { roundIcon { Image(systemName: symbol).font(.system(size: state.fontSize - 1, weight: .semibold)) } }
            .buttonStyle(.plain).help(tip)
    }

    private var sep: some View {
        Rectangle().fill(Color.black.opacity(0.14)).frame(width: 1, height: state.fontSize * 1.5).padding(.horizontal, 8)
    }

    private func roundIcon<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        content()
            .foregroundColor(tcBlue)
            .frame(width: state.fontSize * 2.1, height: state.fontSize * 2.1)
            .background(Circle().fill(Color.white.opacity(0.65)))
            .overlay(Circle().strokeBorder(tcBlue.opacity(0.28), lineWidth: 1))
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(state.shortcuts) { s in ShortcutChip(shortcut: s) }
                Button { state.addShortcut() } label: {
                    Image(systemName: "plus")
                        .font(.system(size: state.fontSize - 1, weight: .semibold))
                        .foregroundColor(tcBlue)
                        .frame(width: state.fontSize * 2.1, height: state.fontSize * 2.1)
                        .background(Circle().strokeBorder(tcBlue.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                }
                .buttonStyle(.plain)
                .help("Add a shortcut to a folder")
            }
            .padding(.vertical, 2)
        }
    }
}

struct ShortcutChip: View {
    let shortcut: Shortcut
    @EnvironmentObject var state: AppState
    @State private var hover = false

    var body: some View {
        Button { state.go(shortcut) } label: {
            HStack(spacing: 6) {
                Image(systemName: shortcut.icon).foregroundColor(tcBlue)
                Text(shortcut.name).foregroundColor(Color(white: 0.15))
            }
            .font(tcFont(state.fontSize))
            .padding(.horizontal, 11).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8)
                .fill(hover ? tcBlue.opacity(0.16) : Color.white.opacity(0.65)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(tcBlue.opacity(hover ? 0.5 : 0.22), lineWidth: 1))
            .scaleEffect(hover ? 1.02 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .help(shortcut.path)
        .contextMenu {
            Button("Edit…") { state.editing = ShortcutDraft(shortcut: shortcut, isNew: false) }
            Button("Remove") { state.shortcuts.removeAll { $0.id == shortcut.id } }
        }
    }
}

struct ShortcutEditor: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State var draft: ShortcutDraft

    static let icons = ["house.fill", "star.fill", "folder.fill", "bolt.fill", "heart.fill", "bookmark.fill",
                        "briefcase.fill", "photo.fill", "music.note", "film.fill", "doc.text.fill", "tray.full.fill",
                        "externaldrive.fill", "cloud.fill", "gamecontroller.fill", "hammer.fill", "flame.fill", "leaf.fill"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(draft.isNew ? "New shortcut" : "Edit shortcut").font(tcFont(16, bold: true))

            VStack(alignment: .leading, spacing: 4) {
                Text("Name").font(tcFont(11)).foregroundColor(.secondary)
                TextField("Name", text: $draft.shortcut.name).textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Folder").font(tcFont(11)).foregroundColor(.secondary)
                HStack {
                    Image(systemName: "folder.fill").foregroundColor(tcBlue)
                    Text(draft.shortcut.path.isEmpty ? "No folder chosen" : draft.shortcut.path.replacingOccurrences(of: "/", with: "\\"))
                        .font(tcFont(12)).lineLimit(1).truncationMode(.head)
                    Spacer()
                    Button("Choose…") { choose() }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Icon").font(tcFont(11)).foregroundColor(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 8), count: 6), spacing: 8) {
                    ForEach(Self.icons, id: \.self) { ic in
                        let on = draft.shortcut.icon == ic
                        Button { draft.shortcut.icon = ic } label: {
                            Image(systemName: ic).font(.system(size: 17))
                                .frame(width: 44, height: 36)
                                .background(RoundedRectangle(cornerRadius: 8).fill(on ? tcBlue : Color.black.opacity(0.06)))
                                .foregroundColor(on ? .white : Color(white: 0.2))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack {
                if !draft.isNew {
                    Button("Remove") {
                        state.shortcuts.removeAll { $0.id == draft.shortcut.id }
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.shortcut.name.trimmingCharacters(in: .whitespaces).isEmpty || draft.shortcut.path.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 400)
    }

    private func choose() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = false
        p.prompt = "Choose"
        if !draft.shortcut.path.isEmpty { p.directoryURL = URL(fileURLWithPath: draft.shortcut.path) }
        guard p.runModal() == .OK, let url = p.url else { return }
        let oldName = URL(fileURLWithPath: draft.shortcut.path).lastPathComponent
        if draft.shortcut.name.isEmpty || draft.shortcut.name == oldName { draft.shortcut.name = url.lastPathComponent }
        draft.shortcut.path = url.path
    }

    private func save() {
        var s = draft.shortcut
        s.name = s.name.trimmingCharacters(in: .whitespaces)
        if let i = state.shortcuts.firstIndex(where: { $0.id == s.id }) { state.shortcuts[i] = s } else { state.shortcuts.append(s) }
        dismiss()
    }
}


/// Two columns of text lines.
struct TwoColumnsIcon: View {
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(spacing: 2.2) {
                    ForEach(0..<4, id: \.self) { _ in Capsule().frame(width: 5.5, height: 1.8) }
                }
            }
        }
    }
}

/// The travel map's button: a little blue planet with a flight looping round it.
struct GlobeIcon: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, r = w * 0.40, c = CGPoint(x: w / 2, y: size.height / 2)
            let sphere = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            ctx.fill(sphere, with: .radialGradient(
                Gradient(colors: [Color(red: 0.55, green: 0.80, blue: 0.96), Color(red: 0.16, green: 0.42, blue: 0.70)]),
                center: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.4), startRadius: 0, endRadius: r * 1.7))
            var land = ctx
            land.clip(to: sphere)
            func blob(_ points: [(Double, Double)]) {
                var p = Path()
                p.addLines(points.map { CGPoint(x: c.x + $0.0 * r, y: c.y + $0.1 * r) })
                p.closeSubpath()
                land.fill(p, with: .color(Color(red: 0.45, green: 0.74, blue: 0.36)))
            }
            blob([(-0.95, -0.35), (-0.5, -0.75), (-0.05, -0.62), (-0.2, -0.28), (-0.45, -0.2), (-0.42, 0.05), (-0.75, -0.02)])
            blob([(-0.35, 0.18), (-0.05, 0.22), (0.05, 0.45), (-0.18, 0.85), (-0.3, 0.55)])
            blob([(0.25, -0.7), (0.72, -0.62), (0.98, -0.2), (0.62, -0.18), (0.5, -0.38), (0.2, -0.4)])
            blob([(0.3, -0.05), (0.68, 0.0), (0.78, 0.3), (0.52, 0.66), (0.36, 0.3)])
            var meridian = Path(ellipseIn: CGRect(x: c.x - r * 0.45, y: c.y - r, width: r * 0.9, height: 2 * r))
            meridian.move(to: CGPoint(x: c.x - r, y: c.y)); meridian.addLine(to: CGPoint(x: c.x + r, y: c.y))
            land.stroke(meridian, with: .color(.white.opacity(0.35)), lineWidth: 0.7)
            ctx.stroke(sphere, with: .color(Color(red: 0.12, green: 0.32, blue: 0.55)), lineWidth: 0.8)
            // the flight path, with the traveller on it
            var flight = Path()
            flight.addArc(center: .zero, radius: 1, startAngle: .degrees(-15), endAngle: .degrees(215), clockwise: false)
            let tilt = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: -0.45).scaledBy(x: w * 0.49, y: w * 0.19)
            ctx.stroke(flight.applying(tilt), with: .color(Color(red: 0.93, green: 0.42, blue: 0.18)), lineWidth: 1.4)
            let dot = CGPoint(x: cos(215 * Double.pi / 180), y: sin(215 * Double.pi / 180)).applying(tilt)
            ctx.fill(Path(ellipseIn: CGRect(x: dot.x - 2.3, y: dot.y - 2.3, width: 4.6, height: 4.6)),
                     with: .color(Color(red: 0.93, green: 0.42, blue: 0.18)))
        }
    }
}
