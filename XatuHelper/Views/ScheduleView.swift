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
    @State private var completedDisplayLimit = 15
    @State private var showingEditor = false
    @State private var editorInitialKind: ScheduleItemKind? = nil
    @State private var showingAddCourse = false
    @State private var showingSupplementAIImport = false
    @State private var editorInitialDate: Date
    @State private var showingChaoxingSync = false
    @State private var editingItem: ScheduleItem?
    @State private var selectedCourseBlock: (week: Int, block: CourseBlock)?

    // 预索引数据缓存与原生容器跳转请求
    @State private var dataIndex: ScheduleDataIndex = .empty
    @State private var dataVersion: Int = 0
    @State private var lastDataKey: DataKey?
    @State private var weekJumpRequest: ScheduleWeekJumpRequest?
    @State private var dayJumpRequest: ScheduleDayJumpRequest?
    @State private var bottomSafeInset: CGFloat = 0

    // DDL 看板完成动效缓冲状态
    @State private var pendingToggleIDs: Set<String> = []
    @State private var pendingToggleTasks: [String: Task<Void, Never>] = [:]
    @Namespace private var modeSwitchNamespace

    private struct DataKey: Equatable {
        let hasHomeTimetable: Bool
        let occurrences: [CourseOccurrence]
        let reminderMonday: Date
        let periodSchedule: PeriodScheduleConfig
        let hideRemoteCourses: Bool
        let officialExams: [ExamRecord]
        let scheduleItems: [ScheduleItem]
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

    private var currentDataKey: DataKey {
        DataKey(
            hasHomeTimetable: app.hasHomeTimetable,
            occurrences: app.hasHomeTimetable ? app.reminderOccurrences : [],
            reminderMonday: app.reminderMonday,
            periodSchedule: app.periodSchedule,
            hideRemoteCourses: hideRemoteCourses,
            officialExams: app.activeOfficialExams,
            scheduleItems: app.scheduleItems
        )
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
        let key = currentDataKey
        VStack(spacing: 0) {
            scheduleHeaderBar
                .padding(.horizontal, 16)
                .padding(.top, embeddedInTimetableTab ? 8 : 6)
                .padding(.bottom, 10)

            if displayMode == .day {
                weekStrip
                    .padding(.bottom, 4)
                    .zIndex(1)
                if let bannerMessage = chaoxingBannerMessage {
                    chaoxingStatusBanner(bannerMessage)
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                }
                dayStreamContent
            } else {
                deadlineContent
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        bottomSafeInset = proxy.safeAreaInsets.bottom
                    }
                    .onChange(of: proxy.safeAreaInsets.bottom) { _, next in
                        bottomSafeInset = next
                    }
            }
        }
        .background {
            if !embeddedInTimetableTab {
                ZStack(alignment: .top) {
                    Color(.systemGroupedBackground)
                        .ignoresSafeArea()
                    XAmbientTopGlow(height: XAmbientTopGlow.mainTabHeight)
                }
            }
        }
        .modifier(ScheduleNavigationTitleModifier(enabled: !embeddedInTimetableTab, title: "日程"))
        .toolbar {
            if showsToolbar {
                scheduleToolbarContent
            }
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now = $0 }
        .onAppear {
            now = Date()
            rebuildDataIndexIfNeeded(key)
        }
        .onChange(of: key) { _, nextKey in
            rebuildDataIndexIfNeeded(nextKey)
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
        .sheet(isPresented: $showingEditor, onDismiss: { editorInitialKind = nil }) {
            ScheduleItemEditorSheet(
                initialKind: editorInitialKind ?? (displayMode == .deadlines ? .homework : .event),
                initialDate: editorInitialDate
            )
            .presentationDetents([.large])
        }
        .sheet(isPresented: $showingAddCourse) {
            TimetableEditSheet(operation: .add, week: max(1, app.homeWeek))
        }
        .sheet(isPresented: $showingSupplementAIImport) {
            SupplementAIImportSheet()
        }
        .sheet(item: $editingItem) { item in
            ScheduleItemEditorSheet(editingItem: item)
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
            Menu {
                CampusQuickAddMenuContent(
                    canEditTimetable: app.canEditTimetable,
                    onAddHomework: {
                        editingItem = nil
                        editorInitialKind = .homework
                        editorInitialDate = selectedDate
                        showingEditor = true
                    },
                    onAddEvent: {
                        editingItem = nil
                        editorInitialKind = .event
                        editorInitialDate = selectedDate
                        showingEditor = true
                    },
                    onAddManualCourse: {
                        showingAddCourse = true
                    },
                    onAIImportCourses: {
                        showingSupplementAIImport = true
                    }
                )
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("添加")
        }
    }

    private func rebuildDataIndexIfNeeded(_ key: DataKey) {
        guard lastDataKey != key else { return }
        lastDataKey = key
        dataIndex = ScheduleDataIndex(
            occurrences: key.occurrences,
            weekOneMonday: key.reminderMonday,
            periodSchedule: key.periodSchedule,
            hideRemoteCourses: key.hideRemoteCourses,
            officialExams: key.officialExams,
            items: key.scheduleItems,
            calendar: calendar
        )
        dataVersion += 1
    }

    // MARK: - 顶栏上下文与周历分页条

    private var urgentDeadlineSummary: (overdue: Int, urgent: Int) {
        ScheduleAggregator.urgentDeadlineCount(from: app.scheduleItems, now: now, calendar: calendar)
    }

    private var pendingDeadlineTotal: Int {
        pendingDeadlineCount(for: nil)
    }

    private var scheduleHeaderBar: some View {
        HStack(alignment: .center, spacing: 12) {
            if displayMode == .day {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.monthFormatter.string(from: selectedDate))
                            .font(.title3.bold())
                            .foregroundStyle(.primary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        if app.hasHomeTimetable && TimetableDates.weeks.contains(selectedWeekNumber) {
                            Text("第 \(selectedWeekNumber) 周")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }

                    if !isSelectedToday {
                        Button {
                            jumpToToday()
                        } label: {
                            Text("今天")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .transition(.opacity.combined(with: .scale(scale: 0.92)))
                    }
                }
                .animation(.easeInOut(duration: 0.18), value: isSelectedToday)
            } else {
                let summary = urgentDeadlineSummary
                let total = pendingDeadlineTotal
                VStack(alignment: .leading, spacing: 2) {
                    Text("待办")
                        .font(.title3.bold())
                        .foregroundStyle(.primary)
                    if summary.overdue > 0 {
                        Text("已逾期 \(summary.overdue) 项 · 共 \(total) 项")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.red)
                            .monospacedDigit()
                    } else if total > 0 {
                        Text("共 \(total) 项待完成")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    } else {
                        Text("暂无待办")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 8)

            ScheduleModeToggle(
                displayMode: $displayMode,
                namespace: modeSwitchNamespace,
                urgentSummary: urgentDeadlineSummary
            )
        }
    }

    private var weekStrip: some View {
        ScheduleWeekStripCollectionView(
            anchorMonday: anchorMonday,
            selectedDate: selectedDate,
            today: now,
            dataIndex: dataIndex,
            dataVersion: dataVersion,
            weekJumpRequest: weekJumpRequest,
            calendar: calendar,
            onSelectDay: { day in
                UISelectionFeedbackGenerator().selectionChanged()
                selectDayAndScroll(to: day, syncWeekStrip: false, animated: true)
            },
            onSwipeToWeekOffset: { nextOffset in
                let currentWeek = weekOffset(for: selectedDate)
                guard nextOffset != currentWeek else { return }
                let weekdayIndex = ScheduleAggregator.isoWeekday(of: selectedDate, in: calendar) - 1
                guard let targetMonday = calendar.date(byAdding: .day, value: nextOffset * 7, to: anchorMonday),
                      let targetDay = calendar.date(byAdding: .day, value: weekdayIndex, to: targetMonday) else {
                    return
                }
                selectDayAndScroll(to: targetDay, syncWeekStrip: false, animated: true)
            }
        )
        .frame(height: 66)
        .clipped()
        .padding(.bottom, 8)
        .background(Color.clear)
    }

    private func shiftWeek(by delta: Int) {
        guard let nextDay = calendar.date(byAdding: .day, value: delta * 7, to: selectedDate) else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        selectDayAndScroll(to: nextDay, syncWeekStrip: true, animated: true)
    }

    private func jumpToToday() {
        UISelectionFeedbackGenerator().selectionChanged()
        let todayStart = calendar.startOfDay(for: Date())
        selectDayAndScroll(to: todayStart, syncWeekStrip: true, animated: true)
    }

    private func selectDayAndScroll(to day: Date, syncWeekStrip: Bool, animated: Bool) {
        let targetDay = calendar.startOfDay(for: day)
        let targetWeek = weekOffset(for: targetDay)

        selectedDate = targetDay
        if syncWeekStrip {
            weekJumpRequest = ScheduleWeekJumpRequest(offset: targetWeek, animated: animated)
        }
        dayJumpRequest = ScheduleDayJumpRequest(targetDate: targetDay, animated: animated)
    }

    private func weekOffset(for date: Date) -> Int {
        let targetMonday = Self.mondayOfWeek(containing: date, in: calendar)
        let days = calendar.dateComponents([.day], from: anchorMonday, to: targetMonday).day ?? 0
        return Int(round(Double(days) / 7.0))
    }

    // MARK: - 原生复用连续多日时间线（仅展示有安排的日子）

    @ViewBuilder
    private var dayStreamContent: some View {
        if dataIndex.activeDays.isEmpty {
            ScrollView {
                scheduleEmptyState(
                    icon: "calendar",
                    tint: Color.accentColor,
                    title: "暂无日程安排",
                    message: "有课、考试、日程或截止任务时会自动展示在这里"
                ) {
                    Button {
                        editingItem = nil
                        editorInitialDate = selectedDate
                        showingEditor = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus")
                            Text("添加日程")
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.top, 64)
            }
            .refreshable {
                if app.isChaoxingConnected {
                    await app.syncChaoxing(force: true)
                }
            }
        } else {
            let currentToday = now
            let reminderMonday = app.reminderMonday
            let hasTimetable = app.hasHomeTimetable

            ScheduleDayStreamTableView(
                selectedDate: selectedDate,
                today: currentToday,
                dataIndex: dataIndex,
                dataVersion: dataVersion,
                dayJumpRequest: dayJumpRequest,
                bottomSafeInset: bottomSafeInset,
                calendar: calendar,
                canRefresh: app.isChaoxingConnected,
                onTopDayChanged: { visibleDay in
                    let oldWeek = weekOffset(for: selectedDate)
                    let newWeek = weekOffset(for: visibleDay)
                    selectedDate = visibleDay
                    if newWeek != oldWeek {
                        weekJumpRequest = ScheduleWeekJumpRequest(offset: newWeek, animated: true)
                    }
                },
                onRefresh: {
                    if app.isChaoxingConnected {
                        await app.syncChaoxing(force: true)
                    }
                }
            ) { dayDate, schedule in
                let dayWeek = ScheduleAggregator.weekIndex(of: dayDate, monday: reminderMonday, in: calendar)
                ScheduleDaySectionView(
                    dayDate: dayDate,
                    today: currentToday,
                    weekNumber: hasTimetable && TimetableDates.weeks.contains(dayWeek) ? dayWeek : nil,
                    schedule: schedule,
                    calendar: calendar,
                    onSelectCourse: { block in
                        selectedCourseBlock = (week: max(1, dayWeek), block: block)
                    },
                    onEditItem: { item in
                        editingItem = item
                    },
                    onToggleCompleted: { item in
                        app.toggleScheduleItemCompleted(id: item.id)
                    },
                    onPostponeDeadline: { item in
                        app.postponeScheduleItemDeadline(id: item.id, byDays: 1)
                    },
                    onDeleteItem: { item in
                        app.deleteScheduleItem(id: item.id)
                    }
                )
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 14)
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black.opacity(0.65), location: 0.55),
                            .init(color: .black, location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 16)
                    Color.black
                }
                .ignoresSafeArea(edges: .bottom)
            }
        }
    }

    // MARK: - DDL 看板内容

    private var deadlineContent: some View {
        let buckets = deadlineBuckets
        let completed = completedDeadlines

        return VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterChip(title: "全部", kind: nil)
                    filterChip(title: "作业", kind: .homework)
                    filterChip(title: "线上考试", kind: .onlineExam)
                    filterChip(title: "线上学习", kind: .onlineStudy)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 12)
            }
            .padding(.top, -8)
            .padding(.bottom, -10)
            .zIndex(1)

            if buckets.isEmpty && completed.isEmpty {
                ScrollView {
                    if let bannerMessage = chaoxingBannerMessage {
                        chaoxingStatusBanner(bannerMessage)
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                    }
                    scheduleEmptyState(
                        icon: "checkmark.seal.fill",
                        tint: .green,
                        title: "暂无待办",
                        message: "点击右上角 + 添加作业、线上考试或线上学习截止提醒"
                    ) {
                        VStack(spacing: 10) {
                            Button {
                                editingItem = nil
                                editorInitialDate = selectedDate
                                showingEditor = true
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "plus")
                                    Text("添加待办")
                                }
                                .fixedSize(horizontal: true, vertical: false)
                            }
                            .buttonStyle(.borderedProminent)

                            if !app.isDemoMode && !app.isChaoxingConnected {
                                Button {
                                    showingChaoxingSync = true
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "arrow.triangle.2.circlepath")
                                        Text("连接学习通同步")
                                    }
                                    .fixedSize(horizontal: true, vertical: false)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                    .padding(.top, 64)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        if let bannerMessage = chaoxingBannerMessage {
                            chaoxingStatusBanner(bannerMessage)
                        }

                        ForEach(buckets, id: \.urgency.id) { bucket in
                            deadlineBucketCard(urgency: bucket.urgency, items: bucket.items)
                        }

                        if !completed.isEmpty {
                            completedDeadlinesCard(completed)
                        }
                    }
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, max(28, bottomSafeInset + 16))
                }
                .refreshable {
                    if app.isChaoxingConnected {
                        await app.syncChaoxing(force: true)
                    }
                }
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0),
                                .init(color: .black.opacity(0.65), location: 0.55),
                                .init(color: .black, location: 1)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 14)
                        Color.black
                    }
                    .ignoresSafeArea(edges: .bottom)
                }
            }
        }
    }

    private func deadlineBucketCard(urgency: ScheduleAggregator.DeadlineUrgency, items: [ScheduleItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            XCardHeader(
                systemName: urgencyIconName(for: urgency),
                tint: urgencyHeaderColor(for: urgency),
                title: urgency.title,
                trailing: "\(items.count) 项",
                showsChevron: false
            )

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        Divider()
                            .padding(.leading, 34)
                    }
                    DeadlineSwipeRow(
                        showsPostpone: !isDisplayCompleted(item),
                        onPostpone: {
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) {
                                app.postponeScheduleItemDeadline(id: item.id, byDays: 1)
                            }
                        },
                        onDelete: {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                                app.deleteScheduleItem(id: item.id)
                            }
                        }
                    ) {
                        deadlineRow(item)
                            .padding(.vertical, 8)
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(
            tint: urgencyCardTint(for: urgency),
            tintStrength: urgencyTintStrength(for: urgency),
            cornerRadius: XRadius.card
        )
    }

    private func completedDeadlinesCard(_ completed: [ScheduleItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.24)) {
                    showsCompletedDeadlines.toggle()
                    if !showsCompletedDeadlines {
                        completedDisplayLimit = 15
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.green)
                    Text("已完成")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Text("\(completed.count) 项")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(showsCompletedDeadlines ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showsCompletedDeadlines {
                let visibleItems = Array(completed.prefix(completedDisplayLimit))
                let remaining = max(0, completed.count - visibleItems.count)

                VStack(spacing: 0) {
                    ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            Divider()
                                .padding(.leading, 34)
                        }
                        DeadlineSwipeRow(
                            showsPostpone: false,
                            onPostpone: {},
                            onDelete: {
                                withAnimation(.spring(response: 0.32, dampingFraction: 0.85)) {
                                    app.deleteScheduleItem(id: item.id)
                                }
                            }
                        ) {
                            deadlineRow(item)
                                .padding(.vertical, 8)
                        }
                    }

                    if remaining > 0 {
                        Divider()
                            .padding(.leading, 34)
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                completedDisplayLimit += 30
                            }
                        } label: {
                            Text("显示更多（还有 \(remaining) 项）")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color.accentColor)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 12)
                                .padding(.bottom, 2)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 12)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .xCard(cornerRadius: XRadius.card)
    }

    private func scheduleEmptyState<Actions: View>(
        icon: String,
        tint: Color,
        title: String,
        message: String,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        VStack(spacing: 12) {
            XIconBadge(systemName: icon, tint: tint, size: 52)
            VStack(spacing: 5) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }
            actions()
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }

    private func urgencyIconName(for urgency: ScheduleAggregator.DeadlineUrgency) -> String {
        switch urgency {
        case .overdue: return "exclamationmark.circle.fill"
        case .today: return "flame.fill"
        case .withinThreeDays: return "clock.fill"
        default: return "tray.full.fill"
        }
    }

    private func urgencyCardTint(for urgency: ScheduleAggregator.DeadlineUrgency) -> Color? {
        switch urgency {
        case .overdue: return .red
        case .today: return .orange
        default: return nil
        }
    }

    private func urgencyTintStrength(for urgency: ScheduleAggregator.DeadlineUrgency) -> Double {
        switch urgency {
        case .overdue: return 0.09
        case .today: return 0.08
        default: return 0
        }
    }

    private func urgencyHeaderColor(for urgency: ScheduleAggregator.DeadlineUrgency) -> Color {
        switch urgency {
        case .overdue: return .red
        case .today: return .orange
        case .withinThreeDays: return Color.accentColor
        default: return .secondary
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
        let activeTint: Color = kind.map(Self.color(for:)) ?? Color.accentColor
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.easeInOut(duration: 0.15)) {
                deadlineFilter = kind
                completedDisplayLimit = 15
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if count > 0 {
                    Text("\(count)")
                        .monospacedDigit()
                        .opacity(selected ? 0.88 : 0.68)
                }
            }
            .font(.footnote.weight(selected ? .semibold : .medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .foregroundStyle(selected ? .white : .primary)
            .background(
                selected ? activeTint : Color(.secondarySystemGroupedBackground),
                in: Capsule()
            )
            .overlay {
                if !selected {
                    Capsule().strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                }
            }
            .shadow(
                color: selected ? activeTint.opacity(0.24) : .clear,
                radius: 5,
                x: 0,
                y: 2
            )
        }
        .buttonStyle(.plain)
    }

    private func deadlineRow(_ item: ScheduleItem) -> some View {
        let displayCompleted = isDisplayCompleted(item)
        let accent = Self.color(for: item.kind)

        return HStack(alignment: .top, spacing: 12) {
            DeadlineCheckButton(
                isCompleted: displayCompleted,
                tint: accent,
                uncheckedTint: accent.opacity(0.8),
                size: 22,
                hitTarget: 44
            ) {
                handleToggleCompleted(item)
            }
            .padding(-11)
            .padding(.top, 1)

            Button {
                editingItem = item
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.title)
                            .font(.body.weight(.medium))
                            .strikethrough(displayCompleted)
                            .foregroundStyle(displayCompleted ? .secondary : .primary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if !displayCompleted, let deadline = item.resolvedDeadline {
                            countdownBadge(for: deadline)
                        }
                    }

                    deadlineContextLine(for: item, accent: accent, muted: displayCompleted)

                    Group {
                        if let deadline = item.resolvedDeadline {
                            Text("\(Self.dateTimeText(deadline)) 截止")
                                .monospacedDigit()
                        } else {
                            Text("未设截止时间")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .opacity(displayCompleted ? 0.65 : 1.0)
                .animation(.easeInOut(duration: 0.2), value: displayCompleted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(XRowPressStyle(cornerRadius: XRadius.inner))
        }
        .padding(.vertical, 4)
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

    // MARK: - 完成勾选缓冲动效（DDL 看板）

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

    @ViewBuilder
    private func deadlineContextLine(for item: ScheduleItem, accent: Color, muted: Bool) -> some View {
        let kindText = Text(item.displayTypeLabel)
            .fontWeight(.medium)
            .foregroundColor(muted ? .secondary : accent)

        let courseText: Text = {
            guard !item.courseName.isEmpty else { return Text("") }
            return Text(" · \(item.courseName)")
                .foregroundColor(.secondary)
        }()

        let taskText: Text = {
            guard let label = item.remainingTaskLabel else { return Text("") }
            return Text(" · ")
                .foregroundColor(.secondary)
            + Text(label)
                .foregroundColor(muted ? .secondary : .teal)
        }()

        let sourceText: Text = {
            guard item.source == .chaoxing else { return Text("") }
            if item.remoteStatusText == "待批阅" {
                return Text(" · ")
                    .foregroundColor(.secondary)
                + Text("待批阅")
                    .foregroundColor(muted ? .secondary : .indigo)
            }
            return Text(" · 学习通")
                .foregroundColor(.secondary)
        }()

        (kindText + courseText + taskText + sourceText)
            .font(.caption)
            .lineLimit(1)
    }

    private func countdownBadge(for deadline: Date) -> some View {
        let diff = deadline.timeIntervalSince(now)
        let text: String
        let tint: Color
        let urgentPill: Bool

        if diff < 0 {
            let hours = max(1, Int(-diff / 3600))
            text = hours >= 24 ? "已逾期 \(hours / 24) 天" : "已逾期 \(hours) 小时"
            tint = .red
            urgentPill = true
        } else if diff < 3600 {
            let mins = max(1, Int(diff / 60))
            text = "还剩 \(mins) 分钟"
            tint = .orange
            urgentPill = true
        } else if diff < 24 * 3600 {
            let hours = max(1, Int(diff / 3600))
            text = "还剩 \(hours) 小时"
            tint = .orange
            urgentPill = true
        } else {
            let days = calendar.dateComponents(
                [.day],
                from: calendar.startOfDay(for: now),
                to: calendar.startOfDay(for: deadline)
            ).day ?? 1
            text = days == 1 ? "明天截止" : "还剩 \(days) 天"
            tint = days <= 3 ? .orange : .secondary
            urgentPill = false
        }

        return Text(text)
            .font(.caption2.weight(urgentPill ? .semibold : .medium))
            .foregroundStyle(tint)
            .monospacedDigit()
            .padding(.horizontal, urgentPill ? 7 : 0)
            .padding(.vertical, urgentPill ? 2 : 0)
            .background {
                if urgentPill {
                    Capsule().fill(tint.opacity(0.12))
                }
            }
            .overlay {
                if urgentPill {
                    Capsule().strokeBorder(tint.opacity(0.22), lineWidth: 0.5)
                }
            }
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
        let trimmedLocation = item.location.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedLocation.isEmpty && !(item.source == .chaoxing && trimmedLocation == "学习通") {
            parts.append(trimmedLocation)
        }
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
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .xCard(
                    tint: app.chaoxingAuthExpired ? .orange : .blue,
                    tintStrength: 0.08,
                    cornerRadius: XRadius.callout
                )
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

// MARK: - 布局常量与顶栏切换器

private enum ScheduleLayout {
    static let timeColumnWidth: CGFloat = 52
    static let markerSize: CGFloat = 8
    static let markerSpacing: CGFloat = 10
    static let cardHorizontalPadding: CGFloat = 20
    static let cardCornerRadius: CGFloat = XRadius.card
    static func dividerLeadingInset(timeColumnWidth: CGFloat) -> CGFloat {
        cardHorizontalPadding + timeColumnWidth + markerSpacing * 2 + markerSize
    }
}

private struct ScheduleModeToggle: View {
    @Binding var displayMode: ScheduleDisplayMode
    let namespace: Namespace.ID
    let urgentSummary: (overdue: Int, urgent: Int)

    var body: some View {
        HStack(spacing: 2) {
            modeButton(.day, title: "时间线")
            modeButton(.deadlines, title: "待办")
        }
        .padding(3)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }

    private func modeButton(_ mode: ScheduleDisplayMode, title: String) -> some View {
        let isSelected = displayMode == mode
        let showsUrgentDot = mode == .deadlines && displayMode == .day && (urgentSummary.overdue > 0 || urgentSummary.urgent > 0)

        return Button {
            guard displayMode != mode else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                displayMode = mode
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if showsUrgentDot {
                    Circle()
                        .fill(urgentSummary.overdue > 0 ? Color.red : Color.orange)
                        .frame(width: 5.5, height: 5.5)
                }
            }
            .font(.footnote.weight(isSelected ? .semibold : .medium))
            .foregroundStyle(isSelected ? .primary : .secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background {
                if isSelected {
                    Capsule()
                        .fill(Color(.secondarySystemGroupedBackground))
                        .overlay {
                            Capsule().strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                        }
                        .shadow(color: Color.black.opacity(0.06), radius: 2, y: 1)
                        .matchedGeometryEffect(id: "scheduleModeThumb", in: namespace)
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
    let weekNumber: Int?
    let schedule: ScheduleAggregator.DaySchedule
    let calendar: Calendar
    let onSelectCourse: (CourseBlock) -> Void
    let onEditItem: (ScheduleItem) -> Void
    let onToggleCompleted: (ScheduleItem) -> Void
    let onPostponeDeadline: (ScheduleItem) -> Void
    let onDeleteItem: (ScheduleItem) -> Void

    @ScaledMetric(relativeTo: .subheadline) private var scaledTimeColumnWidth: CGFloat = ScheduleLayout.timeColumnWidth

    private var resolvedTimeColumnWidth: CGFloat {
        max(ScheduleLayout.timeColumnWidth, scaledTimeColumnWidth)
    }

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
        VStack(alignment: .leading, spacing: 10) {
            headerBar

            VStack(spacing: 0) {
                if !schedule.pinnedItems.isEmpty {
                    ForEach(Array(schedule.pinnedItems.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            rowDivider
                        }
                        ScheduleDayPinnedItemRow(
                            item: item,
                            today: today,
                            onEdit: { onEditItem(item) },
                            onToggleCompleted: { onToggleCompleted(item) },
                            onPostponeDeadline: { onPostponeDeadline(item) },
                            onDelete: { onDeleteItem(item) }
                        )
                    }

                    if !schedule.timelineEntries.isEmpty {
                        rowDivider
                    }
                }

                if !schedule.timelineEntries.isEmpty {
                    timelineSection
                }
            }
            .padding(.vertical, 8)
            .xCard(
                tint: isToday ? Color.accentColor : nil,
                tintStrength: 0.06,
                cornerRadius: XRadius.card
            )
        }
    }

    private var rowDivider: some View {
        Divider()
            .padding(.leading, ScheduleLayout.dividerLeadingInset(timeColumnWidth: resolvedTimeColumnWidth))
            .padding(.trailing, ScheduleLayout.cardHorizontalPadding)
    }

    private var headerBar: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let relativeTag {
                Text(relativeTag)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(isToday ? Color.accentColor : .primary)
                Text(Self.headerFormatter.string(from: dayDate))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            } else {
                Text(Self.dayFormatter.string(from: dayDate))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                Text(Self.weekdayFormatter.string(from: dayDate))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            if let weekNumber {
                Text("第 \(weekNumber) 周")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = ExamRecord.campusCalendar
        formatter.timeZone = ExamRecord.campusCalendar.timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter
    }()

    private static let weekdayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = ExamRecord.campusCalendar
        formatter.timeZone = ExamRecord.campusCalendar.timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "EEEE"
        return formatter
    }()

    @ViewBuilder
    private var timelineSection: some View {
        let entries = schedule.timelineEntries

        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
            if index > 0 {
                rowDivider
            }

            timelineRow(entry)
        }
    }

    @ViewBuilder
    private func timelineRow(_ entry: ScheduleAggregator.DayEntry) -> some View {
        switch entry {
        case .course(let block, let start, let end):
            let active = isToday && start <= today && today < end
            let isPast = isToday && end <= today
            let tint = CoursePalette.color(for: block)
            Button {
                onSelectCourse(block)
            } label: {
                ScheduleTimelineCard(
                    startText: ScheduleView.hmText(start),
                    endText: ScheduleView.hmText(end),
                    accent: isPast ? tint.opacity(0.35) : tint,
                    highlighted: active,
                    startTint: isPast ? .secondary : .primary,
                    muted: isPast
                ) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(block.name)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(isPast ? .secondary : .primary)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            if active {
                                ScheduleBadgePill(text: "进行中", tint: tint)
                            }
                        }
                        let detailParts = [
                            block.room.isEmpty ? nil : block.shortRoom,
                            block.teacher.isEmpty ? nil : block.teacher,
                            block.periodText
                        ].compactMap { $0 }
                        Text(detailParts.joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(isPast ? .tertiary : .secondary)
                            .lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)

        case .officialExam(let exam, let start, let end):
            let active = isToday && (end.map { start <= today && today < $0 } ?? false)
            let isPast = isToday && (end ?? start) <= today
            ScheduleTimelineCard(
                startText: ScheduleView.hmText(start),
                endText: end.map(ScheduleView.hmText) ?? "",
                accent: isPast ? CampusFeatureColors.exam.opacity(0.35) : CampusFeatureColors.exam,
                highlighted: active,
                startTint: isPast ? .secondary : .primary,
                muted: isPast
            ) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(exam.course.isEmpty ? exam.name : exam.course)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(isPast ? .secondary : .primary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if active {
                            ScheduleBadgePill(text: "进行中", tint: CampusFeatureColors.exam)
                        }
                    }
                    let loc = [
                        exam.room.isEmpty ? nil : exam.room,
                        exam.seat.isEmpty ? nil : "座位 \(exam.seat)"
                    ].compactMap { $0 }.joined(separator: " · ")
                    (
                        Text("考试")
                            .fontWeight(.medium)
                            .foregroundColor(isPast ? Color(.tertiaryLabel) : CampusFeatureColors.exam)
                        + Text(loc.isEmpty ? "" : " · \(loc)")
                            .foregroundColor(isPast ? Color(.tertiaryLabel) : .secondary)
                    )
                    .font(.footnote)
                    .lineLimit(1)
                }
            }

        case .item(let item):
            ScheduleDayTimelineItemRow(
                item: item,
                dayDate: dayDate,
                today: today,
                calendar: calendar,
                onEdit: { onEditItem(item) },
                onToggleCompleted: { onToggleCompleted(item) },
                onPostponeDeadline: { onPostponeDeadline(item) },
                onDelete: { onDeleteItem(item) }
            )
        }
    }
}

// MARK: - 日视图内部带本地完成动效缓冲的行组件

private struct ScheduleItemInlineMeta: View {
    let item: ScheduleItem
    let muted: Bool

    var body: some View {
        let accent = ScheduleView.color(for: item.kind)
        let mutedColor = Color(.tertiaryLabel)
        let baseMeta = ScheduleView.itemMetadata(item)
        let isAwaitingReview = item.remoteStatusText == "待批阅"

        var line = Text(item.displayTypeLabel)
            .fontWeight(.medium)
            .foregroundColor(muted ? mutedColor : accent)

        if isAwaitingReview {
            line = line
                + Text(" · ").foregroundColor(muted ? mutedColor : .secondary)
                + Text("待批阅").foregroundColor(muted ? mutedColor : .indigo)
        }
        if !baseMeta.isEmpty {
            line = line + Text(" · \(baseMeta)").foregroundColor(muted ? mutedColor : .secondary)
        }
        if item.source == .chaoxing && !isAwaitingReview {
            line = line + Text(" · 学习通").foregroundColor(muted ? mutedColor : .secondary)
        }
        if let taskLabel = item.remainingTaskLabel {
            line = line
                + Text(" · ").foregroundColor(muted ? mutedColor : .secondary)
                + Text(taskLabel).foregroundColor(muted ? mutedColor : .teal)
        }

        return line
            .font(.footnote)
            .lineLimit(1)
    }
}

private struct ScheduleDayPinnedItemRow: View {
    let item: ScheduleItem
    let today: Date
    let onEdit: () -> Void
    let onToggleCompleted: () -> Void
    let onPostponeDeadline: () -> Void
    let onDelete: () -> Void

    @State private var optimisticCompleted: Bool?
    @State private var commitTask: Task<Void, Never>?

    private var displayCompleted: Bool {
        optimisticCompleted ?? item.isCompleted
    }

    var body: some View {
        let accent = ScheduleView.color(for: item.kind)
        let deadline = item.resolvedDeadline
        let startText: String = {
            if let deadline { return ScheduleView.hmText(deadline) }
            return item.isAllDay ? "全天" : "待办"
        }()
        let endText: String = {
            if deadline != nil { return "截止" }
            return ""
        }()
        let startTint: Color = {
            if let deadline, deadline < today && !displayCompleted { return .red }
            if deadline != nil { return displayCompleted ? .secondary : .primary }
            return displayCompleted ? .secondary : accent
        }()

        ScheduleTimelineCard(
            startText: startText,
            endText: endText,
            accent: displayCompleted ? accent.opacity(0.35) : accent,
            highlighted: false,
            startTint: startTint,
            muted: displayCompleted
        ) {
            HStack(alignment: .center, spacing: 10) {
                Button(action: onEdit) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                            .font(.body.weight(.semibold))
                            .strikethrough(displayCompleted)
                            .foregroundStyle(displayCompleted ? .secondary : .primary)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        ScheduleItemInlineMeta(item: item, muted: displayCompleted)
                    }
                    .opacity(displayCompleted ? 0.65 : 1.0)
                    .animation(.easeInOut(duration: 0.2), value: displayCompleted)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if item.kind.supportsCompletion {
                    DeadlineCheckButton(
                        isCompleted: displayCompleted,
                        tint: accent,
                        uncheckedTint: accent,
                        size: 21,
                        hitTarget: 40
                    ) {
                        triggerToggle()
                    }
                }
            }
        }
        .onChange(of: item.isCompleted) { _, _ in
            optimisticCompleted = nil
        }
        .contextMenu {
            ScheduleDayItemContextMenu(
                item: item,
                displayCompleted: displayCompleted,
                onToggleCompleted: triggerToggle,
                onPostponeDeadline: onPostponeDeadline,
                onEdit: onEdit,
                onDelete: onDelete
            )
        }
    }

    private func triggerToggle() {
        if commitTask != nil {
            commitTask?.cancel()
            commitTask = nil
            withAnimation(.easeInOut(duration: 0.18)) {
                optimisticCompleted = nil
            }
            return
        }

        let becomingCompleted = !item.isCompleted
        if becomingCompleted {
            withAnimation(.easeInOut(duration: 0.2)) {
                optimisticCompleted = true
            }
            commitTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(320))
                guard !Task.isCancelled else { return }
                commitTask = nil
                onToggleCompleted()
            }
        } else {
            onToggleCompleted()
        }
    }
}

private struct ScheduleDayTimelineItemRow: View {
    let item: ScheduleItem
    let dayDate: Date
    let today: Date
    let calendar: Calendar
    let onEdit: () -> Void
    let onToggleCompleted: () -> Void
    let onPostponeDeadline: () -> Void
    let onDelete: () -> Void

    @State private var optimisticCompleted: Bool?
    @State private var commitTask: Task<Void, Never>?

    private var displayCompleted: Bool {
        optimisticCompleted ?? item.isCompleted
    }

    var body: some View {
        let moment = item.timelineMoment(on: dayDate, in: calendar)
        let start = moment?.sortDate ?? item.startDate ?? item.resolvedDeadline ?? dayDate
        let end = moment?.endDate ?? item.endDate ?? item.resolvedDeadline
        let startText = ScheduleView.hmText(start)
        let endText: String = {
            if let secondary = moment?.secondaryLabel {
                return secondary
            }
            if let end, end > start {
                return ScheduleView.hmText(end)
            }
            return ""
        }()
        let isToday = calendar.isDate(dayDate, inSameDayAs: today)
        let active = isToday && !displayCompleted && moment?.secondaryLabel == nil && (end.map { start <= today && today < $0 } ?? false)
        let isOverdue = item.kind.isDeadlineBased
            && moment?.secondaryLabel == "截止"
            && !displayCompleted
            && start < today
        let isPast: Bool = {
            if displayCompleted { return true }
            if !item.kind.isDeadlineBased || moment?.secondaryLabel == nil {
                return isToday && (end ?? start) <= today
            }
            return false
        }()
        let accent = ScheduleView.color(for: item.kind)

        ScheduleTimelineCard(
            startText: startText,
            endText: endText,
            accent: isPast ? accent.opacity(0.35) : accent,
            highlighted: active,
            startTint: isOverdue ? .red : (isPast ? .secondary : .primary),
            muted: isPast
        ) {
            HStack(alignment: .center, spacing: 10) {
                Button(action: onEdit) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(item.title)
                                .font(.body.weight(.semibold))
                                .strikethrough(displayCompleted)
                                .foregroundStyle(isPast ? .secondary : .primary)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            if active {
                                ScheduleBadgePill(text: "进行中", tint: accent)
                            }
                        }

                        ScheduleItemInlineMeta(item: item, muted: isPast)
                    }
                    .opacity(displayCompleted ? 0.65 : 1.0)
                    .animation(.easeInOut(duration: 0.2), value: displayCompleted)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if item.kind.supportsCompletion {
                    DeadlineCheckButton(
                        isCompleted: displayCompleted,
                        tint: accent,
                        uncheckedTint: accent,
                        size: 21,
                        hitTarget: 40
                    ) {
                        triggerToggle()
                    }
                }
            }
        }
        .onChange(of: item.isCompleted) { _, _ in
            optimisticCompleted = nil
        }
        .contextMenu {
            ScheduleDayItemContextMenu(
                item: item,
                displayCompleted: displayCompleted,
                onToggleCompleted: triggerToggle,
                onPostponeDeadline: onPostponeDeadline,
                onEdit: onEdit,
                onDelete: onDelete
            )
        }
    }

    private func triggerToggle() {
        if commitTask != nil {
            commitTask?.cancel()
            commitTask = nil
            withAnimation(.easeInOut(duration: 0.18)) {
                optimisticCompleted = nil
            }
            return
        }

        let becomingCompleted = !item.isCompleted
        if becomingCompleted {
            withAnimation(.easeInOut(duration: 0.2)) {
                optimisticCompleted = true
            }
            commitTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(320))
                guard !Task.isCancelled else { return }
                commitTask = nil
                onToggleCompleted()
            }
        } else {
            onToggleCompleted()
        }
    }
}

