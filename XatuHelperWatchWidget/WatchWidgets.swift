import SwiftUI
import WidgetKit

struct WatchWidgetEntry: TimelineEntry {
    var date: Date
    var snapshot: WatchSnapshot
}

struct WatchWidgetProvider: TimelineProvider {
    var preview: WatchSnapshot = .empty

    func placeholder(in context: Context) -> WatchWidgetEntry {
        WatchWidgetEntry(date: Date(), snapshot: preview)
    }
    func getSnapshot(in context: Context, completion: @escaping (WatchWidgetEntry) -> Void) {
        completion(WatchWidgetEntry(date: Date(), snapshot: WatchStore.read().snapshot ?? (context.isPreview ? preview : .empty)))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchWidgetEntry>) -> Void) {
        let snapshot = WatchStore.read().snapshot ?? .empty
        let now = Date()
        let dates = [now] + snapshot.timelineDates(after: now)
        completion(Timeline(entries: dates.map { WatchWidgetEntry(date: $0, snapshot: snapshot) },
                            policy: .after(now.addingTimeInterval(24 * 3600))))
    }
}

private enum WatchWidgetKind: String {
    case course = "courses", deadline = "todos", electricity, holiday, exam = "exams"

    var icon: String {
        switch self {
        case .course: return "book.closed.fill"
        case .deadline: return "checklist"
        case .electricity: return "bolt.fill"
        case .holiday: return "sun.max.fill"
        case .exam: return "pencil.and.list.clipboard"
        }
    }
}

private struct WatchComplicationView: View {
    let entry: WatchWidgetEntry
    let kind: WatchWidgetKind
    @Environment(\.widgetFamily) private var family

    private var lesson: WatchSnapshot.Lesson? {
        entry.snapshot.currentLesson(at: entry.date) ?? entry.snapshot.nextLesson(at: entry.date)
    }
    private var holiday: WatchSnapshot.Holiday? { entry.snapshot.nextHoliday(at: entry.date) }
    private var exam: WatchSnapshot.Exam? { entry.snapshot.upcomingExams(at: entry.date).first }
    private var deadlineBuckets: [(urgency: WatchSnapshot.DeadlineUrgency, items: [WatchSnapshot.ScheduleEntry])] {
        entry.snapshot.deadlineBuckets(at: entry.date)
    }
    private var pendingDeadlinesCount: Int {
        deadlineBuckets.reduce(0) { $0 + $1.items.count }
    }
    private var overdueCount: Int {
        entry.snapshot.urgentDeadlineSummary(at: entry.date).overdue
    }
    private var nextDeadline: WatchSnapshot.ScheduleEntry? {
        entry.snapshot.upcomingDeadlines(at: entry.date, limit: 1).first
            ?? deadlineBuckets.first?.items.first
    }
    private var examCountdown: String {
        guard let exam else { return "—" }
        let days = WatchSnapshot.days(from: entry.date, to: exam.start)
        return days <= 0 ? "今天" : "\(days) 天"
    }
    private var url: URL { URL(string: "xatuwatch://\(kind.rawValue)")! }
    private var icon: String { kind.icon }

    private var unsupportedForMode: Bool {
        switch kind {
        case .course, .deadline, .exam:
            return false
        case .electricity:
            return !entry.snapshot.supportsElectricity
        case .holiday:
            return !entry.snapshot.supportsHoliday
        }
    }

    private var unsupportedMessage: String {
        entry.snapshot.isStandalone ? "仅限西安工大" : "请在手机绑定"
    }

    private var tint: Color {
        switch kind {
        case .course: return CampusCourseColors.color(index: lesson?.colorIndex)
        case .deadline:
            if overdueCount > 0 { return .red }
            return pendingDeadlinesCount > 0 ? .orange : .teal
        case .electricity: return .orange
        case .exam: return CampusFeatureColors.exam
        case .holiday: return .teal
        }
    }

