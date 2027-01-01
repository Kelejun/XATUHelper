import SwiftUI

private struct PreviewDataKey: EnvironmentKey {
    static let defaultValue: ReminderPreviewData? = nil
}

private extension EnvironmentValues {
    var reminderPreview: ReminderPreviewData? {
        get { self[PreviewDataKey.self] }
        set { self[PreviewDataKey.self] = newValue }
    }
}

private struct PreviewInputs: Equatable {
    let account: String
    let loggedIn: Bool
    let monday: Date
    let courses: [CourseOccurrence]
    let exams: [ExamRecord]
    let scheduleItems: [ScheduleItem]
}

private struct ReminderPreviewProvider: ViewModifier {
    @EnvironmentObject private var app: AppState
    @State private var sampleIndex = UInt64.random(in: .min ... .max)
    @State private var data: ReminderPreviewData?

    func body(content: Content) -> some View {
        let hasLocalExamList = app.isDemoMode || app.hasExamContext(app.currentSemesterID)
        let exams = app.currentExams.isEmpty && hasLocalExamList ? app.exams : app.currentExams
        let inputs = PreviewInputs(account: app.studentID, loggedIn: app.isLoggedIn, monday: app.reminderMonday,
                                   courses: app.reminderOccurrences, exams: exams, scheduleItems: app.scheduleItems)
        content
            .environment(\.reminderPreview, data)
            .onChange(of: inputs, initial: true) { _, inputs in
                guard inputs.loggedIn else {
                    data = ReminderPreviewData(
                        snapshot: .empty,
                        exams: [],
                        fallbackCourses: [],
                        sampleIndex: sampleIndex
                    )
                    return
                }
                let customExams = inputs.scheduleItems.compactMap { item -> ExamRecord? in
                    guard item.kind == .customExam else { return nil }
                    return item.toExamRecord()
                }
                let deadlines = inputs.scheduleItems.compactMap { item -> ReminderPreviewData.DeadlineInput? in
                    guard item.kind.isDeadlineBased, !item.isCompleted, let ddl = item.resolvedDeadline else { return nil }
                    return ReminderPreviewData.DeadlineInput(
                        title: item.title,
                        kindLabel: item.kind.shortLabel,
                        courseName: item.courseName,
                        deadline: ddl,
                        location: item.location,
                        remainingTaskLabel: item.remainingTaskLabel
                    )
                }
                let events = inputs.scheduleItems.compactMap { item -> ReminderPreviewData.EventInput? in
                    guard item.kind == .event, let start = item.startDate else { return nil }
                    return ReminderPreviewData.EventInput(
                        title: item.title,
                        startDate: start,
                        isAllDay: item.isAllDay,
                        location: item.location
                    )
                }
                data = ReminderPreviewData(
                    snapshot: app.makeWatchSnapshot(),
                    exams: inputs.exams + customExams,
                    fallbackCourses: inputs.courses,
                    scheduleDeadlines: deadlines,
                    scheduleEvents: events,
                    sampleIndex: sampleIndex
                )
            }
    }
}

extension View {
    func withReminderPreviewData() -> some View { modifier(ReminderPreviewProvider()) }
}

private func clockText(_ minutes: Int) -> String {
    let time = (minutes % 1440 + 1440) % 1440
    return String(format: "%02d:%02d", time / 60, time % 60)
}

private struct NotificationAppIcon: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // Icon Composer app icons aren't ordinary UIImage assets.
        Image("XATuneMark")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(scheme == .dark ? Color(red: 105 / 255, green: 180 / 255, blue: 1) : .white)
            .frame(width: 24, height: 24)
            .frame(width: 36, height: 36)
            .background(scheme == .dark ? Color(white: 0.1) : Color(red: 1 / 255, green: 89 / 255, blue: 218 / 255))
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .accessibilityHidden(true)
    }
}

struct NotificationSample: View {
    enum Trigger { case course(Int), eve(Int), morning(Int), examLead(Int), ddlLead(Int), ddlMorning(Int), scheduleEvent(Int) }
    let trigger: Trigger
    @Environment(\.reminderPreview) private var data
    @Environment(\.colorScheme) private var scheme