private struct ScheduleDayItemContextMenu: View {
    let item: ScheduleItem
    let displayCompleted: Bool
    let onToggleCompleted: () -> Void
    let onPostponeDeadline: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        if item.kind.supportsCompletion {
            Button(action: onToggleCompleted) {
                Label(
                    displayCompleted ? "标记为未完成" : "标记为已完成",
                    systemImage: displayCompleted ? "circle" : "checkmark.circle"
                )
            }
            if !displayCompleted {
                Button(action: onPostponeDeadline) {
                    Label("截止时间推迟 1 天", systemImage: "calendar.badge.plus")
                }
            }
        }
        Button(action: onEdit) {
            Label("编辑", systemImage: "pencil")
        }
        Button(role: .destructive, action: onDelete) {
            Label("删除", systemImage: "trash")
        }
    }
}

private struct ScheduleTimelineCard<Content: View>: View {
    let startText: String
    let endText: String
    let accent: Color
    let highlighted: Bool
    var startTint: Color = .primary
    var muted: Bool = false
    @ViewBuilder let content: () -> Content

    @ScaledMetric(relativeTo: .subheadline) private var markerTopInset: CGFloat = 6
    @ScaledMetric(relativeTo: .subheadline) private var scaledTimeColumnWidth: CGFloat = ScheduleLayout.timeColumnWidth

