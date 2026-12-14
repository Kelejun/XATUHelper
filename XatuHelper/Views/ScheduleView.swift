import SwiftUI
import UIKit

/// 日程视图：支持「日程（连续多日时间线）」与「DDL（跨天待办看板）」两种模式。
/// 不自建 NavigationStack，可被首页 Push、iPad 侧边栏包装，或嵌入课程表 Tab。
struct ScheduleView: View {
    private static let hubModeStorageKey = "scheduleHubDisplayMode"

    @EnvironmentObject private var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(TimetableDisplaySettings.hideRemoteCoursesKey) private var hideRemoteCourses = true
    @AppStorage(ScheduleView.hubModeStorageKey) private var persistedHubMode: ScheduleDisplayMode = .day

    let embeddedInTimetableTab: Bool
    var showsToolbar: Bool = true
    var isActiveInHub: Bool = true

    @State private var displayMode: ScheduleDisplayMode
    @State private var anchorDate: Date
    @State private var selectedDate: Date
    @State private var now = Date()
    @State private var deadlineFilter: ScheduleItemKind? = nil
    @State private var showsCompletedDeadlines = false
    @State private var showingEditor = false
    @State private var editorInitialDate: Date
    @State private var showingChaoxingSync = false
    @State private var editingItem: ScheduleItem?
    @State private var selectedCourseBlock: (week: Int, block: CourseBlock)?

    // 周历分页与多日垂直无限滚动状态
    @State private var visibleWeekOffset: Int? = 0
    @State private var weekRangeLower: Int = -104
    @State private var weekRangeUpper: Int = 104
    @State private var dayRangeLower: Int = -90
    @State private var dayRangeUpper: Int = 180
    @State private var scrolledDayOffset: Int? = 0
    @State private var scrollToDayRequest: ScrollToDayRequest?
    @State private var isProgrammaticDayScroll = false
    @State private var programmaticScrollResetTask: Task<Void, Never>?
    @State private var programmaticWeekTarget: Int? = nil
    @State private var programmaticWeekResetTask: Task<Void, Never>?

    // DDL 完成动效缓冲状态
    @State private var pendingToggleIDs: Set<String> = []
    @State private var pendingToggleTasks: [String: Task<Void, Never>] = [:]

    private struct ScrollToDayRequest: Equatable {
        let id = UUID()
        let offset: Int
        let animated: Bool
    }

    private let calendar = ExamRecord.campusCalendar

    init(
        initialMode: ScheduleDisplayMode = .day,
        embeddedInTimetableTab: Bool = false,
        showsToolbar: Bool = true,
        isActiveInHub: Bool = true
    ) {
        self.embeddedInTimetableTab = embeddedInTimetableTab
        self.showsToolbar = showsToolbar
        self.isActiveInHub = isActiveInHub

        let resolvedMode: ScheduleDisplayMode
        if embeddedInTimetableTab,
           let raw = UserDefaults.standard.string(forKey: Self.hubModeStorageKey),
           let saved = ScheduleDisplayMode(rawValue: raw) {
            resolvedMode = saved
        } else {
            resolvedMode = initialMode
        }
        _displayMode = State(initialValue: resolvedMode)

        let todayStart = ExamRecord.campusCalendar.startOfDay(for: Date())
        _anchorDate = State(initialValue: todayStart)
        _selectedDate = State(initialValue: todayStart)
        _editorInitialDate = State(initialValue: todayStart)
    }

