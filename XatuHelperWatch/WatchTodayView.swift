import SwiftUI

struct WatchTodayTab: View {
    @EnvironmentObject private var receiver: WatchReceiver
    let snapshot: WatchSnapshot
    let now: Date
    let navigateToPage: (WatchPage) -> Void

    private var currentLesson: WatchSnapshot.Lesson? { snapshot.currentLesson(at: now) }
    private var nextLesson: WatchSnapshot.Lesson? { snapshot.nextHomeLesson(at: now) }
    private var focusEvent: WatchSnapshot.ScheduleEntry? {
        guard currentLesson == nil, nextLesson == nil else { return nil }
        return snapshot.currentOrNextTodayEvent(at: now)
    }

    private var ambientTint: Color {
        if let lesson = currentLesson ?? nextLesson {
            return CampusCourseColors.color(index: lesson.colorIndex)
        }
        if let event = focusEvent {
            return event.kind.tint
        }
        return WatchPalette.brandBlue
    }

    var body: some View {
        let todaySchedule = snapshot.daySchedule(on: now)
        let nextDay = snapshot.nextActiveDay(after: now)
        let nextDaySchedule = nextDay.map { snapshot.daySchedule(on: $0) }
        let examPlacement = snapshot.homeExam(at: now)
        let urgentSummary = snapshot.urgentDeadlineSummary(at: now)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    metaHeader

                    if case let .aboveCourses(upcoming) = examPlacement {
                        examBanner(upcoming)
                    }

                    if urgentSummary.overdue > 0 || urgentSummary.urgent > 0 {
                        urgentTodoBanner(overdue: urgentSummary.overdue, urgent: urgentSummary.urgent)
                    }

                    focusSection

                    if case let .belowCourses(upcoming) = examPlacement {
                        examBanner(upcoming)
                    } else if examPlacement == nil, currentLesson != nil, let nextLesson {
                        nextLessonCompactRow(nextLesson)
                    }

                    todayScheduleSection(todaySchedule)

                    if let nextDay, let nextDaySchedule, !nextDaySchedule.isEmpty {
                        upcomingDaySection(day: nextDay, schedule: nextDaySchedule)
                    }

                    if !snapshot.upcomingActiveDays(from: now, horizonDays: 14, limit: 10).isEmpty {
                        NavigationLink {
                            WatchMultiDayScheduleView(snapshot: snapshot, now: now)
                        } label: {
                            HStack {
                                Label("更多日程", systemImage: "calendar")
                                    .font(.caption.weight(.semibold))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .watchCard(tint: WatchPalette.brandBlue, cornerRadius: 14, emphasis: 0.14)
                        }
                        .buttonStyle(.plain)
                    }

                    WatchSyncFooter(
                        title: "课表更新",
                        date: snapshot.timetableUpdatedAt ?? snapshot.scheduleUpdatedAt,
                        pendingSync: receiver.hasPendingTodoSync
                    )
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
            }
            .navigationTitle(CampusGreeting.text(at: now))
            .toolbarTitleDisplayMode(.inline)
            .watchAmbientBackground(ambientTint)
            .navigationDestination(for: WatchSnapshot.Lesson.self) { lesson in
                WatchLessonDetailView(lesson: lesson)
            }
            .navigationDestination(for: WatchSnapshot.ScheduleEntry.self) { entry in
                WatchScheduleDetailView(entry: entry, now: now)
            }
        }
    }

    private var metaHeader: some View {
        let week = snapshot.week(at: now)
        return HStack(spacing: 6) {
            Text(WatchSnapshot.format(now, "M月d日 EEE"))
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            WatchStatusPill(
                text: week > 0 ? "第\(week)周" : "未开学",
                tint: week > 0 ? ambientTint : .secondary
            )
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private var focusSection: some View {
        if let lesson = currentLesson ?? nextLesson {
            NavigationLink(value: lesson) {
                focusCourseCard(lesson, isCurrent: currentLesson != nil)
            }
            .buttonStyle(.plain)
        } else if let event = focusEvent {
            NavigationLink(value: event) {
                focusEventCard(event)
            }
            .buttonStyle(.plain)
        } else {
            WatchEmptyStateCard(
                icon: snapshot.timetableUpdatedAt == nil ? "arrow.down.circle" : "sun.max.fill",
                tint: snapshot.timetableUpdatedAt == nil ? .cyan : WatchPalette.brandBlue,
                title: snapshot.timetableUpdatedAt == nil ? "课表尚未同步" : "今明两天暂无课程",
                subtitle: snapshot.timetableUpdatedAt == nil ? "在手机端加载课表后自动同步" : "留点时间给自己"
            )
        }
    }

    private func focusCourseCard(_ lesson: WatchSnapshot.Lesson, isCurrent: Bool) -> some View {
        let tint = CampusCourseColors.color(index: lesson.colorIndex)
        let isToday = WatchSnapshot.campusCalendar.isDate(lesson.start, inSameDayAs: now)
        let statusText = isCurrent ? "正在上课" : (isToday ? "下一节课" : "\(WatchSnapshot.dayLabel(lesson.start, relativeTo: now))的课")

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 4) {
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(statusText)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
                Spacer(minLength: 4)
                Text(lesson.periods)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Text(lesson.name)
                .font(.title3.bold())
                .foregroundStyle(.primary)
                .lineLimit(3)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 3) {
                Label(lesson.room.isEmpty ? "教室待定" : lesson.room, systemImage: "location.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text("\(WatchSnapshot.clock(lesson.start))–\(WatchSnapshot.clock(lesson.end))")
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(tint)
            }
        }
        .padding(12)
        .watchCard(tint: tint, cornerRadius: 16, emphasis: 0.24)
        .accessibilityElement(children: .combine)
    }

    private func focusEventCard(_ entry: WatchSnapshot.ScheduleEntry) -> some View {
        let tint = entry.kind.tint
        let isActive = entry.startDate.map { $0 <= now } ?? false
        let timeText: String = {
            guard let start = entry.startDate else { return "全天日程" }
            if let end = entry.endDate, end > start {
                return "\(WatchSnapshot.clock(start))–\(WatchSnapshot.clock(end))"
            }
            return WatchSnapshot.clock(start)
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: entry.kind.systemImage)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                Text(isActive ? "正在进行" : "即将开始")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
                Spacer(minLength: 4)
                Text(entry.typeLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Text(entry.title)
                .font(.title3.bold())
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            HStack(spacing: 6) {
                Text(timeText)
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .foregroundStyle(tint)
                if let location = entry.displayLocation {
                    Text("· \(location)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .watchCard(tint: tint, cornerRadius: 16, emphasis: 0.22)
        .accessibilityElement(children: .combine)
    }

    private func nextLessonCompactRow(_ lesson: WatchSnapshot.Lesson) -> some View {
        let tint = CampusCourseColors.color(index: lesson.colorIndex)
        let prefix = WatchSnapshot.campusCalendar.isDate(lesson.start, inSameDayAs: now)
            ? ""
            : "\(WatchSnapshot.dayLabel(lesson.start, relativeTo: now)) "
        return NavigationLink(value: lesson) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("随后")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Text("\(prefix)\(WatchSnapshot.clock(lesson.start))")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(tint)
                }
                Text("\(lesson.name) · \(lesson.room.isEmpty ? "教室待定" : lesson.room)")
                    .font(.caption.weight(.semibold))
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .watchCard(tint: tint, cornerRadius: 14, emphasis: 0.14)
        }
        .buttonStyle(.plain)
    }

    private func examBanner(_ exam: WatchSnapshot.Exam) -> some View {
        let isToday = WatchSnapshot.campusCalendar.isDate(exam.start, inSameDayAs: now)
        let title = isToday ? "今日考试" : "\(WatchSnapshot.dayLabel(exam.start, relativeTo: now))考试"
        let seat = exam.displaySeat.map { "座位 \($0)" }
        let meta = [exam.displayRoom, seat].compactMap { $0 }.joined(separator: " · ")

        return Button {
            navigateToPage(.exams)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: "pencil.and.list.clipboard")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(WatchPalette.exam)
                    Text(title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(WatchPalette.exam)
                    Spacer(minLength: 4)
                    if !exam.time.isEmpty {
                        Text(exam.time)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                Text("\(exam.name) · \(meta)")
                    .font(.caption.weight(.semibold))
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .watchCard(tint: WatchPalette.exam, cornerRadius: 14, emphasis: 0.22)
        }
        .buttonStyle(.plain)
    }

    private func urgentTodoBanner(overdue: Int, urgent: Int) -> some View {
        let tint: Color = overdue > 0 ? .red : .orange
        let label = overdue > 0 ? "\(overdue) 项待办已逾期" : "\(urgent) 项待办临近"
        return Button {
            navigateToPage(.todos)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: overdue > 0 ? "exclamationmark.circle.fill" : "checklist")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text(label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .watchCard(tint: tint, cornerRadius: 14, emphasis: 0.20)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func todayScheduleSection(_ schedule: WatchSnapshot.DaySchedule) -> some View {
        WatchSectionHeader(
            title: "今日日程",
            systemImage: "calendar.day.timeline.left",
            tint: WatchPalette.brandBlue,
            trailing: schedule.isEmpty ? nil : "\(schedule.totalCount) 项"
        )

        if schedule.isEmpty {
            Text(snapshot.timetableUpdatedAt == nil ? "等待手机同步日程" : "今天没有更多安排")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .watchCard(cornerRadius: 14, emphasis: 0.08)
        } else {
            ForEach(schedule.pinnedItems) { item in
                WatchScheduleEntryRow(
                    entry: item,
                    now: now,
                    secondaryLabel: item.isAllDay ? "全天" : "无时段",
                    onToggleComplete: item.kind.supportsCompletion ? {
                        receiver.setScheduleCompleted(id: item.id, isCompleted: !item.isCompleted)
                    } : nil
                )
            }
            ForEach(schedule.timelineItems) { item in
                timelineRow(item, isEnded: item.isEnded(at: now))
            }
        }
    }

    @ViewBuilder
    private func upcomingDaySection(day: Date, schedule: WatchSnapshot.DaySchedule) -> some View {
        WatchSectionHeader(
            title: WatchSnapshot.scheduleDayTitle(for: day, relativeTo: now),
            systemImage: "arrow.forward.circle",
            tint: .cyan,
            trailing: WatchSnapshot.format(day, "M/d")
        )

        ForEach(schedule.pinnedItems.prefix(2)) { item in
            WatchScheduleEntryRow(
                entry: item,
                now: now,
                secondaryLabel: item.isAllDay ? "全天" : "无时段",
                onToggleComplete: item.kind.supportsCompletion ? {
                    receiver.setScheduleCompleted(id: item.id, isCompleted: !item.isCompleted)
                } : nil
            )
        }
        ForEach(schedule.timelineItems.prefix(4)) { item in
            timelineRow(item, isEnded: false)
        }
    }

    @ViewBuilder
    private func timelineRow(_ item: WatchSnapshot.DayTimelineItem, isEnded: Bool) -> some View {
        switch item {
        case .lesson(let lesson):
            let tint = CampusCourseColors.color(index: lesson.colorIndex)
            let isOngoing = lesson.start <= now && now < lesson.end
            NavigationLink(value: lesson) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text("\(WatchSnapshot.clock(lesson.start))–\(WatchSnapshot.clock(lesson.end))")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(tint)
                            Spacer(minLength: 2)
                            if isOngoing {
                                WatchStatusPill(text: "上课中", tint: tint)
                            }
                        }
                        Text(lesson.name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                        Text(lesson.room.isEmpty ? "教室待定" : lesson.room)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .watchCard(tint: tint, cornerRadius: 14, emphasis: isOngoing ? 0.28 : 0.14)
            }
            .buttonStyle(.plain)
            .opacity(isEnded ? 0.52 : 1)

        case .exam(let exam):
            Button {
                navigateToPage(.exams)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: "pencil.and.list.clipboard")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(WatchPalette.exam)
                        Text(exam.time.isEmpty ? "考试" : exam.time)
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(WatchPalette.exam)
                        Spacer(minLength: 2)
                        WatchStatusPill(text: exam.isOnline == true ? "线上考" : "考试", tint: WatchPalette.exam)
                    }
                    Text(exam.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text([exam.displayRoom, exam.displaySeat.map { "座位 \($0)" }].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .watchCard(tint: WatchPalette.exam, cornerRadius: 14, emphasis: 0.18)
            }
            .buttonStyle(.plain)
            .opacity(isEnded ? 0.52 : 1)

        case .schedule(let entry, let sortDate, let endDate, let secondaryLabel):
            let timeLabel: String = {
                if let secondaryLabel {
                    return "\(WatchSnapshot.clock(sortDate)) \(secondaryLabel)"
                }
                if let endDate, endDate > sortDate {
                    return "\(WatchSnapshot.clock(sortDate))–\(WatchSnapshot.clock(endDate))"
                }
                return WatchSnapshot.clock(sortDate)
            }()
            WatchScheduleEntryRow(
                entry: entry,
                now: now,
                secondaryLabel: timeLabel,
                onToggleComplete: entry.kind.supportsCompletion ? {
                    receiver.setScheduleCompleted(id: entry.id, isCompleted: !entry.isCompleted)
                } : nil
            )
            .opacity(isEnded ? 0.55 : 1)
        }
    }
}

struct WatchScheduleEntryRow: View {
    let entry: WatchSnapshot.ScheduleEntry
    let now: Date
    let secondaryLabel: String
    let onToggleComplete: (() -> Void)?

    var body: some View {
        let tint = entry.kind.tint
        HStack(spacing: 4) {
            if let onToggleComplete {
                WatchTodoCheckButton(isCompleted: entry.isCompleted, tint: tint, onToggle: onToggleComplete)
                    .padding(.leading, -4)
            }

            NavigationLink(value: entry) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        if onToggleComplete == nil {
                            Image(systemName: entry.kind.systemImage)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(tint)
                        }
                        Text(secondaryLabel)
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(entry.isCompleted ? .secondary : tint)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Text(entry.typeLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Text(entry.title)
                        .font(.subheadline.weight(.semibold))
                        .strikethrough(entry.isCompleted)
                        .foregroundStyle(entry.isCompleted ? .secondary : .primary)
                        .lineLimit(2)

                    let meta = [entry.displayCourseName, entry.displayLocation, entry.remainingTaskLabel]
                        .compactMap { $0 }
                        .joined(separator: " · ")
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, onToggleComplete == nil ? 11 : 8)
        .padding(.vertical, 8)
        .watchCard(tint: entry.isCompleted ? nil : tint, cornerRadius: 14, emphasis: 0.14)
    }
}

struct WatchMultiDayScheduleView: View {
    @EnvironmentObject private var receiver: WatchReceiver
    let snapshot: WatchSnapshot
    let now: Date

    var body: some View {
        let days = snapshot.upcomingActiveDays(from: now, horizonDays: 14, limit: 10)

        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if days.isEmpty {
                    WatchEmptyStateCard(
                        icon: "calendar",
                        tint: WatchPalette.brandBlue,
                        title: "未来 14 天暂无安排",
                        subtitle: snapshot.timetableUpdatedAt == nil ? "打开 iPhone 同步课表与日程" : "好好享受这段空闲时间"
                    )
                } else {
                    ForEach(days, id: \.self) { day in
                        let schedule = snapshot.daySchedule(on: day)
                        WatchSectionHeader(
                            title: WatchSnapshot.scheduleDayTitle(for: day, relativeTo: now),
                            systemImage: "calendar",
                            tint: WatchSnapshot.campusCalendar.isDate(day, inSameDayAs: now) ? WatchPalette.brandBlue : .cyan,
                            trailing: WatchSnapshot.format(day, "M月d日 EEE")
                        )

                        ForEach(schedule.pinnedItems) { item in
                            WatchScheduleEntryRow(
                                entry: item,
                                now: now,
                                secondaryLabel: item.isAllDay ? "全天" : "无时段",
                                onToggleComplete: item.kind.supportsCompletion ? {
                                    receiver.setScheduleCompleted(id: item.id, isCompleted: !item.isCompleted)
                                } : nil
                            )
                        }
                        ForEach(schedule.timelineItems) { item in
                            compactTimelineRow(item)
                        }
                    }
                }

                if !snapshot.semester.isEmpty {
                    Text(snapshot.semester)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 8)
        }
        .navigationTitle("未来日程")
        .toolbarTitleDisplayMode(.inline)
        .watchAmbientBackground(WatchPalette.brandBlue)
    }

    @ViewBuilder
    private func compactTimelineRow(_ item: WatchSnapshot.DayTimelineItem) -> some View {
        switch item {
        case .lesson(let lesson):
            let tint = CampusCourseColors.color(index: lesson.colorIndex)
            NavigationLink(value: lesson) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(WatchSnapshot.clock(lesson.start))–\(WatchSnapshot.clock(lesson.end))")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(tint)
                    Text(lesson.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text(lesson.room.isEmpty ? "教室待定" : lesson.room)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .watchCard(tint: tint, cornerRadius: 14, emphasis: 0.14)
            }
            .buttonStyle(.plain)

        case .exam(let exam):
            VStack(alignment: .leading, spacing: 2) {
                Text(exam.time.isEmpty ? "考试" : exam.time)
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(WatchPalette.exam)
                Text(exam.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Text(exam.displayRoom)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .watchCard(tint: WatchPalette.exam, cornerRadius: 14, emphasis: 0.16)

        case .schedule(let entry, let sortDate, let endDate, let secondaryLabel):
            let label = secondaryLabel.map { "\(WatchSnapshot.clock(sortDate)) \($0)" }
                ?? (endDate.map { $0 > sortDate ? "\(WatchSnapshot.clock(sortDate))–\(WatchSnapshot.clock($0))" : WatchSnapshot.clock(sortDate) } ?? WatchSnapshot.clock(sortDate))
            WatchScheduleEntryRow(
                entry: entry,
                now: now,
                secondaryLabel: label,
                onToggleComplete: entry.kind.supportsCompletion ? {
                    receiver.setScheduleCompleted(id: entry.id, isCompleted: !entry.isCompleted)
                } : nil
            )
        }
    }
}

struct WatchLessonDetailView: View {
    let lesson: WatchSnapshot.Lesson

    var body: some View {
        let tint = CampusCourseColors.color(index: lesson.colorIndex)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    WatchStatusPill(text: lesson.periods, tint: tint)
                    Text(lesson.name)
                        .font(.title3.bold())
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .watchCard(tint: tint, cornerRadius: 16, emphasis: 0.22)

                VStack(alignment: .leading, spacing: 8) {
                    detailRow(
                        icon: "location.fill",
                        tint: tint,
                        title: lesson.fullRoom.isEmpty ? (lesson.room.isEmpty ? "教室待定" : lesson.room) : lesson.fullRoom
                    )
                    detailRow(
                        icon: "clock.fill",
                        tint: tint,
                        title: "\(WatchSnapshot.format(lesson.start, "M月d日 EEEE"))\n\(WatchSnapshot.clock(lesson.start))–\(WatchSnapshot.clock(lesson.end))"
                    )
                    if !lesson.teacher.isEmpty {
                        detailRow(icon: "person.fill", tint: tint, title: lesson.teacher)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .watchCard(cornerRadius: 16, emphasis: 0.08)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 8)
        }
        .navigationTitle("课程详情")
        .toolbarTitleDisplayMode(.inline)
        .watchAmbientBackground(tint)
    }

    private func detailRow(icon: String, tint: Color, title: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 14)
            Text(title)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct WatchScheduleDetailView: View {
    @EnvironmentObject private var receiver: WatchReceiver
    let entry: WatchSnapshot.ScheduleEntry
    let now: Date

    private var liveEntry: WatchSnapshot.ScheduleEntry {
        receiver.snapshot.resolvedScheduleEntries.first(where: { $0.id == entry.id }) ?? entry
    }

    var body: some View {
        let item = liveEntry
        let tint = item.kind.tint
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 4) {
                        WatchStatusPill(text: item.typeLabel, tint: tint, systemImage: item.kind.systemImage)
                        if item.isFromChaoxing {
                            WatchStatusPill(text: "学习通", tint: .teal)
                        }
                    }
                    Text(item.title)
                        .font(.title3.bold())
                        .strikethrough(item.isCompleted)
                        .fixedSize(horizontal: false, vertical: true)
                    if let course = item.displayCourseName {
                        Text(course)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .watchCard(tint: tint, cornerRadius: 16, emphasis: 0.22)

                VStack(alignment: .leading, spacing: 8) {
                    if let ddl = item.deadline {
                        detailRow(
                            icon: "clock.badge.exclamationmark",
                            tint: ddl < now && !item.isCompleted ? .red : tint,
                            title: "截止：\(WatchSnapshot.format(ddl, "M月d日 EEEE HH:mm"))\n（\(WatchSnapshot.deadlineRelativeText(ddl, relativeTo: now))）"
                        )
                    }
                    if let start = item.startDate {
                        let rangeText: String = {
                            if item.isAllDay {
                                return WatchSnapshot.format(start, "M月d日 EEEE") + "（全天）"
                            }
                            if let end = item.endDate, end > start {
                                if WatchSnapshot.campusCalendar.isDate(start, inSameDayAs: end) {
                                    return "\(WatchSnapshot.format(start, "M月d日 EEEE"))\n\(WatchSnapshot.clock(start))–\(WatchSnapshot.clock(end))"
                                }
                                return "\(WatchSnapshot.format(start, "M/d HH:mm")) – \(WatchSnapshot.format(end, "M/d HH:mm"))"
                            }
                            return WatchSnapshot.format(start, "M月d日 EEEE HH:mm")
                        }()
                        detailRow(icon: "calendar", tint: tint, title: rangeText)
                    }
                    if let location = item.displayLocation {
                        detailRow(icon: "location.fill", tint: tint, title: location)
                    }
                    if let seat = item.displaySeat {
                        detailRow(icon: "chair.fill", tint: tint, title: "座位 \(seat)")
                    }
                    if let duration = item.durationMinutes, duration > 0 {
                        detailRow(icon: "timer", tint: tint, title: "限时 \(duration) 分钟")
                    }
                    if let taskLabel = item.remainingTaskLabel {
                        detailRow(icon: "play.rectangle.fill", tint: .teal, title: taskLabel)
                    }
                    if let note = item.displayNote {
                        detailRow(icon: "note.text", tint: .secondary, title: note)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .watchCard(cornerRadius: 16, emphasis: 0.08)

                if item.kind.supportsCompletion {
                    Button {
                        WKInterfaceDevice.current().play(item.isCompleted ? .click : .success)
                        receiver.setScheduleCompleted(id: item.id, isCompleted: !item.isCompleted)
                    } label: {
                        Label(
                            item.isCompleted ? "恢复为未完成" : "标记已完成",
                            systemImage: item.isCompleted ? "arrow.uturn.backward.circle.fill" : "checkmark.circle.fill"
                        )
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(item.isCompleted ? .secondary : tint)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 8)
        }
        .navigationTitle(item.kind.label)
        .toolbarTitleDisplayMode(.inline)
        .watchAmbientBackground(tint)
    }

    private func detailRow(icon: String, tint: Color, title: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 14)
            Text(title)
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
