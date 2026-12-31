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
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var currentLesson: WatchSnapshot.Lesson? {
        entry.snapshot.currentLesson(at: entry.date)
    }

    private var lesson: WatchSnapshot.Lesson? {
        currentLesson ?? entry.snapshot.nextLesson(at: entry.date)
    }

    private var isCurrentLesson: Bool {
        currentLesson != nil
    }

    private var holiday: WatchSnapshot.Holiday? {
        entry.snapshot.nextHoliday(at: entry.date)
    }

    private var exam: WatchSnapshot.Exam? {
        entry.snapshot.upcomingExams(at: entry.date).first
    }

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

    private var examDays: Int? {
        exam.map { WatchSnapshot.days(from: entry.date, to: $0.start) }
    }

    private var examCountdown: String {
        guard let days = examDays else { return "—" }
        return days <= 0 ? "今天" : "\(days) 天"
    }

    private var examShortCountdown: String {
        guard let days = examDays else { return "—" }
        return days <= 0 ? "今天" : "\(days)天"
    }

    private var holidayIcon: String {
        guard let holiday else { return kind.icon }
        if holiday.title.contains("寒假") { return "snowflake" }
        if holiday.title.contains("暑假") { return "sun.max.fill" }
        return "calendar"
    }

    private var courseProgress: Double {
        guard let lesson, isCurrentLesson else { return 0 }
        let total = max(1, lesson.end.timeIntervalSince(lesson.start))
        return min(1, max(0, entry.date.timeIntervalSince(lesson.start) / total))
    }

    private var courseRemainingMinutes: Int {
        guard let lesson else { return 0 }
        return max(1, Int(ceil(lesson.end.timeIntervalSince(entry.date) / 60)))
    }

    private var isLowElectricity: Bool {
        guard let balance = entry.snapshot.balance,
              let value = Double(balance.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return false
        }
        return value < 15
    }

    private var url: URL { URL(string: "xatuwatch://\(kind.rawValue)")! }

    private var icon: String {
        kind == .holiday ? holidayIcon : kind.icon
    }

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
        case .course:
            return CampusCourseColors.color(index: lesson?.colorIndex)
        case .deadline:
            if overdueCount > 0 { return .red }
            return pendingDeadlinesCount > 0 ? .orange : .teal
        case .electricity:
            return isLowElectricity ? .red : .orange
        case .exam:
            return CampusFeatureColors.exam
        case .holiday:
            return .teal
        }
    }

    private var activeTintIcon: String {
        if kind == .deadline && overdueCount > 0 {
            return "exclamationmark.circle.fill"
        }
        return icon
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
            return days <= 0 ? "今天\(holiday.title)" : "\(holiday.title)还有 \(days) 天"
        }
    }

    private var roomLabel: String {
        guard let lesson else { return "打开手机更新课表" }
        return lesson.room.isEmpty ? "教室待定" : lesson.room
    }

    private var showsFullColorBackdrop: Bool {
        renderingMode == .fullColor && entry.snapshot.loggedIn && !unsupportedForMode && family == .accessoryRectangular
    }

    var body: some View {
        Group {
            if !entry.snapshot.loggedIn {
                unauthenticatedView
            } else if unsupportedForMode {
                modeUnsupportedView
            } else {
                switch family {
                case .accessoryCorner:
                    cornerView
                case .accessoryInline:
                    inlineView
                case .accessoryCircular:
                    circularView
                default:
                    rectangularView
                }
            }
        }
        .privacySensitive()
        .widgetURL(url)
        .containerBackground(for: .widget) {
            if showsFullColorBackdrop {
                LinearGradient(
                    stops: [
                        .init(color: tint.opacity(0.24), location: 0),
                        .init(color: tint.opacity(0.05), location: 0.65),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else {
                Color.clear
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - 未登录 / 模式不支持

    @ViewBuilder
    private var unauthenticatedView: some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .widgetAccentable()
                    Text("XATune")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text("打开 iPhone 同步")
                    .font(.headline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("同步后自动显示")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 2) {
                    Image(systemName: icon)
                        .font(.caption2)
                        .widgetAccentable()
                    Text("待同步")
                        .font(.system(size: 8, weight: .semibold))
                        .lineLimit(1)
                }
            }
        case .accessoryCorner:
            Text("—")
                .font(.system(.body, design: .rounded, weight: .bold))
                .widgetAccentable()
                .widgetCurvesContent()
                .widgetLabel { Text("待同步") }
        default:
            Label("待同步", systemImage: icon).font(.caption2)
        }
    }

    @ViewBuilder
    private var modeUnsupportedView: some View {
        let heading: String = {
            switch kind {
            case .electricity: return entry.snapshot.electricityBalanceLabel
            case .holiday: return "假期倒计时"
            default: return "暂不可用"
            }
        }()

        switch family {
        case .accessoryCorner:
            Text("—")
                .font(.system(.caption, design: .rounded, weight: .bold))
                .widgetAccentable()
                .widgetCurvesContent()
                .widgetLabel { Text(unsupportedMessage) }
        case .accessoryInline:
            Label("暂不支持 · \(unsupportedMessage)", systemImage: icon)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 2) {
                    Image(systemName: icon).font(.caption2).widgetAccentable()
                    Text("—").font(.system(size: 14, weight: .bold, design: .rounded))
                    Text(unsupportedMessage)
                        .font(.system(size: 7))
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                }
            }
        default:
            VStack(alignment: .leading, spacing: 3) {
                Label(heading, systemImage: icon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
                    .widgetAccentable()
                    .lineLimit(1)
                Text("暂不可用")
                    .font(.headline.weight(.semibold))
                    .lineLimit(1)
                Text(unsupportedMessage)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    // MARK: - 表盘角落

    private var cornerView: some View {
        Group {
            if kind == .deadline {
                Text(pendingDeadlinesCount > 0 ? "\(pendingDeadlinesCount)" : "✓")
                    .font(.system(.body, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
                    .widgetAccentable()
                    .widgetCurvesContent()
                    .widgetLabel {
                        if let nextDeadline, let ddl = nextDeadline.deadline {
                            Text("\(WatchSnapshot.deadlineRelativeText(ddl, relativeTo: entry.date)) · \(nextDeadline.title)")
                        } else {
                            Text(nextDeadline?.title ?? "暂无待办")
                        }
                    }
            } else {
                Text(examShortCountdown)
                    .font(.system(.body, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
                    .widgetAccentable()
                    .widgetCurvesContent()
                    .widgetLabel {
                        if let exam {
                            Text("\(exam.name) · \(WatchSnapshot.format(exam.start, "M/d"))")
                        } else {
                            Text(title)
                        }
                    }
            }
        }
    }

    // MARK: - 顶部单行

    private var inlineView: some View {
        Group {
            if kind == .deadline {
                if let nextDeadline, let ddl = nextDeadline.deadline {
                    Label("\(WatchSnapshot.deadlineRelativeText(ddl, relativeTo: entry.date)) · \(nextDeadline.title)", systemImage: activeTintIcon)
                } else {
                    Label(pendingDeadlinesCount > 0 ? "待办 \(pendingDeadlinesCount) 项 · \(title)" : "暂无待办", systemImage: activeTintIcon)
                }
            } else if kind == .exam, exam != nil {
                Label("\(examShortCountdown) · \(title)", systemImage: icon)
            } else if kind == .course {
                Label(lesson == nil ? "暂无后续课程" : "\(roomLabel) · \(title)", systemImage: icon)
            } else {
                Label(title, systemImage: icon)
            }
        }
    }

    // MARK: - 圆形复杂组件

    @ViewBuilder
    private var circularView: some View {
        switch kind {
        case .course:
            if lesson != nil, isCurrentLesson {
                Gauge(value: courseProgress) {
                    Image(systemName: icon)
                        .font(.system(size: 9))
                        .foregroundStyle(tint)
                } currentValueLabel: {
                    Text("\(courseRemainingMinutes)")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.6)
                }
                .gaugeStyle(.accessoryCircular)
                .tint(tint)
                .widgetAccentable()
            } else if let lesson {
                circularRing(progress: 1.0, opacity: 0.35) {
                    VStack(spacing: 1) {
                        Image(systemName: "clock.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(tint)
                            .widgetAccentable()
                        Text(WatchSnapshot.clock(lesson.start))
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                        Text("上课")
                            .font(.system(size: 8))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            } else {
                circularRing(progress: 0, opacity: 0.25) {
                    VStack(spacing: 2) {
                        Image(systemName: icon)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text("无课")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }

        case .deadline:
            let ringOpacity: Double = pendingDeadlinesCount > 0 ? 0.85 : 0.30
            circularRing(progress: pendingDeadlinesCount > 0 ? 1.0 : 0.35, opacity: ringOpacity) {
                VStack(spacing: 0.5) {
                    Image(systemName: activeTintIcon)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(tint)
                        .widgetAccentable()
                    Text(pendingDeadlinesCount > 0 ? "\(pendingDeadlinesCount)" : "✓")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(overdueCount > 0 ? "逾期" : "待办")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(overdueCount > 0 ? tint : .secondary)
                        .lineLimit(1)
                }
            }

        case .exam:
            let ringProgress: Double = {
                guard let days = examDays else { return 0 }
                if days <= 0 { return 1 }
                return max(0.08, min(1, 1.0 - Double(min(days, 30)) / 30.0))
            }()
            circularRing(progress: ringProgress, opacity: exam == nil ? 0.25 : 0.9) {
                VStack(spacing: 0.5) {
                    Image(systemName: icon)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(tint)
                        .widgetAccentable()
                    Text(examDays.map { $0 <= 0 ? "今天" : "\($0)" } ?? "—")
                        .font(.system(size: examDays == 0 ? 12 : 17, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(exam == nil ? "暂无" : (examDays == 0 ? "考试" : "天后考"))
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

        case .holiday:
            let days = holiday.map { max(0, WatchSnapshot.days(from: entry.date, to: $0.date)) }
            let shortHoliday: String = {
                guard let title = holiday?.title else { return "校历" }
                if title.count <= 3 { return title }
                return String(title.suffix(2))
            }()
            circularRing(progress: days == 0 ? 1.0 : 0.65, opacity: holiday == nil ? 0.25 : 0.75) {
                VStack(spacing: 0.5) {
                    Image(systemName: holidayIcon)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(tint)
                        .widgetAccentable()
                    Text(days.map { "\($0)" } ?? "—")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(shortHoliday)
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

        case .electricity:
            circularRing(progress: entry.snapshot.balance == nil ? 0 : (isLowElectricity ? 0.22 : 0.78), opacity: isLowElectricity ? 0.95 : 0.8) {
                VStack(spacing: 0.5) {
                    Image(systemName: icon)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(tint)
                        .widgetAccentable()
                    Text(entry.snapshot.balance ?? "—")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.45)
                        .lineLimit(1)
                    Text(entry.snapshot.resolvedBalanceUnit)
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private func circularRing<Content: View>(
        progress: Double,
        opacity: Double,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            Circle()
                .stroke(tint.opacity(0.24), lineWidth: 2.5)
                .padding(1.5)
            if progress > 0 {
                Circle()
                    .trim(from: 0, to: min(1, max(0.02, progress)))
                    .stroke(
                        tint.opacity(opacity),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .padding(1.5)
                    .widgetAccentable()
            }
            content()
                .padding(5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 矩形复杂组件

    @ViewBuilder
    private var rectangularView: some View {
        switch kind {
        case .course:
            courseRectangular
        case .deadline:
            deadlineRectangular
        case .exam:
            examRectangular
        case .electricity:
            electricityRectangular
        case .holiday:
            holidayRectangular
        }
    }

    private func eyebrowRow(
        dot: Bool = false,
        systemImage: String? = nil,
        label: String,
        pillText: String? = nil,
        trailingText: String? = nil
    ) -> some View {
        HStack(spacing: 4) {
            if dot {
                Circle()
                    .fill(tint)
                    .frame(width: 5.5, height: 5.5)
                    .widgetAccentable()
                    .accessibilityHidden(true)
            } else if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
                    .widgetAccentable()
                    .accessibilityHidden(true)
            }
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint)
                .widgetAccentable()
                .lineLimit(1)

            Spacer(minLength: 3)

            if let pillText, !pillText.isEmpty {
                Text(pillText)
                    .font(.system(size: 9.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(tint.opacity(0.22), in: Capsule())
                    .widgetAccentable()
            } else if let trailingText, !trailingText.isEmpty {
                Text(trailingText)
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var courseRectangular: some View {
        let isToday = lesson.map { WatchSnapshot.campusCalendar.isDate($0.start, inSameDayAs: entry.date) } ?? true
        let statusText: String = {
            guard let lesson else { return "课程安排" }
            if isCurrentLesson { return "正在上课" }
            return isToday ? "下一节课" : "\(WatchSnapshot.dayLabel(lesson.start, relativeTo: entry.date))的课"
        }()
        let pillText: String? = {
            guard let lesson else { return nil }
            if isCurrentLesson { return "剩\(courseRemainingMinutes)分" }
            return lesson.periods.isEmpty ? nil : lesson.periods
        }()

        return VStack(alignment: .leading, spacing: 2.5) {
            eyebrowRow(dot: true, label: statusText, pillText: isCurrentLesson ? pillText : nil, trailingText: isCurrentLesson ? nil : pillText)

            Text(title)
                .font(.headline.bold())
                .foregroundStyle(.primary)
                .lineLimit(lesson != nil && isCurrentLesson ? 1 : 2)
                .minimumScaleFactor(0.76)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let lesson {
                HStack(spacing: 4) {
                    Label(roomLabel, systemImage: "location.fill")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 4)
                    Text("\(WatchSnapshot.clock(lesson.start))–\(WatchSnapshot.clock(lesson.end))")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(tint)
                        .lineLimit(1)
                        .layoutPriority(1)
                        .widgetAccentable()
                }

                if isCurrentLesson {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(tint.opacity(0.24))
                            Capsule()
                                .fill(tint)
                                .frame(width: max(4, geo.size.width * courseProgress))
                                .widgetAccentable()
                        }
                    }
                    .frame(height: 3)
                    .padding(.top, 1)
                }
            } else {
                Text("打开手机更新课表")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var deadlineRectangular: some View {
        let heading = overdueCount > 0 ? "已逾期 \(overdueCount) 项" : "近期待办"
        let pillText: String? = pendingDeadlinesCount > 0 ? "\(pendingDeadlinesCount)项" : nil
        let footer: String = {
            guard let nextDeadline else { return "近期安排已清空" }
            if let ddl = nextDeadline.deadline {
                let rel = WatchSnapshot.deadlineRelativeText(ddl, relativeTo: entry.date)
                return nextDeadline.displayCourseName.map { "\(rel) · \($0)" } ?? rel
            }
            return nextDeadline.remainingTaskLabel ?? nextDeadline.typeLabel
        }()

        return VStack(alignment: .leading, spacing: 2.5) {
            eyebrowRow(systemImage: activeTintIcon, label: heading, pillText: pillText)

            Text(title)
                .font(.headline.bold())
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(footer)
                .font(.caption2.weight(overdueCount > 0 ? .semibold : .medium))
                .foregroundStyle(nextDeadline?.deadline != nil && overdueCount > 0 ? tint : .secondary)
                .lineLimit(1)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var examRectangular: some View {
        let footer: String = {
            guard let exam else { return "打开 iPhone 查看考试安排" }
            let timePart = WatchSnapshot.format(exam.start, exam.knowsStartTime ? "M月d日 HH:mm" : "M月d日")
            let venue = [
                exam.room.trimmingCharacters(in: .whitespacesAndNewlines),
                exam.displaySeat.map { "座 \($0)" } ?? ""
            ].filter { !$0.isEmpty }.joined(separator: " ")
            return venue.isEmpty ? timePart : "\(timePart) · \(venue)"
        }()

        return VStack(alignment: .leading, spacing: 2.5) {
            eyebrowRow(
                systemImage: icon,
                label: exam == nil ? "考试倒计时" : "下一场考试",
                pillText: exam == nil ? nil : examShortCountdown
            )

            Text(title)
                .font(.headline.bold())
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(footer)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var electricityRectangular: some View {
        let room = entry.snapshot.roomName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let updated = entry.snapshot.balanceUpdatedAt.map { "查询于 \(WatchSnapshot.format($0, "M/d HH:mm"))" } ?? "尚未查询"

        return VStack(alignment: .leading, spacing: 2) {
            eyebrowRow(
                systemImage: icon,
                label: entry.snapshot.electricityBalanceLabel,
                pillText: isLowElectricity ? "偏低" : nil,
                trailingText: isLowElectricity ? nil : room
            )

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(entry.snapshot.balance ?? "—")
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(entry.snapshot.resolvedBalanceUnit)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
                    .widgetAccentable()
                    .lineLimit(1)
            }

            Text(isLowElectricity ? [room, updated].compactMap { $0 }.joined(separator: " · ") : updated)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var holidayRectangular: some View {
        let days = holiday.map { WatchSnapshot.days(from: entry.date, to: $0.date) }
        let dateText = holiday.map { WatchSnapshot.format($0.date, "M月d日") }

        return VStack(alignment: .leading, spacing: 2) {
            eyebrowRow(
                systemImage: holidayIcon,
                label: holiday?.title ?? "假期倒计时",
                trailingText: dateText
            )

            if let days {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(days <= 0 ? "今天" : "\(days)")
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    if days > 0 {
                        Text("天")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(tint)
                            .widgetAccentable()
                    }
                }
                Text(days <= 0 ? "假期开始" : "距离\(holiday?.title ?? "放假")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("请更新校历")
                    .font(.headline.bold())
                    .foregroundStyle(.primary)
                Text("在 iPhone 打开校历同步")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct WatchCourseWidget: Widget {
    private var preview: WatchSnapshot {
        var snapshot = WatchSnapshot.empty
        snapshot.loggedIn = true
        let start = Date().addingTimeInterval(-15 * 60)
        snapshot.lessons = [
            .init(
                id: "preview-course",
                name: "高等数学",
                room: "教3-204",
                fullRoom: "未央校区 教3-204",
                teacher: "张老师",
                periods: "3-4节",
                start: start,
                end: start.addingTimeInterval(95 * 60),
                colorIndex: 0
            )
        ]
        return snapshot
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchCourse", provider: WatchWidgetProvider(preview: preview)) {
            WatchComplicationView(entry: $0, kind: .course)
        }
        .configurationDisplayName("当前／下一节课")
        .description("教室、课程名和上课时间，随课表自动切换。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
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
    private var preview: WatchSnapshot {
        var snapshot = WatchSnapshot.empty
        snapshot.loggedIn = true
        snapshot.balance = "42.6"
        snapshot.balanceUnit = "度"
        snapshot.roomName = "1号楼 302"
        snapshot.balanceUpdatedAt = Date()
        return snapshot
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchElectricity", provider: WatchWidgetProvider(preview: preview)) {
            WatchComplicationView(entry: $0, kind: .electricity)
        }
        .configurationDisplayName("宿舍电费")
        .description("手机最近查询的剩余电量或金额。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct WatchHolidayWidget: Widget {
    private var preview: WatchSnapshot {
        var snapshot = WatchSnapshot.empty
        snapshot.loggedIn = true
        let date = WatchSnapshot.campusCalendar.date(byAdding: .day, value: 18, to: Date()) ?? Date()
        snapshot.holidays = [.init(id: "preview-holiday", title: "放寒假", date: date)]
        return snapshot
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WatchHoliday", provider: WatchWidgetProvider(preview: preview)) {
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
                                time: "09:00–11:00", room: "教2-101", seat: "12", note: "")]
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