    private var anchorMonday: Date {
        Self.mondayOfWeek(containing: anchorDate, in: calendar)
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

    private var activityIndex: ScheduleActivityIndex {
        ScheduleActivityIndex(
            occurrences: activeOccurrences,
            hideRemoteCourses: hideRemoteCourses,
            officialExams: app.activeOfficialExams,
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
                dayStreamContent
            } else {
                deadlineContent
            }
        }
        .background(Color(.systemGroupedBackground))
        .modifier(ScheduleNavigationTitleModifier(enabled: !embeddedInTimetableTab, title: "日程"))
        .modifier(ScheduleToolbarModifier(enabled: showsToolbar) {
            scheduleToolbarContent
        })
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now = $0 }
        .onAppear {
            now = Date()
        }
        .task(id: isActiveInHub) {
            guard isActiveInHub, app.isChaoxingConnected else { return }
            await app.syncChaoxing(force: false)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = Date() }
        }
        .onChange(of: displayMode) { _, next in
            if embeddedInTimetableTab {
                persistedHubMode = next
            }
        }
        .sheet(isPresented: $showingChaoxingSync) {
            ChaoxingSyncSheet()
        }
        .sheet(isPresented: $showingEditor) {
            ScheduleItemEditorSheet(
                initialKind: displayMode == .deadlines ? .homework : .event,
                initialDate: editorInitialDate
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

    @ToolbarContentBuilder
    private var scheduleToolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if !app.isDemoMode {
                Button {
                    showingChaoxingSync = true
                } label: {
                    Group {
                        if app.chaoxingSyncing {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: chaoxingToolbarIconName)
                                .foregroundStyle(chaoxingToolbarIconTint)
                        }
                    }
                    .frame(width: 22, height: 22)
                }
                .accessibilityLabel("学习通同步")
            }
            Button {
                editingItem = nil
                editorInitialDate = selectedDate
                showingEditor = true
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("添加日程")
        }
    }

    // MARK: - 顶部分段与周历分页条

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
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("上一周")

                Text(monthAndWeekLabel)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()

                Spacer(minLength: 6)

                if !isSelectedToday {
                    Button {
                        jumpToToday()
                    } label: {
                        Text("今天")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }

                Button {
                    shiftWeek(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("下一周")
            }
            .padding(.horizontal, 16)
            .animation(.easeInOut(duration: 0.18), value: isSelectedToday)

            ScheduleWeekStripPager(
                anchorMonday: anchorMonday,
                selectedDate: selectedDate,
                today: now,
                weekRange: weekRangeLower...weekRangeUpper,
                visibleWeekOffset: $visibleWeekOffset,
                activityIndex: activityIndex,
                scheduleItems: app.scheduleItems,
                reminderMonday: app.reminderMonday,
                calendar: calendar,
                onSelectDay: { day in
                    UISelectionFeedbackGenerator().selectionChanged()
                    selectDayAndScroll(to: day, animated: true)
                }
            )
            .padding(.bottom, 8)
            .onChange(of: visibleWeekOffset) { _, nextOffset in
                guard let nextOffset else { return }
                expandWeekRangeIfNeeded(around: nextOffset)
                if let target = programmaticWeekTarget {
                    if nextOffset == target {
                        programmaticWeekResetTask?.cancel()
                        programmaticWeekTarget = nil
                    }
                    return
                }
                let currentWeek = weekOffset(for: selectedDate)
                guard nextOffset != currentWeek else { return }
                let weekdayIndex = ScheduleAggregator.isoWeekday(of: selectedDate, in: calendar) - 1
                guard let targetMonday = calendar.date(byAdding: .day, value: nextOffset * 7, to: anchorMonday),
                      let targetDay = calendar.date(byAdding: .day, value: weekdayIndex, to: targetMonday) else {
                    return
                }
                selectDayAndScroll(to: targetDay, animated: true)
            }
        }
        .background(Color(.systemGroupedBackground))
    }

    private var monthAndWeekLabel: String {
        let monthText = Self.monthFormatter.string(from: selectedDate)
        if app.hasHomeTimetable && TimetableDates.weeks.contains(selectedWeekNumber) {
            return "\(monthText) · 第 \(selectedWeekNumber) 周"
        }
        return monthText
    }

    private func shiftWeek(by delta: Int) {
        guard let nextDay = calendar.date(byAdding: .day, value: delta * 7, to: selectedDate) else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        selectDayAndScroll(to: nextDay, animated: true)
    }

    private func jumpToToday() {
        UISelectionFeedbackGenerator().selectionChanged()
        let todayStart = calendar.startOfDay(for: Date())
        selectDayAndScroll(to: todayStart, animated: true)
    }

    private func selectDayAndScroll(to day: Date, animated: Bool) {
        let targetDay = calendar.startOfDay(for: day)
        let targetWeek = weekOffset(for: targetDay)
        let targetDayOffset = dayOffset(for: targetDay)

        expandWeekRangeIfNeeded(around: targetWeek)
        expandDayRangeIfNeeded(around: targetDayOffset)

        withAnimation(.easeInOut(duration: 0.18)) {
            selectedDate = targetDay
        }
        syncWeekPagerProgrammatically(to: targetWeek, animated: animated)

        scrollToDayRequest = ScrollToDayRequest(offset: targetDayOffset, animated: animated)
    }

    private func syncWeekPagerProgrammatically(to targetWeek: Int, animated: Bool) {
        guard visibleWeekOffset != targetWeek else { return }
        let distance = abs(targetWeek - (visibleWeekOffset ?? targetWeek))
        programmaticWeekResetTask?.cancel()
        programmaticWeekTarget = targetWeek
        programmaticWeekResetTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            programmaticWeekTarget = nil
        }

        if animated && distance <= 6 {
            withAnimation(.easeInOut(duration: 0.2)) {
                visibleWeekOffset = targetWeek
            }
        } else {
            visibleWeekOffset = targetWeek
        }
    }

    private func expandWeekRangeIfNeeded(around offset: Int) {
        if offset >= weekRangeUpper - 12 {
            weekRangeUpper = max(weekRangeUpper + 52, offset + 52)
        }
        if offset <= weekRangeLower + 12 {
            weekRangeLower = min(weekRangeLower - 52, offset - 52)
        }
    }

    private func expandDayRangeIfNeeded(around offset: Int) {
        if offset >= dayRangeUpper - 25 {
            dayRangeUpper = max(dayRangeUpper + 120, offset + 90)
        }
        if offset <= dayRangeLower + 25 {
            dayRangeLower = min(dayRangeLower - 120, offset - 90)
        }
    }

    private func date(forDayOffset offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: anchorDate) ?? anchorDate
    }

    private func dayOffset(for date: Date) -> Int {
        calendar.dateComponents([.day], from: anchorDate, to: calendar.startOfDay(for: date)).day ?? 0
    }

    private func weekOffset(for date: Date) -> Int {
        let targetMonday = Self.mondayOfWeek(containing: date, in: calendar)
        let days = calendar.dateComponents([.day], from: anchorMonday, to: targetMonday).day ?? 0
        return Int(round(Double(days) / 7.0))
    }

    // MARK: - 连续多日无限滚动时间线

    private var dayStreamContent: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 14) {
                    if let bannerMessage = chaoxingBannerMessage {
                        chaoxingStatusBanner(bannerMessage)
                    }

                    ForEach(dayRangeLower...dayRangeUpper, id: \.self) { offset in
                        let dayDate = date(forDayOffset: offset)
                        let dayWeek = ScheduleAggregator.weekIndex(of: dayDate, monday: app.reminderMonday, in: calendar)
                        let schedule = ScheduleAggregator.daySchedule(
                            for: dayDate,
                            occurrences: activeOccurrences,
                            weekOneMonday: app.reminderMonday,
                            periodSchedule: app.periodSchedule,
                            hideRemoteCourses: hideRemoteCourses,
                            officialExams: app.activeOfficialExams,
                            items: app.scheduleItems,
                            calendar: calendar
                        )

                        ScheduleDaySectionView(
                            dayDate: dayDate,
                            today: now,
                            isSelected: calendar.isDate(dayDate, inSameDayAs: selectedDate),
                            weekNumber: app.hasHomeTimetable && TimetableDates.weeks.contains(dayWeek) ? dayWeek : nil,
                            schedule: schedule,
                            calendar: calendar,
                            pendingToggleIDs: pendingToggleIDs,
                            onAddForDay: {
                                editingItem = nil
                                editorInitialDate = dayDate
                                showingEditor = true
                            },
                            onSelectCourse: { block in
                                selectedCourseBlock = (week: max(1, dayWeek), block: block)
                            },
                            onEditItem: { item in
                                editingItem = item
                            },
                            onToggleCompleted: { item in
                                handleToggleCompleted(item)
                            },
                            onPostponeDeadline: { item in
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) {
                                    app.postponeScheduleItemDeadline(id: item.id, byDays: 1)
                                }
                            },
                            onDeleteItem: { item in
                                withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                                    app.deleteScheduleItem(id: item.id)
                                }
                            }
                        )
                        .id(offset)
                        .onAppear {
                            expandDayRangeIfNeeded(around: offset)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .scrollTargetLayout()
            }
            .scrollPosition(id: $scrolledDayOffset, anchor: .top)
            .refreshable {
                if app.isChaoxingConnected {
                    await app.syncChaoxing(force: true)
                }
            }
            .onAppear {
                let targetOffset = dayOffset(for: selectedDate)
                expandDayRangeIfNeeded(around: targetOffset)
                if scrolledDayOffset != targetOffset {
                    proxy.scrollTo(targetOffset, anchor: .top)
                }
            }
            .onChange(of: scrollToDayRequest) { _, request in
                guard let request else { return }
                let currentOffset = scrolledDayOffset ?? dayOffset(for: selectedDate)
                let distance = abs(request.offset - currentOffset)

                programmaticScrollResetTask?.cancel()
                isProgrammaticDayScroll = true
                programmaticScrollResetTask = Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    guard !Task.isCancelled else { return }
                    isProgrammaticDayScroll = false
                }

                if request.animated && distance <= 45 {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        proxy.scrollTo(request.offset, anchor: .top)
                    }
                } else {
                    proxy.scrollTo(request.offset, anchor: .top)
                }
            }
            .onChange(of: scrolledDayOffset) { _, newOffset in
                guard let newOffset else { return }
                expandDayRangeIfNeeded(around: newOffset)
                guard !isProgrammaticDayScroll else { return }

                let visibleDay = date(forDayOffset: newOffset)
                if !calendar.isDate(visibleDay, inSameDayAs: selectedDate) {
                    selectedDate = visibleDay
                }
                let targetWeek = weekOffset(for: visibleDay)
                expandWeekRangeIfNeeded(around: targetWeek)
                syncWeekPagerProgrammatically(to: targetWeek, animated: true)
            }
        }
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
                            editorInitialDate = selectedDate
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
                                        .monospacedDigit()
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

    private func pendingDeadlineCount(for kind: ScheduleItemKind?) -> Int {
        app.scheduleItems.filter { item in
            guard item.kind.isDeadlineBased, !item.isCompleted else { return false }
            if let kind { return item.kind == kind }
            return true
        }.count
    }

    private func filterChip(title: String, kind: ScheduleItemKind?) -> some View {
        let selected = deadlineFilter == kind
        let count = pendingDeadlineCount(for: kind)
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.easeInOut(duration: 0.15)) {
                deadlineFilter = kind
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if count > 0 {
                    Text("\(count)")
                        .monospacedDigit()
                        .opacity(selected ? 0.88 : 0.72)
                }
            }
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
        let displayCompleted = isDisplayCompleted(item)
        let accent = Self.color(for: item.kind)

        return HStack(alignment: .center, spacing: 10) {
            DeadlineCheckButton(
                isCompleted: displayCompleted,
                tint: .accentColor,
                uncheckedTint: accent,
                size: 22,
                hitTarget: 32
            ) {
                handleToggleCompleted(item)
            }

            Button {
                editingItem = item
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.title)
                            .font(.body.weight(.medium))
                            .strikethrough(displayCompleted)
                            .foregroundStyle(displayCompleted ? .secondary : .primary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 4) {
                            if item.source == .chaoxing {
                                ScheduleBadgePill(
                                    text: item.remoteStatusText == "待批阅" ? "待批阅" : "学习通",
                                    tint: .indigo
                                )
                            }
                            ScheduleBadgePill(text: item.kind.shortLabel, tint: accent)
                        }
                    }

                    if !item.courseName.isEmpty || item.remainingTaskLabel != nil {
                        HStack(spacing: 8) {
                            if !item.courseName.isEmpty {
                                Text(item.courseName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            if let taskBadge = item.remainingTaskLabel {
                                ScheduleBadgePill(text: taskBadge, tint: .teal)
                            }
                        }
                    }

                    if let deadline = item.resolvedDeadline {
                        HStack(spacing: 8) {
                            Text(Self.dateTimeText(deadline))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            Spacer(minLength: 8)
                            if !displayCompleted {
                                countdownBadge(for: deadline)
                            }
                        }
                    } else {
                        Text("未设截止时间")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .opacity(displayCompleted ? 0.65 : 1.0)
                .animation(.easeInOut(duration: 0.2), value: displayCompleted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 3)
        .swipeActions(edge: .trailing) {
            Button("删除", role: .destructive) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                    app.deleteScheduleItem(id: item.id)
                }
            }
        }
        .contextMenu {
            Button {
                handleToggleCompleted(item)
            } label: {
                Label(
                    displayCompleted ? "标记为未完成" : "标记为已完成",
                    systemImage: displayCompleted ? "circle" : "checkmark.circle"
                )
            }
            if !displayCompleted {
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) {
                        app.postponeScheduleItemDeadline(id: item.id, byDays: 1)
                    }
                } label: {
                    Label("截止时间推迟 1 天", systemImage: "calendar.badge.plus")
                }
            }
            Button {
                editingItem = item
            } label: {
                Label("编辑", systemImage: "pencil")
            }
            Button(role: .destructive) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                    app.deleteScheduleItem(id: item.id)
                }
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    // MARK: - 完成勾选缓冲动效

    private func isDisplayCompleted(_ item: ScheduleItem) -> Bool {
        pendingToggleIDs.contains(item.id) ? !item.isCompleted : item.isCompleted
    }

    private func handleToggleCompleted(_ item: ScheduleItem) {
        if let existingTask = pendingToggleTasks[item.id] {
            existingTask.cancel()
            pendingToggleTasks.removeValue(forKey: item.id)
            withAnimation(.easeInOut(duration: 0.18)) {
                _ = pendingToggleIDs.remove(item.id)
            }
            return
        }

        let becomingCompleted = !item.isCompleted
        if becomingCompleted {
            withAnimation(.easeInOut(duration: 0.2)) {
                _ = pendingToggleIDs.insert(item.id)
            }
            let itemID = item.id
            pendingToggleTasks[itemID] = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(320))
                guard !Task.isCancelled else { return }
                pendingToggleTasks.removeValue(forKey: itemID)
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                    app.toggleScheduleItemCompleted(id: itemID)
                    pendingToggleIDs.remove(itemID)
                }
            }
        } else {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                app.toggleScheduleItemCompleted(id: item.id)
            }
        }
    }

    // MARK: - 辅助视觉与格式化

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
            .monospacedDigit()
    }

    static func color(for kind: ScheduleItemKind) -> Color {
        switch kind {
        case .event: return .blue
        case .homework: return .orange
        case .customExam, .onlineExam: return CampusFeatureColors.exam
        case .onlineStudy: return .teal
        }
    }

    static func itemMetadata(_ item: ScheduleItem) -> String {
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

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = ExamRecord.campusCalendar
        formatter.timeZone = ExamRecord.campusCalendar.timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月"
        return formatter
    }()

    private static let cachedHMFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = ExamRecord.campusCalendar
        formatter.timeZone = ExamRecord.campusCalendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let cachedDateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = ExamRecord.campusCalendar
        formatter.timeZone = ExamRecord.campusCalendar.timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEE HH:mm"
        return formatter
    }()

    static func hmText(_ date: Date) -> String {
        cachedHMFormatter.string(from: date)
    }

    static func dateTimeText(_ date: Date) -> String {
        cachedDateTimeFormatter.string(from: date)
    }

    private static func mondayOfWeek(containing date: Date, in calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        let weekday = ScheduleAggregator.isoWeekday(of: start, in: calendar)
        return calendar.date(byAdding: .day, value: -(weekday - 1), to: start) ?? start
    }
}