    private var resolvedTimeColumnWidth: CGFloat {
        max(ScheduleLayout.timeColumnWidth, scaledTimeColumnWidth)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(startText)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(startTint)
                    .lineLimit(1)
                    .fixedSize(horizontal: false, vertical: true)
                if !endText.isEmpty && endText != startText {
                    Text(endText)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(muted ? .tertiary : .secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: resolvedTimeColumnWidth, alignment: .leading)

            Circle()
                .fill(accent)
                .frame(width: ScheduleLayout.markerSize, height: ScheduleLayout.markerSize)
                .background {
                    if highlighted {
                        Circle()
                            .fill(accent.opacity(0.22))
                            .frame(width: ScheduleLayout.markerSize + 8, height: ScheduleLayout.markerSize + 8)
                    }
                }
                .padding(.top, markerTopInset)
                .padding(.horizontal, ScheduleLayout.markerSpacing)
                .accessibilityHidden(true)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, ScheduleLayout.cardHorizontalPadding)
        .padding(.vertical, 14)
        .background {
            if highlighted {
                RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [accent.opacity(0.11), accent.opacity(0.05)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous)
                            .strokeBorder(accent.opacity(0.22), lineWidth: 0.5)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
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
            .padding(.vertical, 2.5)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

private struct DeadlineSwipeRow<Content: View>: View {
    let showsPostpone: Bool
    let onPostpone: () -> Void
    let onDelete: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var offsetX: CGFloat = 0
    @State private var isOpen = false

    private var revealWidth: CGFloat {
        showsPostpone ? 116 : 62
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            if offsetX < -4 {
                HStack(spacing: 6) {
                    if showsPostpone {
                        Button {
                            closeRow()
                            onPostpone()
                        } label: {
                            VStack(spacing: 2) {
                                Image(systemName: "calendar.badge.plus")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("+1天")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .foregroundStyle(.white)
                            .frame(width: 50, height: 44)
                            .background(Color.orange, in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        closeRow()
                        onDelete()
                    } label: {
                        Image(systemName: "trash.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 50, height: 44)
                            .background(Color.red, in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.trailing, 2)
                .transition(.opacity)
            }

            rowContent
        }
        .clipped()
    }

    @ViewBuilder
    private var rowContent: some View {
        let base = content()
            .background(offsetX < -1 ? Color(.secondarySystemGroupedBackground) : Color.clear)
            .overlay {
                if isOpen {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            closeRow()
                        }
                }
            }
            .offset(x: offsetX)

        if #available(iOS 18.0, *) {
            base.gesture(
                HorizontalSwipePanGesture(
                    isOpen: isOpen,
                    revealWidth: revealWidth,
                    onChanged: { nextOffset in
                        offsetX = nextOffset
                    },
                    onEnded: { shouldOpen in
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            offsetX = shouldOpen ? -revealWidth : 0
                            isOpen = shouldOpen
                        }
                    }
                )
            )
        } else {
            base
        }
    }

    private func closeRow() {
        withAnimation(.spring(response: 0.26, dampingFraction: 0.85)) {
            offsetX = 0
            isOpen = false
        }
    }
}

@available(iOS 18.0, *)
private struct HorizontalSwipePanGesture: UIGestureRecognizerRepresentable {
    let isOpen: Bool
    let revealWidth: CGFloat
    let onChanged: (CGFloat) -> Void
    let onEnded: (Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(isOpen: isOpen)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.cancelsTouchesInView = true
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.isOpen = isOpen
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let dx = recognizer.translation(in: recognizer.view).x
        let base = isOpen ? -revealWidth : 0
        switch recognizer.state {
        case .began, .changed:
            let next = min(0, max(-revealWidth - 18, base + dx))
            onChanged(next)
        case .ended, .cancelled, .failed:
            let projected = base + dx
            let velocityX = recognizer.velocity(in: recognizer.view).x
            let shouldOpen = projected < -revealWidth * 0.45 || velocityX < -420
            onEnded(shouldOpen && velocityX <= 300)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isOpen: Bool

        init(isOpen: Bool) {
            self.isOpen = isOpen
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let view = pan.view else { return false }
            let v = pan.velocity(in: view)
            let t = pan.translation(in: view)
            guard abs(v.x) > abs(v.y) * 1.8, abs(v.x) > 40 else { return false }
            if !isOpen && (v.x >= 0 || t.x > 0) { return false }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }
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