    private struct Sample {
        let time: String
        let timing: String
        let title: String
        let detail: String
        var simulated = false
        var simulatedLabel: String? = nil
    }

    private static func leadDurationText(_ minutes: Int) -> String {
        if minutes == 0 { return "准时" }
        if minutes >= 60 && minutes % 60 == 0 {
            return "\(minutes / 60) 小时"
        }
        return "\(minutes) 分钟"
    }

    private var sample: Sample? {
        switch trigger {
        case .course(let lead):
            guard let lesson = data?.before else { return nil }
            let room = lesson.fullRoom.isEmpty ? lesson.room : lesson.fullRoom
            let isSimulated = data?.beforeSimulated ?? false
            return Sample(time: clockText(ReminderPreviewData.minutes(of: lesson.start) - lead),
                          timing: "课前 \(lead) 分钟", title: "下一节课：\(lesson.name)",
                          detail: room.isEmpty ? "教室待定" : "教室 \(room)",
                          simulated: isSimulated,
                          simulatedLabel: isSimulated ? "示例预览" : nil)

        case .eve(let minutes):
            guard let exam = data?.exam else { return nil }
            return Sample(time: clockText(minutes), timing: "考试前一天", title: "明天考试：\(exam.name)",
                          detail: exam.detail, simulated: exam.simulated)

        case .morning(let minutes):
            guard let exam = data?.exam else { return nil }
            return Sample(time: clockText(minutes), timing: "当天早间", title: "今天考试：\(exam.name)",
                          detail: exam.detail, simulated: exam.simulated)

        case .examLead(let lead):
            guard let exam = data?.exam else { return nil }
            return Sample(time: exam.startMinutes.map { clockText($0 - lead) } ?? "待定",
                          timing: "开考前 \(lead) 分钟", title: "快考试了：\(exam.name)",
                          detail: exam.leadDetail ?? exam.detail, simulated: exam.simulated)

        case .ddlLead(let lead):
            guard let ddl = data?.deadline else { return nil }
            let leadText = lead > 0 ? "\(Self.leadDurationText(lead))后截止" : "已到截止时间"
            let detail = [
                ddl.courseName.isEmpty ? nil : ddl.courseName,
                leadText,
                ddl.remainingTaskLabel,
                ddl.location.isEmpty ? nil : ddl.location
            ].compactMap { $0 }.joined(separator: " · ")
            return Sample(time: clockText(ddl.deadlineMinutes - lead),
                          timing: "截止前 \(Self.leadDurationText(lead))",
                          title: "\(ddl.kindLabel)即将截止：\(ddl.title)",
                          detail: detail,
                          simulated: ddl.simulated,
                          simulatedLabel: ddl.simulated ? "示例预览" : nil)

        case .ddlMorning(let minutes):
            guard let ddl = data?.deadline else { return nil }
            let detail = [
                ddl.courseName.isEmpty ? nil : ddl.courseName,
                "\(clockText(ddl.deadlineMinutes)) 截止",
                ddl.remainingTaskLabel
            ].compactMap { $0 }.joined(separator: " · ")
            return Sample(time: clockText(minutes),
                          timing: "当天早间",
                          title: "今日截止：\(ddl.title)",
                          detail: detail,
                          simulated: ddl.simulated,
                          simulatedLabel: ddl.simulated ? "示例预览" : nil)

        case .scheduleEvent(let lead):
            guard let event = data?.scheduleEvent else { return nil }
            if event.isAllDay {
                let detail = event.location.isEmpty ? "全天日程" : event.location
                return Sample(time: "08:30",
                              timing: "全天日程当天",
                              title: "今日日程：\(event.title)",
                              detail: detail,
                              simulated: event.simulated,
                              simulatedLabel: event.simulated ? "示例预览" : nil)
            }
            let detail = [
                "\(clockText(event.startMinutes)) 开始",
                event.location.isEmpty ? nil : event.location
            ].compactMap { $0 }.joined(separator: " · ")
            return Sample(time: clockText(event.startMinutes - lead),
                          timing: lead == 0 ? "准时开始" : "开始前 \(Self.leadDurationText(lead))",
                          title: lead == 0 ? "日程开始：\(event.title)" : "即将开始：\(event.title)",
                          detail: detail,
                          simulated: event.simulated,
                          simulatedLabel: event.simulated ? "示例预览" : nil)
        }
    }

