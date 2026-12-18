import SwiftUI

/// Button in the top bar: live progress ring, opens the queue list.
struct QueueButton: View {
    @ObservedObject var queue: JobQueue
    @EnvironmentObject var state: AppState

    var body: some View {
        let n = queue.activeJobs.count
        Button { state.pinQueue(); state.showQueue.toggle() } label: {
            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    Circle().fill(n > 0 ? tcBlue.opacity(0.14) : Color.white.opacity(0.65))
                    if n == 0 { Circle().strokeBorder(tcBlue.opacity(0.28), lineWidth: 1) }     // one line only, ever
                    if n > 0 {                                  // the ring sits on the edge, so the circle keeps its full size
                        Circle().strokeBorder(tcBlue.opacity(0.28), lineWidth: 2)
                        Circle().trim(from: 0, to: CGFloat(max(0.03, queue.overallFraction)))
                            .stroke(tcBlue, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90)).padding(1)
                    }
                    Image(systemName: queue.paused && n > 0 ? "pause.fill" : "arrow.up.arrow.down")
                        .font(.system(size: state.fontSize - 1, weight: .semibold)).foregroundColor(tcBlue)
                }
                .frame(width: state.fontSize * 2.1, height: state.fontSize * 2.1)
                if n > 0 {
                    Text("\(Int((queue.overallFraction * 100).rounded()))%")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundColor(Color(red: 0.12, green: 0.55, blue: 0.25))
                        .padding(.horizontal, 3)
                        .background(Capsule().fill(Color.white.opacity(0.92)))
                        .offset(x: 6, y: 4)
                }
            }
        }
        .buttonStyle(.plain)
        .help("Copy, move and delete jobs")
        .popover(isPresented: $state.showQueue, arrowEdge: .bottom) {
            QueueView(queue: queue)
                .onHover { inside in
                    guard state.queuePoppedUp else { return }
                    inside ? state.keepQueueOpen() : state.closeQueueSoon()
                }
        }
    }
}

struct QueueView: View {
    @ObservedObject var queue: JobQueue

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Queue").font(tcFont(15, bold: true))
                Spacer()
                if queue.hasActive {
                    Button(queue.paused ? "Resume" : "Pause") { queue.togglePause() }
                }
                Button("Clear finished") { queue.clearFinished() }.disabled(!queue.hasFinished)
            }
            .padding(12)
            Divider()
            if queue.jobs.isEmpty {
                Text("Nothing is running.\nCopies, moves and deletes show up here, one after another.")
                    .font(tcFont(12)).foregroundColor(.secondary).multilineTextAlignment(.center).padding(34)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(queue.sortedJobs) { job in
                            JobRow(job: job, queue: queue)
                            Divider()
                        }
                    }
                }
                .frame(minHeight: 260, maxHeight: 680)
            }
        }
        .frame(width: 520)
    }
}

struct JobRow: View {
    @ObservedObject var job: Job
    let queue: JobQueue
    @State private var expanded = true

