import SwiftUI

struct WatchTodosTab: View {
    @EnvironmentObject private var receiver: WatchReceiver
    let snapshot: WatchSnapshot
    let now: Date
    @State private var showsCompleted = false

    private var ambientTint: Color {
        let summary = snapshot.urgentDeadlineSummary(at: now)
        if summary.overdue > 0 { return .red }
        if summary.urgent > 0 { return .orange }
        return snapshot.deadlineBuckets(at: now).isEmpty ? .teal : .orange
    }

    var body: some View {
        let buckets = snapshot.deadlineBuckets(at: now)
        let completed = snapshot.completedDeadlines()
        let totalPending = buckets.reduce(0) { $0 + $1.items.count }
        let summary = snapshot.urgentDeadlineSummary(at: now)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if totalPending > 0 {
                        summaryBar(total: totalPending, overdue: summary.overdue, urgent: summary.urgent)
                    }

                    if buckets.isEmpty {
                        WatchEmptyStateCard(
                            icon: "checkmark.seal.fill",
                            tint: .teal,
                            title: "暂无待办",
                            subtitle: completed.isEmpty
                                ? "在 iPhone 上添加作业或同步学习通任务后显示。"
                                : "未完成事项已全部清空，干得漂亮。"
                        )
                    } else {
                        ForEach(buckets, id: \.urgency) { bucket in
                            WatchSectionHeader(
                                title: bucket.urgency.title,
                                systemImage: bucket.urgency.systemImage,
                                tint: bucket.urgency.tint,
                                trailing: "\(bucket.items.count)"
                            )

                            ForEach(bucket.items) { item in
                                WatchTodoRowCard(
                                    entry: item,
                                    urgency: bucket.urgency,
                                    now: now,
                                    onToggle: {
                                        receiver.setScheduleCompleted(id: item.id, isCompleted: !item.isCompleted)
                                    }
                                )
                            }
                        }
                    }

                    if !completed.isEmpty {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showsCompleted.toggle()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("已完成")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text("\(completed.count)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                                Spacer(minLength: 4)
                                Image(systemName: showsCompleted ? "chevron.up" : "chevron.down")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .watchCard(cornerRadius: 14, emphasis: 0.08)
                        }
                        .buttonStyle(.plain)

                        if showsCompleted {
                            ForEach(completed.prefix(10)) { item in
                                WatchTodoRowCard(
                                    entry: item,
                                    urgency: .later,
                                    now: now,
                                    onToggle: {
                                        receiver.setScheduleCompleted(id: item.id, isCompleted: !item.isCompleted)
                                    }
                                )
                                .opacity(0.68)
                            }
                        }
                    }

                    WatchSyncFooter(
                        title: "待办更新",
                        date: snapshot.scheduleUpdatedAt ?? snapshot.generatedAt,
                        pendingSync: receiver.hasPendingTodoSync
                    )
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
            }
            .navigationTitle("待办")
            .toolbarTitleDisplayMode(.inline)
            .watchAmbientBackground(ambientTint)
            .navigationDestination(for: WatchSnapshot.ScheduleEntry.self) { entry in
                WatchScheduleDetailView(entry: entry, now: now)
            }
        }
    }

    private func summaryBar(total: Int, overdue: Int, urgent: Int) -> some View {
        HStack(spacing: 6) {
            WatchStatusPill(text: "\(total) 项未完", tint: .orange)
            if overdue > 0 {
                WatchStatusPill(text: "逾期 \(overdue)", tint: .red)
            } else if urgent > 0 {
                WatchStatusPill(text: "临近 \(urgent)", tint: .orange)
            }
            Spacer(minLength: 0)
            if receiver.hasPendingTodoSync {
                WatchStatusPill(text: "待同步", tint: .cyan)
            }
        }
        .padding(.horizontal, 4)
    }
}

private struct WatchTodoRowCard: View {
    let entry: WatchSnapshot.ScheduleEntry
    let urgency: WatchSnapshot.DeadlineUrgency
    let now: Date
    let onToggle: () -> Void

    var body: some View {
        let tint = entry.isCompleted ? .secondary : (urgency == .overdue ? .red : entry.kind.tint)
        let meta = [entry.typeLabel, entry.displayCourseName]
            .compactMap { $0 }
            .joined(separator: " · ")

        HStack(alignment: .center, spacing: 4) {
            WatchTodoCheckButton(isCompleted: entry.isCompleted, tint: tint, onToggle: onToggle)
                .padding(.leading, -4)

            NavigationLink(value: entry) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.title)
                        .font(.subheadline.weight(.semibold))
                        .strikethrough(entry.isCompleted)
                        .foregroundStyle(entry.isCompleted ? .secondary : .primary)
                        .lineLimit(2)

                    if !meta.isEmpty {
                        Text(meta)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    if !entry.isCompleted {
                        if let deadline = entry.deadline {
                            Text(WatchSnapshot.deadlineRelativeText(deadline, relativeTo: now))
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(urgency == .overdue ? .red : tint)
                        } else if let taskLabel = entry.remainingTaskLabel {
                            Text(taskLabel)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.teal)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .watchCard(tint: entry.isCompleted ? nil : tint, cornerRadius: 14, emphasis: urgency == .overdue ? 0.22 : 0.14)
    }
}