    private var title: String {
        guard entry.snapshot.loggedIn else { return "请在手机端同步" }
        switch kind {
        case .deadline:
            return nextDeadline?.title ?? "暂无待办"
        case .exam:
            return exam?.name ?? (entry.snapshot.examsUpdatedAt == nil ? "考试尚未同步" : "暂无待考科目")
        case .course:
            return lesson?.name ?? "暂无后续课程"
        case .electricity:
            return "\(entry.snapshot.balance ?? "—") \(entry.snapshot.resolvedBalanceUnit)"
        case .holiday:
            guard let holiday else { return "请更新校历" }
            let days = WatchSnapshot.days(from: entry.date, to: holiday.date)
            return days == 0 ? "今天\(holiday.title)" : "\(holiday.title)还有 \(days) 天"
        }
    }

    private var detail: String {
        switch kind {
        case .course: return lesson.map { $0.room.isEmpty ? "教室待定" : $0.room } ?? "打开手机更新课表"
        case .deadline:
            if overdueCount > 0 { return "已逾期 \(overdueCount) 项" }
            return pendingDeadlinesCount > 0 ? "待办 · \(pendingDeadlinesCount) 项" : "待办"
        case .electricity: return entry.snapshot.roomName ?? "请在手机端绑定宿舍"
        case .exam: return exam == nil ? "考试倒计时" : "考试 · " + examCountdown
        case .holiday: return holiday.map(\.title) ?? "假期倒计时"
        }
    }

    private var time: String {
        switch kind {
        case .course:
            guard let lesson else { return "" }
            let calendar = WatchSnapshot.campusCalendar
            let prefix = calendar.isDate(lesson.start, inSameDayAs: entry.date) ? "" : WatchSnapshot.dayLabel(lesson.start, relativeTo: entry.date) + " "
            let current = entry.snapshot.currentLesson(at: entry.date) != nil
            return current ? "\(WatchSnapshot.clock(lesson.end)) 下课" : "\(prefix)\(WatchSnapshot.clock(lesson.start)) 上课"
        case .deadline:
            guard let nextDeadline else { return "近期安排已清空" }
            if let ddl = nextDeadline.deadline {
                let rel = WatchSnapshot.deadlineRelativeText(ddl, relativeTo: entry.date)
                return nextDeadline.displayCourseName.map { "\(rel) · \($0)" } ?? rel
            }
            return nextDeadline.remainingTaskLabel ?? nextDeadline.typeLabel
        case .electricity:
            return entry.snapshot.balanceUpdatedAt.map { "查询于 \(WatchSnapshot.format($0, "M/d HH:mm"))" } ?? "尚未查询"
        case .exam:
            guard let exam else { return "打开 iPhone 查看考试安排" }
            return WatchSnapshot.format(exam.start, exam.knowsStartTime ? "M月d日 · HH:mm" : "M月d日")
        case .holiday: return holiday.map { WatchSnapshot.format($0.date, "M月d日") } ?? ""
        }
    }