    private var tint: Color {
        switch job.state {
        case .failed: return Color(red: 0.85, green: 0.25, blue: 0.22)
        case .done: return Color(red: 0.18, green: 0.62, blue: 0.30)
        case .cancelled: return .gray
        default: return tcBlue
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: job.state == .done ? "checkmark.circle.fill" : (job.state == .failed ? "exclamationmark.triangle.fill" : job.kind.icon))
                .font(.system(size: 16)).foregroundColor(tint).frame(width: 22)
            VStack(alignment: .leading, spacing: 4) {
                Text(job.title).font(tcFont(12, bold: true)).lineLimit(1).truncationMode(.middle)
                if job.state == .running || job.state == .scanning || job.state == .queued {
                    ProgressView(value: job.state == .queued ? 0 : job.fraction).progressViewStyle(.linear).tint(tcBlue)
                    if !job.current.isEmpty && job.state == .running {
                        Text(job.current).font(tcFont(11)).foregroundColor(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
                Text(detail).font(tcFont(11)).foregroundColor(job.state == .failed ? tint : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if job.items.count > 1 {
                    Button { expanded.toggle() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .bold))
                            Text("\(job.items.count) items").font(tcFont(11))
                        }.foregroundColor(tcBlue)
                    }.buttonStyle(.plain)
                    if expanded { subItems }
                }
            }
            Spacer(minLength: 0)
            if job.state.isActive {
                Button { queue.cancel(job) } label: { Image(systemName: "xmark.circle.fill").foregroundColor(.secondary) }
                    .buttonStyle(.plain).help("Cancel")
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
    }

    private var subItems: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(job.items.enumerated()), id: \.offset) { i, it in
                    subRow(i, it)
                }
            }
        }
        .frame(maxHeight: min(CGFloat(job.items.count) * 34, 340))
    }

    @ViewBuilder private func subRow(_ i: Int, _ it: JobItem) -> some View {
        let p = job.itemProgress.indices.contains(i) ? job.itemProgress[i] : ItemProgress()
        let running = !p.done && i == job.curItem && job.state == .running
        let failed = job.state == .failed && i == job.curItem && !p.done
        let frac: Double = p.done ? 1 : (p.total > 0 ? min(1, Double(p.bytes) / Double(p.total))
                           : (p.filesTotal > 0 ? min(1, Double(p.files) / Double(p.filesTotal)) : 0))
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: p.done ? "checkmark.circle.fill" : failed ? "xmark.circle.fill" : running ? "arrow.right.circle.fill" : "circle")
                    .font(.system(size: 10))
                    .foregroundColor(p.done ? Color(red: 0.18, green: 0.62, blue: 0.30) : failed ? .red : running ? tcBlue : .gray.opacity(0.6))
                Text(it.src.lastPathComponent).font(tcFont(11)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                Text(p.done ? (p.total > 0 ? formatSize(p.total) : "done") : running ? "\(Int(frac * 100))%" : "waiting")
                    .font(tcFont(10)).foregroundColor(.secondary)
            }
            if running {
                ProgressView(value: frac).progressViewStyle(.linear).tint(tcBlue).controlSize(.small)
                if p.filesTotal > 1 {
                    HStack(spacing: 6) {
                        Text(job.current).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 4)
                        Text("file \(min(p.files + 1, p.filesTotal)) of \(p.filesTotal)")
                        if job.fileTotal > 0 { Text("· \(Int(Double(job.fileDone) / Double(job.fileTotal) * 100))%") }
                    }
                    .font(tcFont(10)).foregroundColor(.secondary)
                } else if job.fileTotal > 0 {
                    Text("\(formatSize(job.fileDone)) of \(formatSize(job.fileTotal))").font(tcFont(10)).foregroundColor(.secondary)
                }
            }
        }
        .padding(.leading, 4)
    }

    private var detail: String {
        switch job.state {
        case .queued: return "Waiting in the queue"
        case .scanning: return "Preparing…"
        case .running:
            var parts: [String] = []
            if queue.paused && !job.kind.deletes { parts.append("Paused") }
            if job.bytesTotal > 0 { parts.append("\(formatSize(job.bytesDone)) of \(formatSize(job.bytesTotal))") }
            if job.filesTotal > 1 { parts.append("\(job.filesDone) of \(job.filesTotal) files") }
            if job.speed > 1, !queue.paused {
                parts.append("\(formatSize(Int64(job.speed)))/s")
                let left = Double(job.bytesTotal - job.bytesDone) / job.speed
                if job.bytesTotal > 0, left.isFinite, left > 1 { parts.append(eta(left)) }
            }
            return parts.joined(separator: " · ")
        case .done:
            var s = "Finished"
            if let a = job.started, let b = job.finished { s += " in \(duration(b.timeIntervalSince(a)))" }
            if job.bytesDone > 0 { s += " · \(formatSize(job.bytesDone))" }
            return s
        case .failed: return job.error ?? "Failed"
        case .cancelled: return "Cancelled"
        }
    }

    private func eta(_ s: Double) -> String { "about \(duration(s)) left" }

    private func duration(_ s: Double) -> String {
        if s < 60 { return "\(Int(s.rounded())) s" }
        if s < 3600 { return "\(Int((s / 60).rounded())) min" }
        return String(format: "%.1f h", s / 3600)
    }
}
