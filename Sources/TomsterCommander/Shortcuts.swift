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
    @AppStorage("showHidden") private var showHidden = false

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
                Button { state.toggleHidden() } label: {
                    roundIcon(on: showHidden) { Image(systemName: showHidden ? "eye" : "eye.slash").font(.system(size: state.fontSize - 1, weight: .semibold)) }
                }.buttonStyle(.plain).help(showHidden ? "Hide hidden files and folders  ⌘⇧." : "Show hidden files and folders  ⌘⇧.")
            }
            sep
            HStack(spacing: 4) {
                Button { AnalyzerWindow.shared.open() } label: {
                    roundIcon { Image(systemName: "square.grid.2x2.fill").font(.system(size: state.fontSize - 1, weight: .semibold)) }
                }.buttonStyle(.plain).help("Disk analyzer — what takes the space")
                Button { TravelWindow.shared.choose() } label: {
                    roundIcon { Image(systemName: "globe").font(.system(size: state.fontSize, weight: .semibold)) }
                }.buttonStyle(.plain).help("Travel map — draw the journeys in a folder of photos")
                Button { SpireWindow.shared.open() } label: {
                    roundIcon { NutmegIcon().frame(width: state.fontSize * 1.3, height: state.fontSize * 1.3) }
                }.buttonStyle(.plain).help("Nutmeg")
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

    private func roundIcon<C: View>(on: Bool = false, @ViewBuilder _ content: () -> C) -> some View {
        content()
            .foregroundColor(on ? .white : tcBlue)
            .frame(width: state.fontSize * 2.1, height: state.fontSize * 2.1)
            .background(Circle().fill(on ? tcBlue : Color.white.opacity(0.65)))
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
