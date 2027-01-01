import SwiftUI

struct QueuePopoverView: View {
    @Bindable var appState: AppState

    private var jobs: [FileOperationJob] {
        appState.visibleOperationJobs
    }

    private var hasFinished: Bool {
        jobs.contains { $0.status.isFinished }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Kolejka operacji w tle")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if hasFinished {
                    Button("Wyczyść ukończone") {
                        appState.clearFinishedOperations()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Divider()

            if jobs.isEmpty {
                Text("Brak operacji w kolejce")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 8) {
                        ForEach(jobs) { job in
                            jobCard(job)
                        }
                    }
                    .padding(10)
                }
                .frame(maxHeight: 330)
            }
        }
        .frame(width: 340)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func jobCard(_ job: FileOperationJob) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(job.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                statusLabel(for: job)
            }

            ProgressView(value: job.progress)
                .tint(tintColor(for: job.status))

            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1.5) {
                    if let toName = job.toName {
                        Text("\(job.fromName) → \(toName)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if job.status == .running {
                        let bytesText = job.bytesTotal > 0
                            ? "\(FileFormatters.formatSize(job.bytesCompleted, isDirectory: false, isParentLink: false)) / \(FileFormatters.formatSize(job.bytesTotal, isDirectory: false, isParentLink: false))"
                            : "\(job.itemsCompleted) / \(job.itemsTotal) elem."
                        let speedText = FileOperationHelpers.formatSpeed(job.bytesPerSecond)
                        let detail = speedText.isEmpty ? bytesText : "\(bytesText) · \(speedText)"
                        Text(detail)
                            .font(.system(size: 10.5, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    } else if case .failed(let message) = job.status {
                        Text(message)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.red)
                            .lineLimit(2)
                    }
                }

                Spacer()

                if job.status.isActive {
                    Button("Anuluj") {
                        appState.cancelOperation(id: job.id)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func statusLabel(for job: FileOperationJob) -> some View {
        switch job.status {
        case .queued:
            Text("W kolejce")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
        case .running:
            Text("\(job.percentInt)%")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Color.accentColor)
        case .completed:
            Text("Ukończono")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.green)
        case .cancelled:
            Text("Anulowano")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.orange)
        case .failed:
            Text("Błąd")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.red)
        }
    }

    private func tintColor(for status: FileOperationStatus) -> Color {
        switch status {
        case .completed: return .green
        case .cancelled: return .orange
        case .failed: return .red
        case .queued, .running: return .accentColor
        }
    }
}
