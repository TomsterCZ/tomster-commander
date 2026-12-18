import SwiftUI

struct LogEntry: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var action: String      // Copy, Move, Delete, Rename, New folder
    var what: String
    var from: String
    var to: String
    var result: String      // ok, failed, cancelled
    var detail: String
    var bytes: Int64
    var paths: [String]? = nil   // every item: full source → full destination
}

@MainActor
final class ActionLog: ObservableObject {
    @Published var entries: [LogEntry] = []     // newest first
    private let url: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TomsterCommander", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d.appendingPathComponent("actions.json")
    }()

    init() {
        if let data = try? Data(contentsOf: url),
           let e = try? JSONDecoder().decode([LogEntry].self, from: data) { entries = e }
    }

    func add(_ e: LogEntry) {
        entries.insert(e, at: 0)
        if entries.count > 1000 { entries.removeLast(entries.count - 1000) }
        if let data = try? JSONEncoder().encode(entries) { try? data.write(to: url, options: .atomic) }
    }

    func clear() {
        entries = []
        try? FileManager.default.removeItem(at: url)
    }

    func add(job: Job) {
        let res: String
        switch job.state { case .done: res = "ok"; case .failed: res = "failed"; default: res = "cancelled" }
        let dir = job.items.first?.src.deletingLastPathComponent().path ?? ""
        var detail = "\(job.filesDone) of \(job.filesTotal) files"
        if let e = job.error { detail += " — \(e)" }
        if let s = job.started, let f = job.finished { detail += String(format: " · %.0f s", f.timeIntervalSince(s)) }
        add(LogEntry(date: Date(), action: job.kind.verb, what: job.title.components(separatedBy: " → ").first.map {
            String($0.dropFirst(job.kind.verb.count + 1)) } ?? job.title,
                     from: dir, to: job.destDir?.path ?? (job.kind == .trash ? "Trash" : job.kind == .erase ? "Deleted permanently" : ""),
                     result: res, detail: detail, bytes: job.bytesDone,
                     paths: job.items.prefix(1000).map { it in it.dst.map { d in "\(it.src.path)  →  \(d.path)" } ?? it.src.path }))
    }
}

struct LogButton: View {
    @EnvironmentObject var state: AppState
    var body: some View {
        Button { state.showLog.toggle() } label: {
            Image(systemName: "list.bullet.rectangle")
                .font(.system(size: state.fontSize - 1, weight: .semibold))
                .foregroundColor(tcBlue)
                .frame(width: state.fontSize * 2.1, height: state.fontSize * 2.1)
                .background(Circle().fill(Color.white.opacity(0.65)))
                .overlay(Circle().strokeBorder(tcBlue.opacity(0.28), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help("Action log")
        .popover(isPresented: $state.showLog, arrowEdge: .bottom) { LogView(log: state.log, queue: state.queue) }
    }
}

struct LiveLogRow: View {
    @ObservedObject var job: Job
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "circle.dotted").font(.system(size: 8)).frame(width: 12)
            Text(job.state == .queued ? "waiting" : "running").frame(width: 100, alignment: .leading)
            HStack(spacing: 4) { Circle().fill(tcBlue).frame(width: 6, height: 6); Text(job.kind.verb) }
                .frame(width: 70, alignment: .leading)
            Text(job.title.components(separatedBy: " → ").first.map { String($0.dropFirst(job.kind.verb.count + 1)) } ?? job.title)
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
            Text("\(Int(job.fraction * 100))% · \(job.filesDone)/\(job.filesTotal)")
                .frame(width: 220, alignment: .leading)
            Text(job.bytesDone > 0 ? formatSize(job.bytesDone) : "").frame(width: 70, alignment: .trailing)
        }
        .font(tcFont(12)).foregroundColor(tcBlue)
        .padding(.horizontal, 12).padding(.vertical, 5)
    }
}

struct LogView: View {
    @ObservedObject var log: ActionLog
    @ObservedObject var queue: JobQueue
    @State private var open: UUID?
    private static let fmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "dd.MM. HH:mm:ss"; return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Action log").font(tcFont(15, bold: true))
                Spacer()
                Button("Clear log") { log.clear() }.disabled(log.entries.isEmpty)
            }.padding(12)
            Divider()
            HStack(spacing: 8) {
                Text("").frame(width: 12)
                Text("Time").frame(width: 100, alignment: .leading)
                Text("Action").frame(width: 70, alignment: .leading)
                Text("What").frame(maxWidth: .infinity, alignment: .leading)
                Text("From").frame(width: 230, alignment: .leading)
                Text("To").frame(width: 230, alignment: .leading)
                Text("Size").frame(width: 70, alignment: .trailing)
            }
            .font(tcFont(11, bold: true)).foregroundColor(.secondary)
            .padding(.horizontal, 12).padding(.vertical, 5)
            Divider()
            if log.entries.isEmpty && !queue.hasActive {
                Text("No actions yet.").font(tcFont(12)).foregroundColor(.secondary).padding(34)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(queue.activeJobs) { j in LiveLogRow(job: j); Divider() }
                        ForEach(log.entries) { e in
                            row(e)
                            Divider()
                        }
                    }
                }
                .frame(minHeight: 300, maxHeight: 640)
            }
        }
        .frame(width: 1180)
    }

    private func color(_ r: String) -> Color {
        r == "ok" ? Color(red: 0.18, green: 0.62, blue: 0.30) : r == "failed" ? Color(red: 0.85, green: 0.25, blue: 0.22) : .gray
    }

    @ViewBuilder private func row(_ e: LogEntry) -> some View {
        let isOpen = open == e.id
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: isOpen ? "chevron.down" : "chevron.right").font(.system(size: 8)).frame(width: 12)
                Text(Self.fmt.string(from: e.date)).monospacedDigit().frame(width: 100, alignment: .leading)
                HStack(spacing: 4) {
                    Circle().fill(color(e.result)).frame(width: 6, height: 6)
                    Text(e.action)
                }.frame(width: 70, alignment: .leading)
                Text(e.what).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                Text(e.from).lineLimit(1).truncationMode(.middle).frame(width: 230, alignment: .leading).help(e.from)
                Text(e.to).lineLimit(1).truncationMode(.middle).frame(width: 230, alignment: .leading).help(e.to)
                Text(e.bytes > 0 ? formatSize(e.bytes) : "").frame(width: 70, alignment: .trailing)
            }
            if isOpen {
                VStack(alignment: .leading, spacing: 2) {
                    if !e.from.isEmpty { Text("From: \(e.from)") }
                    if !e.to.isEmpty { Text("To: \(e.to)") }
                    if let p = e.paths, !p.isEmpty {
                        Text("Items (\(p.count)):").foregroundColor(.secondary)
                        ForEach(Array(p.enumerated()), id: \.offset) { _, line in Text(line).fixedSize(horizontal: false, vertical: true) }
                    }
                    Text("Result: \(e.result) · \(e.detail)").foregroundColor(color(e.result))
                }
                .font(tcFont(11)).textSelection(.enabled).padding(.leading, 20)
            }
        }
        .font(tcFont(12))
        .padding(.horizontal, 12).padding(.vertical, 5)
        .contentShape(Rectangle())
        .onTapGesture { open = isOpen ? nil : e.id }
    }
}