// MARK: - 独立周历水平分页器

private struct ScheduleWeekStripPager: View {
    let anchorMonday: Date
    let selectedDate: Date
    let today: Date
    let weekRange: ClosedRange<Int>
    @Binding var visibleWeekOffset: Int?
    let activityIndex: ScheduleActivityIndex
    let scheduleItems: [ScheduleItem]
    let reminderMonday: Date
    let calendar: Calendar
    let onSelectDay: (Date) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach(weekRange, id: \.self) { weekOffset in
                    weekPage(offset: weekOffset)
                        .containerRelativeFrame(.horizontal)
                        .id(weekOffset)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $visibleWeekOffset, anchor: .leading)
        .frame(height: 62)
    }

    private func weekPage(offset: Int) -> some View {
        let monday = calendar.date(byAdding: .day, value: offset * 7, to: anchorMonday) ?? anchorMonday
        return HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                if let day = calendar.date(byAdding: .day, value: index, to: monday) {
                    dayCell(for: day)
                }
            }
        }
        .padding(.horizontal, 12)
    }

    private func dayCell(for day: Date) -> some View {
        let isSelected = calendar.isDate(day, inSameDayAs: selectedDate)
        let isToday = calendar.isDate(day, inSameDayAs: today)
        let hasDot = activityIndex.hasActivity(
            on: day,
            weekOneMonday: reminderMonday,
            items: scheduleItems,
            calendar: calendar
        )
        let weekday = ScheduleAggregator.isoWeekday(of: day, in: calendar)
        let weekdayTitle = ["一", "二", "三", "四", "五", "六", "日"][max(0, min(6, weekday - 1))]
        let dayNumber = calendar.component(.day, from: day)

        return Button {
            onSelectDay(day)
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
}

// MARK: - 单日连续日程卡片

private struct ScheduleDaySectionView: View {
    let dayDate: Date
    let today: Date
    let isSelected: Bool
    let weekNumber: Int?
    let schedule: ScheduleAggregator.DaySchedule
    let calendar: Calendar
    let pendingToggleIDs: Set<String>
    let onAddForDay: () -> Void
    let onSelectCourse: (CourseBlock) -> Void
    let onEditItem: (ScheduleItem) -> Void
    let onToggleCompleted: (ScheduleItem) -> Void
    let onPostponeDeadline: (ScheduleItem) -> Void
    let onDeleteItem: (ScheduleItem) -> Void

    private static let headerFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = ExamRecord.campusCalendar
        formatter.timeZone = ExamRecord.campusCalendar.timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEE"
        return formatter
    }()

    private var isToday: Bool {
        calendar.isDate(dayDate, inSameDayAs: today)
    }

    private var relativeTag: String? {
        let diff = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: today),
            to: calendar.startOfDay(for: dayDate)
        ).day ?? 0
        switch diff {
        case 0: return "今天"
        case 1: return "明天"
        case -1: return "昨天"
        default: return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerBar

            VStack(spacing: 0) {
                if schedule.isEmpty {
                    emptyDayRow
                } else {
                    if !schedule.pinnedItems.isEmpty {
                        ForEach(Array(schedule.pinnedItems.enumerated()), id: \.element.id) { index, item in
                            if index > 0 {
                                Divider().padding(.leading, 44)
                            }
                            pinnedItemRow(item)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                        }

                        if !schedule.timelineEntries.isEmpty {
                            Divider()
                        }
                    }

                    if !schedule.timelineEntries.isEmpty {
                        timelineSection
                    }
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                if isSelected && !isToday {
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.accentColor.opacity(0.28), lineWidth: 1)
                }
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Text(Self.headerFormatter.string(from: dayDate))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isToday ? Color.accentColor : .primary)

            if let relativeTag {
                Text(relativeTag)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isToday ? .white : .secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        isToday ? Color.accentColor : Color(.tertiarySystemFill),
                        in: Capsule()
                    )
            }

            if let weekNumber {
                Text("第\(weekNumber)周")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Spacer(minLength: 4)

            Button(action: onAddForDay) {
                Image(systemName: "plus.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("在这一天添加日程")
        }
        .padding(.horizontal, 4)
    }

    private var emptyDayRow: some View {
        Button(action: onAddForDay) {
            HStack(spacing: 8) {
                Image(systemName: "sun.horizon")
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
                Text("这一天没有安排")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("添加")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var timelineSection: some View {
        let entries = schedule.timelineEntries
        let markerIndex = nowIndicatorInsertionIndex(in: entries)

        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
            if isToday, markerIndex == index {
                nowIndicatorLine
            } else if index > 0 {
                Divider().padding(.leading, 72)
            }

            timelineRow(entry)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }

        if isToday, markerIndex == entries.count {
            nowIndicatorLine
        }
    }

    private func nowIndicatorInsertionIndex(in entries: [ScheduleAggregator.DayEntry]) -> Int? {
        guard isToday, !entries.isEmpty else { return nil }
        for (index, entry) in entries.enumerated() {
            let end = entry.endDate ?? entry.sortDate
            if today <= end {
                return index
            }
        }
        return entries.count
    }

    private var nowIndicatorLine: some View {
        HStack(spacing: 6) {
            Text(ScheduleView.hmText(today))
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.accentColor)
                .frame(width: 48, alignment: .leading)
            Circle()
                .fill(Color.accentColor)
                .frame(width: 6, height: 6)
            Rectangle()
                .fill(Color.accentColor.opacity(0.65))
                .frame(height: 1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }

    private func pinnedItemRow(_ item: ScheduleItem) -> some View {
        let displayCompleted = pendingToggleIDs.contains(item.id) ? !item.isCompleted : item.isCompleted
        let accent = ScheduleView.color(for: item.kind)

        return HStack(spacing: 10) {
            if item.kind.supportsCompletion {
                DeadlineCheckButton(
                    isCompleted: displayCompleted,
                    tint: .accentColor,
                    uncheckedTint: accent,
                    size: 20,
                    hitTarget: 28
                ) {
                    onToggleCompleted(item)
                }
            } else {
                Image(systemName: item.kind.systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(accent)
                    .frame(width: 28, height: 28)
            }

            Button {
                onEditItem(item)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.title)
                            .font(.subheadline.weight(.medium))
                            .strikethrough(displayCompleted)
                            .foregroundStyle(displayCompleted ? .secondary : .primary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 4) {
                            if item.source == .chaoxing {
                                ScheduleBadgePill(
                                    text: item.remoteStatusText == "待批阅" ? "待批阅" : "学习通",
                                    tint: .indigo
                                )
                            }
                            ScheduleBadgePill(text: item.kind.shortLabel, tint: accent)
                        }
                    }

                    let meta = ScheduleView.itemMetadata(item)
                    HStack(spacing: 8) {
                        if !meta.isEmpty {
                            Text(meta)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if let badge = item.remainingTaskLabel {
                            ScheduleBadgePill(text: badge, tint: .teal)
                        } else if let deadline = item.resolvedDeadline {
                            Text("\(ScheduleView.hmText(deadline)) 截止")
                                .font(.caption.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(deadline < today && !displayCompleted ? .red : .secondary)
                        } else if item.isAllDay {
                            Text("全天")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .opacity(displayCompleted ? 0.65 : 1.0)
                .animation(.easeInOut(duration: 0.2), value: displayCompleted)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .contextMenu {
            itemContextMenu(item, displayCompleted: displayCompleted)
        }
    }

    @ViewBuilder
    private func timelineRow(_ entry: ScheduleAggregator.DayEntry) -> some View {
        switch entry {
        case .course(let block, let start, let end):
            let active = start <= today && today < end
            let tint = CoursePalette.color(for: block)
            Button {
                onSelectCourse(block)
            } label: {
                timelineCard(
                    startText: ScheduleView.hmText(start),
                    endText: ScheduleView.hmText(end),
                    accent: tint,
                    highlighted: active
                ) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(block.name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(2)
                            let detailParts = [
                                block.periodText,
                                block.room.isEmpty ? nil : block.shortRoom,
                                block.teacher.isEmpty ? nil : block.teacher
                            ].compactMap { $0 }
                            Text(detailParts.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if active {
                            ScheduleBadgePill(text: "进行中", tint: tint)
                        }
                    }
                }
            }
            .buttonStyle(.plain)

        case .officialExam(let exam, let start, let end):
            let active = end.map { start <= today && today < $0 } ?? false
            timelineCard(
                startText: ScheduleView.hmText(start),
                endText: end.map(ScheduleView.hmText) ?? "",
                accent: CampusFeatureColors.exam,
                highlighted: active
            ) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(exam.course.isEmpty ? exam.name : exam.course)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 4) {
                            if active {
                                ScheduleBadgePill(text: "进行中", tint: CampusFeatureColors.exam)
                            }
                            ScheduleBadgePill(text: "考试", tint: CampusFeatureColors.exam)
                        }
                    }
                    let loc = [
                        exam.room.isEmpty ? nil : exam.room,
                        exam.seat.isEmpty ? nil : "座位 \(exam.seat)"
                    ].compactMap { $0 }.joined(separator: " · ")
                    if !loc.isEmpty {
                        Text(loc)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }

        case .item(let item):
            let start = item.startDate ?? item.resolvedDeadline ?? dayDate
            let end = item.endDate ?? item.resolvedDeadline
            let displayCompleted = pendingToggleIDs.contains(item.id) ? !item.isCompleted : item.isCompleted
            let active = !displayCompleted && (end.map { start <= today && today < $0 } ?? false)
            let accent = ScheduleView.color(for: item.kind)

            timelineCard(
                startText: ScheduleView.hmText(start),
                endText: end.map(ScheduleView.hmText) ?? "",
                accent: accent,
                highlighted: active
            ) {
                HStack(alignment: .center, spacing: 8) {
                    if item.kind.supportsCompletion {
                        DeadlineCheckButton(
                            isCompleted: displayCompleted,
                            tint: accent,
                            uncheckedTint: .secondary,
                            size: 20,
                            hitTarget: 28
                        ) {
                            onToggleCompleted(item)
                        }
                    }

                    Button {
                        onEditItem(item)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .strikethrough(displayCompleted)
                                    .foregroundStyle(displayCompleted ? .secondary : .primary)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                HStack(spacing: 4) {
                                    if active {
                                        ScheduleBadgePill(text: "进行中", tint: accent)
                                    }
                                    ScheduleBadgePill(text: item.kind.shortLabel, tint: accent)
                                }
                            }
                            let meta = ScheduleView.itemMetadata(item)
                            if !meta.isEmpty {
                                Text(meta)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .opacity(displayCompleted ? 0.65 : 1.0)
                        .animation(.easeInOut(duration: 0.2), value: displayCompleted)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .contextMenu {
                itemContextMenu(item, displayCompleted: displayCompleted)
            }
        }
    }

    @ViewBuilder
    private func itemContextMenu(_ item: ScheduleItem, displayCompleted: Bool) -> some View {
        if item.kind.supportsCompletion {
            Button {
                onToggleCompleted(item)
            } label: {
                Label(
                    displayCompleted ? "标记为未完成" : "标记为已完成",
                    systemImage: displayCompleted ? "circle" : "checkmark.circle"
                )
            }
            if !displayCompleted {
                Button {
                    onPostponeDeadline(item)
                } label: {
                    Label("截止时间推迟 1 天", systemImage: "calendar.badge.plus")
                }
            }
        }
        Button {
            onEditItem(item)
        } label: {
            Label("编辑", systemImage: "pencil")
        }
        Button(role: .destructive) {
            onDeleteItem(item)
        } label: {
            Label("删除", systemImage: "trash")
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
            VStack(alignment: .leading, spacing: 2) {
                Text(startText)
                    .font(.subheadline.weight(.semibold))
                if !endText.isEmpty && endText != startText {
                    Text(endText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .frame(width: 46, alignment: .leading)

            content()
                .padding(.leading, 12)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(accent)
                        .frame(width: 3)
                }
        }
        .padding(.vertical, highlighted ? 4 : 1)
        .padding(.horizontal, highlighted ? 6 : 0)
        .background {
            if highlighted {
                RoundedRectangle(cornerRadius: 10)
                    .fill(accent.opacity(0.09))
            }
        }
    }
}

private struct ScheduleBadgePill: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

private struct ScheduleNavigationTitleModifier: ViewModifier {
    let enabled: Bool
    let title: String

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
        } else {
            content
        }
    }
}

private struct ScheduleToolbarModifier<ToolbarBody: ToolbarContent>: ViewModifier {
    let enabled: Bool
    @ToolbarContentBuilder let toolbarBody: () -> ToolbarBody

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.toolbar(content: toolbarBody)
        } else {
            content
        }
    }
}
