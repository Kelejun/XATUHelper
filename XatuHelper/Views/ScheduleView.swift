import SwiftUI

/// 日程视图：支持「日程（按天时间线）」与「DDL（跨天待办看板）」两种模式。
/// 不自建 NavigationStack，可被首页 Push、iPad 侧边栏包装，或嵌入课程表 Tab。
struct ScheduleView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(TimetableDisplaySettings.hideRemoteCoursesKey) private var hideRemoteCourses = true

    let embeddedInTimetableTab: Bool

    @State private var displayMode: ScheduleDisplayMode
    @State private var selectedDate: Date
    @State private var now = Date()
    @State private var deadlineFilter: ScheduleItemKind? = nil
    @State private var showsCompletedDeadlines = false
    @State private var showingEditor = false
    @State private var showingChaoxingSync = false
    @State private var editingItem: ScheduleItem?
    @State private var selectedCourseBlock: (week: Int, block: CourseBlock)?
    @State private var dragOffsetX: CGFloat = 0

    private let calendar = ExamRecord.campusCalendar

    init(initialMode: ScheduleDisplayMode = .day, embeddedInTimetableTab: Bool = false) {
        self.embeddedInTimetableTab = embeddedInTimetableTab
        _displayMode = State(initialValue: initialMode)
        _selectedDate = State(initialValue: ExamRecord.campusCalendar.startOfDay(for: Date()))
    }

    private var weekDays: [Date] {
        let monday = Self.mondayOfWeek(containing: selectedDate, in: calendar)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
    }

    private var selectedWeekNumber: Int {
        ScheduleAggregator.weekIndex(of: selectedDate, monday: app.reminderMonday, in: calendar)
    }

    private var isSelectedToday: Bool {
        calendar.isDate(selectedDate, inSameDayAs: now)
    }

    private var activeOccurrences: [CourseOccurrence] {
        app.hasHomeTimetable ? app.reminderOccurrences : []
    }

    private var daySchedule: ScheduleAggregator.DaySchedule {
        ScheduleAggregator.daySchedule(
            for: selectedDate,
            occurrences: activeOccurrences,
            weekOneMonday: app.reminderMonday,
            periodSchedule: app.periodSchedule,
            hideRemoteCourses: hideRemoteCourses,
            officialExams: app.activeOfficialExams,
            items: app.scheduleItems,
            calendar: calendar
        )
    }

    private var deadlineBuckets: [(urgency: ScheduleAggregator.DeadlineUrgency, items: [ScheduleItem])] {
        ScheduleAggregator.deadlineBuckets(
            from: app.scheduleItems,
            filter: deadlineFilter,
            includeCompleted: false,
            now: now,
            calendar: calendar
        )
    }

    private var completedDeadlines: [ScheduleItem] {
        app.scheduleItems
            .filter { item in
                guard item.kind.isDeadlineBased, item.isCompleted else { return false }
                if let filter = deadlineFilter, item.kind != filter { return false }
                return true
            }
            .sorted { ($0.completedAt ?? $0.updatedAt) > ($1.completedAt ?? $1.updatedAt) }
    }

    var body: some View {
        VStack(spacing: 0) {
            modeBar
                .padding(.horizontal, 16)
                .padding(.top, embeddedInTimetableTab ? 8 : 6)
                .padding(.bottom, 8)

            if displayMode == .day {
                weekStrip
                Divider()
                dayContent
            } else {
                deadlineContent
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(embeddedInTimetableTab ? "" : "日程")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if displayMode == .day && !isSelectedToday {
                    Button("今天") {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedDate = calendar.startOfDay(for: Date())
                        }
                    }
                    .font(.subheadline.weight(.medium))
                }
                if !app.isDemoMode {
                    Button {
                        showingChaoxingSync = true
                    } label: {
                        if app.chaoxingSyncing {
                            ProgressView()
                        } else {
                            Image(systemName: chaoxingToolbarIconName)
                                .foregroundStyle(chaoxingToolbarIconTint)
                        }
                    }
                    .accessibilityLabel("学习通同步")
                }
                Button {
                    editingItem = nil
                    showingEditor = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("添加日程")
            }
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now = $0 }
        .onAppear {
            now = Date()
            if app.isChaoxingConnected {
                Task { await app.syncChaoxing(force: false) }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = Date() }
        }
        .sheet(isPresented: $showingChaoxingSync) {
            ChaoxingSyncSheet()
        }
        .sheet(isPresented: $showingEditor) {
            ScheduleItemEditorSheet(
                initialKind: displayMode == .deadlines ? .homework : .event,
                initialDate: selectedDate
            )
            .presentationDetents([.large])
        }
        .sheet(item: $editingItem) { item in
            ScheduleItemEditorSheet(editingItem: item)
                .presentationDetents([.large])
        }
        .sheet(isPresented: Binding(
            get: { selectedCourseBlock != nil },
            set: { if !$0 { selectedCourseBlock = nil } }
        )) {
            if let picked = selectedCourseBlock {
                CourseDetailSheet(
                    selection: TimetableSelection(
                        week: max(1, picked.week),
                        blocks: [picked.block],
                        readOnly: false
                    )
                )
                .presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: - 顶部分段与周历条

    private var modeBar: some View {
        HStack(spacing: 8) {
            Picker("日程模式", selection: $displayMode) {
                ForEach(ScheduleDisplayMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var weekStrip: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    shiftWeek(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("上一周")

                Text(monthAndWeekLabel)
                    .font(.subheadline.weight(.semibold))

                Spacer()

                Button {
                    shiftWeek(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("下一周")
            }
            .padding(.horizontal, 16)

            HStack(spacing: 4) {
                ForEach(weekDays, id: \.self) { day in
                    dayCell(for: day)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            .offset(x: dragOffsetX * 0.25)
            .gesture(
                DragGesture(minimumDistance: 24, coordinateSpace: .local)
                    .onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        dragOffsetX = value.translation.width
                    }
                    .onEnded { value in
                        let horizontal = value.translation.width
                        withAnimation(.easeOut(duration: 0.2)) {
                            dragOffsetX = 0
                            if horizontal < -48 {
                                shiftWeek(by: 1)
                            } else if horizontal > 48 {
                                shiftWeek(by: -1)
                            }
                        }
                    }
            )
        }
        .background(Color(.systemGroupedBackground))
    }

    private func dayCell(for day: Date) -> some View {
        let isSelected = calendar.isDate(day, inSameDayAs: selectedDate)
        let isToday = calendar.isDate(day, inSameDayAs: now)
        let hasDot = ScheduleAggregator.hasActivity(
            on: day,
            occurrences: activeOccurrences,
            weekOneMonday: app.reminderMonday,
            periodSchedule: app.periodSchedule,
            hideRemoteCourses: hideRemoteCourses,
            officialExams: app.activeOfficialExams,
            items: app.scheduleItems,
            calendar: calendar
        )
        let weekday = ScheduleAggregator.isoWeekday(of: day, in: calendar)
        let weekdayTitle = ["一", "二", "三", "四", "五", "六", "日"][max(0, min(6, weekday - 1))]
        let dayNumber = calendar.component(.day, from: day)

        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedDate = calendar.startOfDay(for: day)
            }
        } label: {
            VStack(spacing: 5) {
                Text(weekdayTitle)
                    .font(.caption2)
                    .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)
                Text("\(dayNumber)")
                    .font(.subheadline.weight(isSelected || isToday ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? .white : (isToday ? Color.accentColor : .primary))
                Circle()
                    .fill(hasDot ? (isSelected ? Color.white : Color.accentColor) : Color.clear)
                    .frame(width: 5, height: 5)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.accentColor)
                } else if isToday {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.accentColor.opacity(0.12))
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var monthAndWeekLabel: String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月"
        let monthText = formatter.string(from: selectedDate)
        if app.hasHomeTimetable && TimetableDates.weeks.contains(selectedWeekNumber) {
            return "\(monthText) · 第 \(selectedWeekNumber) 周"
        }
        return monthText
    }

    private func shiftWeek(by delta: Int) {
        guard let next = calendar.date(byAdding: .day, value: delta * 7, to: selectedDate) else { return }
        selectedDate = calendar.startOfDay(for: next)
    }

    // MARK: - 日视图内容

    @ViewBuilder
    private var dayContent: some View {
        let schedule = daySchedule
        if schedule.isEmpty {
            ScrollView {
                ContentUnavailableView {
                    Label("这一天没有安排", systemImage: "sun.horizon")
                } description: {
                    Text("可以点击右上角 + 添加日程、作业或考试安排")
                } actions: {
                    Button {
                        editingItem = nil
                        showingEditor = true
                    } label: {
                        Label("添加安排", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.top, 56)
            }
        } else {
            List {
                if !schedule.pinnedItems.isEmpty {
                    Section("全天与今日截止") {
                        ForEach(schedule.pinnedItems) { item in
                            pinnedItemRow(item)
                                .swipeActions(edge: .trailing) {
                                    Button("删除", role: .destructive) {
                                        app.deleteScheduleItem(id: item.id)
                                    }
                                }
                        }
                    }
                }

                if !schedule.timelineEntries.isEmpty {
                    Section("日程安排") {
                        ForEach(schedule.timelineEntries) { entry in
                            timelineRow(entry)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .refreshable {
                if app.isChaoxingConnected {
                    await app.syncChaoxing(force: true)
                }
            }
        }
    }

    private func pinnedItemRow(_ item: ScheduleItem) -> some View {
        HStack(spacing: 12) {
            if item.kind.supportsCompletion {
                Button {
                    app.toggleScheduleItemCompleted(id: item.id)
                } label: {
                    Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(item.isCompleted ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
            } else {
                Image(systemName: item.kind.systemImage)
                    .font(.subheadline)
                    .foregroundStyle(color(for: item.kind))
                    .frame(width: 24)
            }

            Button {
                editingItem = item
            } label: {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(item.title)
                                .font(.body.weight(.medium))
                                .strikethrough(item.isCompleted)
                                .foregroundStyle(item.isCompleted ? .secondary : .primary)
                            kindBadge(item.kind)
                        }

                        let meta = itemMetadata(item)
                        if !meta.isEmpty {
                            Text(meta)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    if let badge = item.remainingTaskLabel {
                        Text(badge)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.teal)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.teal.opacity(0.12), in: Capsule())
                    } else if let deadline = item.resolvedDeadline {
                        Text(hmText(deadline))
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(deadline < now && !item.isCompleted ? .red : .secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func timelineRow(_ entry: ScheduleAggregator.DayEntry) -> some View {
        switch entry {
        case .course(let block, let start, let end):
            let active = start <= now && now < end
            let tint = CoursePalette.color(for: block)
            Button {
                selectedCourseBlock = (week: selectedWeekNumber, block: block)
            } label: {
                timelineCard(
                    startText: hmText(start),
                    endText: hmText(end),
                    accent: tint,
                    highlighted: active
                ) {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(block.name)
                                .font(.headline)
                            let detailParts = [
                                block.periodText,
                                block.room.isEmpty ? nil : block.shortRoom,
                                block.teacher.isEmpty ? nil : block.teacher
                            ].compactMap { $0 }
                            Text(detailParts.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if active {
                            statusPill("进行中", tint: tint)
                        }
                    }
                }
            }
            .buttonStyle(.plain)

        case .officialExam(let exam, let start, let end):
            let active = end.map { start <= now && now < $0 } ?? false
            timelineCard(
                startText: hmText(start),
                endText: end.map(hmText) ?? "",
                accent: CampusFeatureColors.exam,
                highlighted: active
            ) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(exam.course.isEmpty ? exam.name : exam.course)
                                .font(.headline)
                            pill("考试", tint: CampusFeatureColors.exam)
                        }
                        let loc = [
                            exam.room.isEmpty ? nil : exam.room,
                            exam.seat.isEmpty ? nil : "座位 \(exam.seat)"
                        ].compactMap { $0 }.joined(separator: " · ")
                        if !loc.isEmpty {
                            Text(loc)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if active {
                        statusPill("进行中", tint: CampusFeatureColors.exam)
                    }
                }
            }

        case .item(let item):
            let start = item.startDate ?? item.resolvedDeadline ?? selectedDate
            let end = item.endDate ?? item.resolvedDeadline
            let active = !item.isCompleted && (end.map { start <= now && now < $0 } ?? false)
            let accent = color(for: item.kind)
            timelineCard(
                startText: hmText(start),
                endText: end.map(hmText) ?? "",
                accent: accent,
                highlighted: active
            ) {
                HStack(alignment: .top, spacing: 8) {
                    if item.kind.supportsCompletion {
                        Button {
                            app.toggleScheduleItemCompleted(id: item.id)
                        } label: {
                            Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(item.isCompleted ? accent : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        editingItem = item
                    } label: {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(item.title)
                                        .font(.headline)
                                        .strikethrough(item.isCompleted)
                                        .foregroundStyle(item.isCompleted ? .secondary : .primary)
                                    kindBadge(item.kind)
                                }
                                let meta = itemMetadata(item)
                                if !meta.isEmpty {
                                    Text(meta)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                            if active {
                                statusPill("进行中", tint: accent)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .swipeActions(edge: .trailing) {
                Button("删除", role: .destructive) {
                    app.deleteScheduleItem(id: item.id)
                }
            }
        }
    }

    private func timelineCard<Content: View>(
        startText: String,
        endText: String,
        accent: Color,
        highlighted: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(startText)
                    .font(.subheadline.weight(.semibold))
                if !endText.isEmpty && endText != startText {
                    Text(endText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .frame(width: 48, alignment: .leading)

            content()
                .padding(.leading, 12)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(accent)
                        .frame(width: 3)
                }
        }
        .padding(.vertical, 4)
        .listRowBackground(
            highlighted
                ? accent.opacity(0.10)
                : Color(.secondarySystemGroupedBackground)
        )
    }

    // MARK: - DDL 看板内容

    private var deadlineContent: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(title: "全部", kind: nil)
                    filterChip(title: "作业", kind: .homework)
                    filterChip(title: "线上考试", kind: .onlineExam)
                    filterChip(title: "线上学习", kind: .onlineStudy)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }

            if deadlineBuckets.isEmpty && completedDeadlines.isEmpty {
                ScrollView {
                    if let bannerMessage = chaoxingBannerMessage {
                        chaoxingStatusBanner(bannerMessage)
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                    }
                    ContentUnavailableView {
                        Label("暂无待办 DDL", systemImage: "checkmark.seal")
                    } description: {
                        Text("点击右上角 + 添加作业、线上考试或线上学习截止提醒")
                    } actions: {
                        Button {
                            editingItem = nil
                            showingEditor = true
                        } label: {
                            Label("添加 DDL", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)

                        if !app.isDemoMode && !app.isChaoxingConnected {
                            Button {
                                showingChaoxingSync = true
                            } label: {
                                Label("连接学习通同步", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.top, 56)
                }
            } else {
                List {
                    if let bannerMessage = chaoxingBannerMessage {
                        Section {
                            chaoxingStatusBannerRow(bannerMessage)
                        }
                    }
                    ForEach(deadlineBuckets, id: \.urgency.id) { bucket in
                        Section {
                            ForEach(bucket.items) { item in
                                deadlineRow(item)
                            }
                        } header: {
                            HStack {
                                Text(bucket.urgency.title)
                                Spacer()
                                Text("\(bucket.items.count)")
                                    .monospacedDigit()
                            }
                            .textCase(nil)
                        }
                    }

                    if !completedDeadlines.isEmpty {
                        Section {
                            DisclosureGroup(isExpanded: $showsCompletedDeadlines) {
                                ForEach(completedDeadlines) { item in
                                    deadlineRow(item)
                                }
                            } label: {
                                HStack {
                                    Text("已完成")
                                    Spacer()
                                    Text("\(completedDeadlines.count)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .tint(.secondary)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .refreshable {
                    if app.isChaoxingConnected {
                        await app.syncChaoxing(force: true)
                    }
                }
            }
        }
    }

    private func filterChip(title: String, kind: ScheduleItemKind?) -> some View {
        let selected = deadlineFilter == kind
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                deadlineFilter = kind
            }
        } label: {
            Text(title)
                .font(.caption.weight(selected ? .semibold : .regular))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(selected ? .white : .primary)
                .background(
                    selected ? Color.accentColor : Color(.secondarySystemGroupedBackground),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    private func deadlineRow(_ item: ScheduleItem) -> some View {
        HStack(spacing: 12) {
            Button {
                app.toggleScheduleItemCompleted(id: item.id)
            } label: {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.isCompleted ? Color.accentColor : color(for: item.kind))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                editingItem = item
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(item.title)
                            .font(.body.weight(.medium))
                            .strikethrough(item.isCompleted)
                            .foregroundStyle(item.isCompleted ? .secondary : .primary)
                        kindBadge(item.kind)
                        if item.source == .chaoxing {
                            pill(item.remoteStatusText == "待批阅" ? "待批阅" : "学习通", tint: .indigo)
                        }
                    }

                    HStack(spacing: 8) {
                        if !item.courseName.isEmpty {
                            Text(item.courseName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if let taskBadge = item.remainingTaskLabel {
                            Text(taskBadge)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.teal)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.teal.opacity(0.12), in: Capsule())
                        }
                    }

                    if let deadline = item.resolvedDeadline {
                        HStack(spacing: 8) {
                            Text(dateTimeText(deadline))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            Spacer(minLength: 8)
                            if !item.isCompleted {
                                countdownBadge(for: deadline)
                            }
                        }
                    } else {
                        Text("未设截止时间")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 3)
        .swipeActions(edge: .trailing) {
            Button("删除", role: .destructive) {
                app.deleteScheduleItem(id: item.id)
            }
        }
    }

    // MARK: - 辅助视觉与格式化

    private func kindBadge(_ kind: ScheduleItemKind) -> some View {
        pill(kind.shortLabel, tint: color(for: kind))
    }

    private func pill(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.14), in: Capsule())
    }

    private func statusPill(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.15), in: Capsule())
            .fixedSize()
    }

    private func countdownBadge(for deadline: Date) -> some View {
        let diff = deadline.timeIntervalSince(now)
        let text: String
        let tint: Color
        if diff < 0 {
            let hours = max(1, Int(-diff / 3600))
            text = hours >= 24 ? "已逾期 \(hours / 24) 天" : "已逾期 \(hours) 小时"
            tint = .red
        } else if diff < 3600 {
            let mins = max(1, Int(diff / 60))
            text = "还剩 \(mins) 分钟"
            tint = .orange
        } else if diff < 24 * 3600 {
            let hours = max(1, Int(diff / 3600))
            text = "还剩 \(hours) 小时"
            tint = .orange
        } else {
            let days = calendar.dateComponents(
                [.day],
                from: calendar.startOfDay(for: now),
                to: calendar.startOfDay(for: deadline)
            ).day ?? 1
            text = days == 1 ? "明天截止" : "还剩 \(days) 天"
            tint = days <= 3 ? .orange : .secondary
        }
        return Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
    }

    private func color(for kind: ScheduleItemKind) -> Color {
        switch kind {
        case .event: return .blue
        case .homework: return .orange
        case .customExam, .onlineExam: return CampusFeatureColors.exam
        case .onlineStudy: return .teal
        }
    }

    private func itemMetadata(_ item: ScheduleItem) -> String {
        var parts: [String] = []
        if !item.courseName.isEmpty { parts.append(item.courseName) }
        if !item.location.isEmpty { parts.append(item.location) }
        if item.kind == .customExam && !item.seat.isEmpty { parts.append("座位 \(item.seat)") }
        if let mins = item.durationMinutes, mins > 0 { parts.append("限时 \(mins) 分钟") }
        if item.kind == .onlineExam, let deadline = item.resolvedDeadline, item.startDate != nil {
            parts.append("\(hmText(deadline)) 截止")
        }
        if !item.note.isEmpty { parts.append(item.note) }
        return parts.joined(separator: " · ")
    }

    private var chaoxingToolbarIconName: String {
        if app.chaoxingAuthExpired { return "exclamationmark.icloud" }
        if app.isChaoxingConnected { return "arrow.triangle.2.circlepath.icloud" }
        return "icloud.and.arrow.down"
    }

    private var chaoxingToolbarIconTint: Color {
        if app.chaoxingAuthExpired { return .orange }
        if app.isChaoxingConnected { return .accentColor }
        return .primary
    }

    private var chaoxingBannerMessage: String? {
        if app.chaoxingAuthExpired {
            return "学习通登录态已失效，点击重新登录"
        }
        if let err = app.chaoxingError, !err.isEmpty {
            return "学习通同步提示：\(err)"
        }
        return nil
    }

    private func chaoxingStatusBanner(_ message: String) -> some View {
        Button {
            showingChaoxingSync = true
        } label: {
            chaoxingStatusBannerRow(message)
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private func chaoxingStatusBannerRow(_ message: String) -> some View {
        Button {
            showingChaoxingSync = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: app.chaoxingAuthExpired ? "exclamationmark.triangle.fill" : "info.circle.fill")
                    .foregroundStyle(app.chaoxingAuthExpired ? .orange : .secondary)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    private func hmText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func dateTimeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEE HH:mm"
        return formatter.string(from: date)
    }

    private static func mondayOfWeek(containing date: Date, in calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        let weekday = ScheduleAggregator.isoWeekday(of: start, in: calendar)
        return calendar.date(byAdding: .day, value: -(weekday - 1), to: start) ?? start
    }
}
