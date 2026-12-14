import SwiftUI
import WidgetKit

struct DeadlineProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: Date(), snapshot: PreviewData.snapshot)
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        let now = Date()
        let snapshot = WidgetStore.read() ?? (context.isPreview ? PreviewData.snapshot : .empty)
        completion(TodayEntry(date: now, snapshot: snapshot.resolved(at: now)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetStore.read() ?? .empty
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        let entries = snapshot.deadlineTimelineDates(after: now, days: 7).map {
            TodayEntry(date: $0, snapshot: snapshot.resolved(at: $0))
        }
        completion(Timeline(entries: entries, policy: .after(tomorrow)))
    }
}

struct DeadlineWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DeadlineWidget", provider: DeadlineProvider()) { entry in
            DeadlineWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetBackdrop(tint: .orange) }
        }
        .configurationDisplayName("DDL 与待办")
        .description("查看即将截止的作业、线上考试和学习任务。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct DeadlineWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TodayEntry

    private let icon = "checklist"
    private let deepLinkURL = URL(string: "xatuhelper://schedule?mode=deadlines")

    private var deadlines: [WidgetSnapshot.Deadline] {
        entry.snapshot.upcomingDeadlines ?? []
    }

    private var overdueCount: Int {
        deadlines.filter(\.isOverdue).count
    }

    var body: some View {
        Group {
            if !entry.snapshot.loggedIn {
                EmptyHint()
            } else {
                layout.privacySensitive()
            }
        }
        .widgetURL(deepLinkURL)
    }

    @ViewBuilder
    private var layout: some View {
        switch family {
        case .systemMedium:
            mediumLayout
        case .accessoryRectangular:
            lockScreenRectangular
        case .accessoryCircular:
            lockScreenCircular
        case .accessoryInline:
            Label(inlineText, systemImage: icon)
        default:
            smallLayout
        }
    }

    private var inlineText: String {
        guard let first = deadlines.first else { return "暂无待办 DDL" }
        return "\(relativeText(for: first)) · \(first.title)"
    }

    private var lockScreenRectangular: some View {
        Group {
            if let first = deadlines.first {
                let heading = overdueCount > 0 ? "DDL · 已逾期 \(overdueCount)" : "近期 DDL · \(deadlines.count)"
                let subtitle = [
                    first.courseName.isEmpty ? nil : first.courseName,
                    relativeText(for: first)
                ].compactMap { $0 }.joined(separator: " · ")
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: icon)
                            .accessibilityHidden(true)
                        Text(heading)
                    }
                    .font(.caption.weight(.bold))
                    .widgetAccentable()
                    Text(first.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: icon)
                            .accessibilityHidden(true)
                        Text("近期 DDL")
                    }
                    .font(.caption.weight(.bold))
                    .widgetAccentable()
                    Text("暂无待办")
                        .font(.headline)
                    Text("打开 App 添加或同步")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var lockScreenCircular: some View {
        VStack(spacing: 1) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
                .widgetAccentable()
                .accessibilityHidden(true)
            Text(deadlines.isEmpty ? "0" : "\(deadlines.count)")
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text(overdueCount > 0 ? "逾期 \(overdueCount)" : "待办")
                .font(.system(size: 9, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerView
            Spacer(minLength: 6)
            if let first = deadlines.first {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(deadlines.count)")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(overdueCount > 0 ? Color.red : Color.orange)
                    Text(overdueCount > 0 ? "项待办（\(overdueCount)逾期）" : "项待办")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Text(first.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .padding(.top, 2)
                Spacer(minLength: 4)
                Text(smallDetail(for: first))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(first.isOverdue ? Color.red : Color.secondary)
                    .lineLimit(1)
            } else {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 27, weight: .light))
                    .foregroundStyle(.teal)
                Text("暂无待办 DDL")
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.top, 8)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("打开 App 添加或同步")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var mediumLayout: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerView
            if deadlines.isEmpty {
                Spacer(minLength: 0)
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(.teal)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("暂无待办 DDL")
                            .font(.system(size: 15, weight: .semibold))
                        Text("可以在 App 内添加作业或同步学习通任务")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(deadlines.prefix(3)) { item in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(item.isOverdue ? Color.red : Color.orange)
                                .frame(width: 3, height: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .lineLimit(1)
                                if !item.courseName.isEmpty {
                                    Text(item.courseName)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 6)
                            Text(relativeText(for: item))
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(item.isOverdue ? Color.red : Color.secondary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var headerView: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .foregroundStyle(overdueCount > 0 ? Color.red : Color.orange)
                .frame(width: 13, height: 14)
                .accessibilityHidden(true)
            Text("近期 DDL")
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            if !deadlines.isEmpty {
                Text(overdueCount > 0 ? "逾期 \(overdueCount)" : "待办 \(deadlines.count)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(overdueCount > 0 ? Color.red : Color.orange)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background((overdueCount > 0 ? Color.red : Color.orange).opacity(0.12), in: Capsule())
            }
        }
        .font(.system(size: 11, weight: .medium))
        .lineLimit(1)
        .frame(height: 18)
    }

    private func smallDetail(for item: WidgetSnapshot.Deadline) -> String {
        let time = relativeText(for: item)
        return item.courseName.isEmpty ? time : "\(item.courseName) · \(time)"
    }

    private func relativeText(for item: WidgetSnapshot.Deadline) -> String {
        let now = entry.date
        if item.deadline < now {
            return "已逾期"
        }
        let calendar = WidgetSnapshot.campusCalendar
        if calendar.isDate(item.deadline, inSameDayAs: now) {
            return "今天 \(hmText(item.deadline, in: calendar))"
        }
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: item.deadline)
        ).day ?? 1
        if days == 1 {
            return "明天 \(hmText(item.deadline, in: calendar))"
        }
        return "\(days)天后"
    }

    private func hmText(_ date: Date, in calendar: Calendar) -> String {
        let h = calendar.component(.hour, from: date)
        let m = calendar.component(.minute, from: date)
        return String(format: "%02d:%02d", h, m)
    }
}