    var body: some View {
        if let sample {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(sample.time).font(.system(.title, design: .rounded, weight: .semibold)).monospacedDigit()
                    Text(sample.timing).font(.caption.weight(.medium))
                    Spacer(minLength: 3)
                    Text(sample.simulated ? (sample.simulatedLabel ?? "课程模拟") : "通知示例").font(.caption.weight(.medium))
                }
                .foregroundStyle(scheme == .dark ? Color(red: 0.69, green: 0.82, blue: 1) : Color(red: 0.16, green: 0.33, blue: 0.55))
                HStack(spacing: 11) {
                    NotificationAppIcon()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(sample.title).font(.subheadline.weight(.semibold))
                        Text(sample.detail).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 13))
            }
            .padding(14)
            .background(scheme == .dark ? Color(red: 0.14, green: 0.20, blue: 0.31) : Color(red: 0.89, green: 0.94, blue: 1),
                        in: RoundedRectangle(cornerRadius: 18))
        } else {
            Text("暂无可预览的本地安排").font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct CourseActivityPreview: View {
    enum Phase { case before(Int), between, during, exam(Int) }
    let phase: Phase
    @Environment(\.reminderPreview) private var data
    @Environment(\.colorScheme) private var scheme
    @State private var anchor = Date()

    private var courseSlot: CourseActivitySlot? {
        switch phase {
        case .before(let lead): data?.preparationSlot(leadMinutes: lead)
        case .between: data?.between
        case .during: data?.during
        case .exam: nil
        }
    }

    private var examSlot: ExamActivitySlot? {
        guard case .exam(let lead) = phase else { return nil }
        return data?.examActivitySlot(leadMinutes: lead)
    }

    private var emptyMessage: String {
        switch phase {
        case .between: "本地课表暂无课间安排"
        case .exam: "暂无可预览的本地安排"
        case .before, .during: "暂无可预览的本地课程"
        }
    }

    var body: some View {
        if let slot = courseSlot {
            let end = isDuring ? slot.lesson.end : slot.lesson.start
            let remaining = end.timeIntervalSince(slot.begins) / 2
            TimelineView(.periodic(from: anchor, by: remaining)) { tick in
                let offset = tick.date.addingTimeInterval(remaining).timeIntervalSince(end)
                let state = CourseActivityAttributes.ContentState(slot: slot, timeOffset: offset)
                CourseActivityCard(course: CoursePresentation(state: state, colorScheme: scheme, now: tick.date))
                    .clipShape(RoundedRectangle(cornerRadius: XRadius.card, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: XRadius.card, style: .continuous)
                            .strokeBorder(Color(.separator).opacity(0.35), lineWidth: 0.5)
                    )
            }
        } else if let slot = examSlot {
            let end = slot.exam.start
            let remaining = end.timeIntervalSince(slot.begins) / 2
            TimelineView(.periodic(from: anchor, by: remaining)) { tick in
                let offset = tick.date.addingTimeInterval(remaining).timeIntervalSince(end)
                let state = CourseActivityAttributes.ContentState(examSlot: slot, timeOffset: offset)
                CourseActivityCard(course: CoursePresentation(state: state, colorScheme: scheme, now: tick.date))
                    .clipShape(RoundedRectangle(cornerRadius: XRadius.card, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: XRadius.card, style: .continuous)
                            .strokeBorder(Color(.separator).opacity(0.35), lineWidth: 0.5)
                    )
            }
        } else {
            Text(emptyMessage)
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var isDuring: Bool {
        if case .during = phase { return true }
        return false
    }
}