    var body: some View {
        Group {
            if !entry.snapshot.loggedIn {
                if family == .accessoryRectangular {
                    Label("打开 iPhone 同步", systemImage: icon).font(.headline)
                } else {
                    Label("待同步", systemImage: icon).font(.caption2)
                }
            } else if unsupportedForMode {
                modeUnsupportedView
            } else {
                switch family {
                case .accessoryCorner:
                    if kind == .deadline {
                        Text(pendingDeadlinesCount > 0 ? "\(pendingDeadlinesCount)" : "✓")
                            .font(.system(.body, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .widgetAccentable()
                            .widgetLabel { Text(nextDeadline?.title ?? "暂无待办") }
                    } else {
                        Text(examCountdown)
                            .font(.system(.body, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .widgetAccentable()
                            .widgetLabel { Text(title) }
                    }
                case .accessoryInline:
                    if kind == .deadline {
                        if let nextDeadline, let ddl = nextDeadline.deadline {
                            Label("\(WatchSnapshot.deadlineRelativeText(ddl, relativeTo: entry.date)) · \(nextDeadline.title)", systemImage: icon)
                        } else {
                            Label(pendingDeadlinesCount > 0 ? "待办 \(pendingDeadlinesCount) 项 · \(title)" : "暂无待办", systemImage: icon)
                        }
                    } else if kind == .exam, exam != nil {
                        Label(examCountdown + " · " + title, systemImage: icon)
                    } else {
                        Label(kind == .course ? "\(detail) · \(title)" : title, systemImage: icon)
                    }
                case .accessoryCircular where kind != .course:
                    VStack(spacing: 1) {
                        if kind == .deadline {
                            Image(systemName: overdueCount > 0 ? "exclamationmark.circle.fill" : icon)
                                .font(.caption2)
                                .foregroundStyle(tint)
                                .widgetAccentable()
                            Text(pendingDeadlinesCount > 0 ? "\(pendingDeadlinesCount)" : "✓")
                                .font(.system(size: 19, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                            Text(overdueCount > 0 ? "逾期" : "待办")
                                .font(.system(size: 9))
                                .lineLimit(1)
                        } else if kind == .exam {
                            Image(systemName: icon)
                                .font(.caption2)
                                .foregroundStyle(tint)
                                .widgetAccentable()
                            Text(examCountdown)
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                            Text(exam == nil ? title : "考试")
                                .font(.system(size: 9))
                                .lineLimit(1)
                        } else if kind == .holiday, let holiday {
                            Text("\(max(0, WatchSnapshot.days(from: entry.date, to: holiday.date)))")
                                .font(.system(size: 21, weight: .bold, design: .rounded))
                                .monospacedDigit()
                            Text(holiday.title)
                                .font(.system(size: 9))
                                .lineLimit(1)
                        } else {
                            Image(systemName: icon)
                                .font(.caption2)
                                .foregroundStyle(tint)
                                .widgetAccentable()
                            Text(entry.snapshot.balance ?? "—")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .minimumScaleFactor(0.5)
                                .lineLimit(1)
                            Text(entry.snapshot.resolvedBalanceUnit)
                                .font(.system(size: 9))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                default:
                    HStack(spacing: 7) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(tint)
                            .frame(width: 4)
                            .widgetAccentable()
                        ViewThatFits(in: .vertical) {
                            rectangularDetails(titleLines: 2)
                                .fixedSize(horizontal: false, vertical: true)
                            rectangularDetails(titleLines: 1)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
        }
        .privacySensitive()
        .widgetURL(url)
        .containerBackground(.clear, for: .widget)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var modeUnsupportedView: some View {
        switch family {
        case .accessoryCorner:
            Text("—")
                .font(.system(.caption, design: .rounded, weight: .bold))
                .widgetAccentable()
                .widgetLabel { Text(unsupportedMessage) }
        case .accessoryInline:
            Label("暂不支持 · \(unsupportedMessage)", systemImage: icon)
        case .accessoryCircular:
            VStack(spacing: 2) {
                Image(systemName: icon).font(.caption2).widgetAccentable()
                Text("—").font(.system(size: 15, weight: .bold, design: .rounded))
                Text(unsupportedMessage).font(.system(size: 7))
                    .lineLimit(1).minimumScaleFactor(0.55)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        default:
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(tint).frame(width: 4).widgetAccentable()
                VStack(alignment: .leading, spacing: 2) {
                    Label(rectangularHeading, systemImage: icon)
                        .font(.caption).foregroundStyle(tint).widgetAccentable()
                        .lineLimit(1)
                    Text("暂不可用").font(.headline).lineLimit(1)
                    Text(unsupportedMessage).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func rectangularDetails(titleLines: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if kind == .course {
                HStack(spacing: 3) {
                    Image(systemName: "location.fill")
                        .font(.caption.weight(.bold))
                        .accessibilityHidden(true)
                    Text(detail)
                        .font(.footnote.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .foregroundStyle(tint).widgetAccentable()
                .layoutPriority(1)
                Text(title).font(.headline).lineLimit(titleLines).minimumScaleFactor(0.75)
            } else {
                Label {
                    if kind == .exam, let exam {
                        let venue = [exam.room.trimmingCharacters(in: .whitespacesAndNewlines),
                                     exam.displaySeat.map { "座位 \($0)" } ?? ""]
                            .filter { !$0.isEmpty }.joined(separator: " · ")
                        ViewThatFits(in: .horizontal) {
                            if !venue.isEmpty { Text(rectangularHeading + " · " + venue).fixedSize() }
                            Text(rectangularHeading)
                        }
                    } else {
                        Text(rectangularHeading)
                    }
                } icon: {
                    Image(systemName: kind == .deadline && overdueCount > 0 ? "exclamationmark.circle.fill" : icon)
                }
                .font(.caption)
                .foregroundStyle(tint)
                .widgetAccentable()
                .lineLimit(1)
                .layoutPriority(1)

                Text(title)
                    .font(.headline)
                    .foregroundStyle(kind == .exam || kind == .deadline ? Color.primary : tint)
                    .widgetAccentable()
                    .lineLimit(titleLines)
                    .minimumScaleFactor(0.75)
            }
            Text(time)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rectangularHeading: String {
        switch kind {
        case .course, .deadline, .exam: return detail
        case .electricity: return entry.snapshot.electricityBalanceLabel
        case .holiday: return "假期倒计时"
        }
    }
}

struct WatchCourseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchCourse", provider: WatchWidgetProvider()) {
            WatchComplicationView(entry: $0, kind: .course)
        }
        .configurationDisplayName("当前／下一节课")
        .description("教室、课程名和上课时间，随课表自动切换。")
        .supportedFamilies([.accessoryRectangular, .accessoryInline])
    }
}

struct WatchDeadlineWidget: Widget {
    private var preview: WatchSnapshot {
        var snapshot = WatchSnapshot.empty
        snapshot.loggedIn = true
        snapshot.scheduleEntries = [
            .init(
                id: "preview-ddl",
                kind: .homework,
                typeLabel: "作业",
                title: "实验报告：傅里叶变换",
                courseName: "高等数学",
                deadline: Date().addingTimeInterval(4 * 3600)
            )
        ]
        return snapshot
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchDeadline", provider: WatchWidgetProvider(preview: preview)) {
            WatchComplicationView(entry: $0, kind: .deadline)
        }
        .configurationDisplayName("近期待办")
        .description("查看逾期与即将截止的作业和任务。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct WatchElectricityWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchElectricity", provider: WatchWidgetProvider()) {
            WatchComplicationView(entry: $0, kind: .electricity)
        }
        .configurationDisplayName("宿舍电费")
        .description("手机最近查询的剩余电量或金额。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct WatchHolidayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchHoliday", provider: WatchWidgetProvider()) {
            WatchComplicationView(entry: $0, kind: .holiday)
        }
        .configurationDisplayName("假期倒计时")
        .description("距离放假或开学还有多少天。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct WatchExamWidget: Widget {
    private var preview: WatchSnapshot {
        var snapshot = WatchSnapshot.empty
        let calendar = WatchSnapshot.campusCalendar
        let day = calendar.date(byAdding: .day, value: 7, to: Date())!
        let date = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day)!
        snapshot.loggedIn = true
        snapshot.exams = [.init(id: "exam", name: "数据结构", start: date, end: date.addingTimeInterval(7200),
                                time: "09:00–11:00", room: "", seat: "", note: "")]
        return snapshot
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchExam", provider: WatchWidgetProvider(preview: preview)) {
            WatchComplicationView(entry: $0, kind: .exam)
        }
        .configurationDisplayName("考试倒计时")
        .description("查看下一场考试，轻点打开手表考试安排。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

@main
struct WatchWidgets: WidgetBundle {
    var body: some Widget {
        WatchCourseWidget()
        WatchDeadlineWidget()
        WatchElectricityWidget()
        WatchHolidayWidget()
        WatchExamWidget()
    }
}
