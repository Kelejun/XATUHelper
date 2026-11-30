import SwiftUI

struct DayScheduleSnippetView: View {
    let schedule: ShortcutDaySchedule

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(headerTitle)
                        .font(.headline)
                    if schedule.weekNumber > 0 {
                        Text("第 \(schedule.weekNumber) 周 · \(schedule.weekdayLabel)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(schedule.weekdayLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if schedule.hasClass {
                    Text(countBadgeText)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.tint.opacity(0.14), in: Capsule())
                        .foregroundStyle(.tint)
                }
            }

            if !schedule.hasClass {
                Label("当天没有课程安排", systemImage: "sun.max")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(schedule.exams.prefix(2), id: \.id) { exam in
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(CampusFeatureColors.exam)
                                .frame(width: 3.5, height: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("考试")
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(CampusFeatureColors.exam.opacity(0.15), in: Capsule())
                                        .foregroundStyle(CampusFeatureColors.exam)
                                    Text(exam.courseName)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                }
                                Text(examDetail(exam))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                    }

                    ForEach(schedule.courses.prefix(4), id: \.id) { course in
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(CoursePalette.color(forCourseKey: course.courseKey))
                                .frame(width: 3.5, height: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(course.name)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                Text(courseSubtitle(course))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Text(ShortcutDataReader.clockText(for: course.startTime))
                                .font(.caption.monospacedDigit().weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                    }

                    if schedule.courses.count > 4 {
                        Text("还有 \(schedule.courses.count - 4) 节课")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(16)
    }

    private var headerTitle: String {
        let calendar = ShortcutDataReader.campusCalendar
        let month = calendar.component(.month, from: schedule.date)
        let day = calendar.component(.day, from: schedule.date)
        return "\(month)月\(day)日课表"
    }

    private var countBadgeText: String {
        switch (schedule.courseCount > 0, schedule.examCount > 0) {
        case (true, true): return "\(schedule.courseCount) 节课 · \(schedule.examCount) 场考"
        case (true, false): return "\(schedule.courseCount) 节课"
        case (false, true): return "\(schedule.examCount) 场考试"
        case (false, false): return "无课"
        }
    }

    private func courseSubtitle(_ course: ShortcutCourseItem) -> String {
        let range = "\(ShortcutDataReader.clockText(for: course.startTime))-\(ShortcutDataReader.clockText(for: course.endTime))"
        return course.room.isEmpty ? "\(course.periodsText) · \(range)" : "\(course.room) · \(course.periodsText)"
    }

    private func examDetail(_ exam: ShortcutExamItem) -> String {
        let seatPart = exam.displaySeat.map { "座位 \($0)" } ?? ""
        return [exam.timeText, exam.displayRoom, seatPart]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

struct NextCourseSnippetView: View {
    let course: ShortcutCourseItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let course {
                HStack(spacing: 8) {
                    Circle()
                        .fill(CoursePalette.color(forCourseKey: course.courseKey))
                        .frame(width: 8, height: 8)
                    Text(statusText(course))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(course.isInProgress ? .green : .secondary)
                    Spacer()
                    Text(course.periodsText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text(course.name)
                    .font(.headline)
                    .lineLimit(2)

                HStack(spacing: 14) {
                    Label(timeRange(course), systemImage: "clock")
                    if !course.room.isEmpty {
                        Label(course.room, systemImage: "mappin.and.ellipse")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                if !course.teacher.isEmpty {
                    Text(course.teacher)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            } else {
                Label("近期没有课程安排", systemImage: "checkmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            }
        }
        .padding(16)
    }

    private func statusText(_ course: ShortcutCourseItem) -> String {
        if course.isInProgress {
            return "正在上课 · 距下课 \(course.minutesUntilEnd) 分钟"
        }
        if course.minutesUntilStart < 60 {
            return "\(course.minutesUntilStart) 分钟后上课"
        }
        let hours = course.minutesUntilStart / 60
        let mins = course.minutesUntilStart % 60
        if hours < 24 {
            return mins > 0 ? "\(hours) 小时 \(mins) 分钟后上课" : "\(hours) 小时后上课"
        }
        let calendar = ShortcutDataReader.campusCalendar
        let month = calendar.component(.month, from: course.startTime)
        let day = calendar.component(.day, from: course.startTime)
        return "\(month)月\(day)日 \(ShortcutDataReader.clockText(for: course.startTime))"
    }

    private func timeRange(_ course: ShortcutCourseItem) -> String {
        "\(ShortcutDataReader.clockText(for: course.startTime))-\(ShortcutDataReader.clockText(for: course.endTime))"
    }
}

struct ElectricitySnippetView: View {
    let status: ElectricityStatusEntity

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(status.roomName, systemImage: "bolt.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(status.isLowBalance ? .orange : .yellow)
                Spacer()
                if status.refreshedNow {
                    Text("已刷新")
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.green.opacity(0.15), in: Capsule())
                        .foregroundStyle(.green)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(valueText)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(status.isLowBalance ? .orange : .primary)
                if status.balance != nil {
                    Text(status.unit)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                if status.isLowBalance {
                    Text("余额偏低，记得及时充值")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if let updatedAt = status.updatedAt {
                    Text("更新于 \(updatedAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("暂无更新时间")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .padding(16)
    }

    private var valueText: String {
        if let balance = status.balance {
            return String(format: "%.2f", balance)
        }
        return status.balanceText
    }
}

struct NextExamSnippetView: View {
    let exam: ShortcutExamItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let exam {
                HStack {
                    Label("下一场考试", systemImage: "calendar.badge.clock")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CampusFeatureColors.exam)
                    Spacer()
                    if let days = exam.daysUntil {
                        Text(days <= 0 ? "今天" : "\(days) 天后")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(CampusFeatureColors.exam.opacity(0.15), in: Capsule())
                            .foregroundStyle(CampusFeatureColors.exam)
                    }
                }

                Text(exam.courseName)
                    .font(.headline)
                    .lineLimit(2)

                Text(exam.timeText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Label(exam.displayRoom, systemImage: "building.2")
                    if let seat = exam.displaySeat {
                        Label("座位 \(seat)", systemImage: "chair")
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
            } else {
                Label("近期没有考试安排", systemImage: "checkmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            }
        }
        .padding(16)
    }
}
