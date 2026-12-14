import SwiftUI
import UIKit

struct HomeView: View {

    @EnvironmentObject var app: AppState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.campusNavigation) private var navigate
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()
    @State private var calendarInfo: CalendarService.Info?
    @State private var destination: HomeDestination?
    @State private var showsGreeting = false
    @State private var showsContent = false
    @State private var showsAddCourse = false
    @State private var showsTimetableSettings = false
    @State private var showsUniversalImport = false
    @State private var showsAddScheduleItem = false
    @State private var addingScheduleKind: ScheduleItemKind = .homework
    @State private var editingScheduleItem: ScheduleItem?
    @State private var pendingToggleIDs: Set<String> = []
    @State private var pendingToggleTasks: [String: Task<Void, Never>] = [:]
    @AppStorage(TimetableDisplaySettings.hideRemoteCoursesKey) private var hideRemoteCourses = true
    @AppStorage(ScheduleDisplaySettings.includeOnlineExamInNextExamKey) private var includeOnlineExamInNextExam = false

    private let campusCalendar = ExamRecord.campusCalendar

    private enum HomeDestination: Hashable {
        case electricity
        case calendar
        case exam
        case schedule(ScheduleDisplayMode)
    }

    private var usesWorkspace: Bool {
        UIDevice.current.userInterfaceIdiom == .pad || horizontalSizeClass == .regular
    }

    private func openHomePage(_ page: CampusPage) {
        if app.isGraduateMode && !app.isGraduateCASBound && page == .electricity {
            app.requestGraduateCASBind {
                openHomePage(page)
            }
            return
        }
        if usesWorkspace {
            navigate?(page)
        } else {
            switch page {
            case .electricity: destination = .electricity
            case .calendar: destination = .calendar
            case .exam: destination = .exam
            case .schedule: destination = .schedule(.day)
            default: navigate?(page)
            }
        }
    }

    private func openSchedule(_ mode: ScheduleDisplayMode) {
        if usesWorkspace {
            navigate?(.schedule)
        } else {
            destination = .schedule(mode)
        }
    }

    // MARK: - 问候语

    /// 按时间段换问候语。分界点：5:00 早起、11:30 午饭、13:30 下午、18:00 晚上、22:30 晚安。
    private var greeting: String {
        CampusGreeting.text(at: now)
    }

    // MARK: - 今日 / 明日日程

    private var activeOccurrences: [CourseOccurrence] {
        app.hasHomeTimetable ? app.reminderOccurrences : []
    }

    private var todaySchedule: ScheduleAggregator.DaySchedule {
        ScheduleAggregator.daySchedule(
            for: now,
            occurrences: activeOccurrences,
            weekOneMonday: app.reminderMonday,
            periodSchedule: app.periodSchedule,
            hideRemoteCourses: hideRemoteCourses,
            officialExams: app.activeOfficialExams,
            items: app.scheduleItems,
            calendar: campusCalendar
        )
    }

    private var todayRemainingTimeline: [ScheduleAggregator.DayEntry] {
        let dayStart = campusCalendar.startOfDay(for: now)
        return todaySchedule.timelineEntries.filter { entry in
            if case .item(let item) = entry, item.isCompleted {
                return false
            }
            let end = entry.endDate(on: dayStart, in: campusCalendar) ?? entry.sortDate(on: dayStart, in: campusCalendar)
            return end > now
        }
    }

    private var todayRemainingPinned: [ScheduleItem] {
        todaySchedule.pinnedItems.filter { !$0.isCompleted }
    }

    private var showingTomorrow: Bool {
        todayRemainingTimeline.isEmpty && todayRemainingPinned.isEmpty
    }

    private var nextDay: Date? {
        campusCalendar.date(byAdding: .day, value: 1, to: now)
    }

    private var tomorrowSchedule: ScheduleAggregator.DaySchedule {
        guard let nextDay else {
            return ScheduleAggregator.DaySchedule(date: now, pinnedItems: [], timelineEntries: [])
        }
        return ScheduleAggregator.daySchedule(
            for: nextDay,
            occurrences: activeOccurrences,
            weekOneMonday: app.reminderMonday,
            periodSchedule: app.periodSchedule,
            hideRemoteCourses: hideRemoteCourses,
            officialExams: app.activeOfficialExams,
            items: app.scheduleItems,
            calendar: campusCalendar
        )
    }

    private var tomorrowRemainingTimeline: [ScheduleAggregator.DayEntry] {
        tomorrowSchedule.timelineEntries.filter { entry in
            if case .item(let item) = entry, item.isCompleted {
                return false
            }
            return true
        }
    }

    private var displayedPinned: [ScheduleItem] {
        showingTomorrow ? tomorrowSchedule.pinnedItems.filter { !$0.isCompleted } : todayRemainingPinned
    }

    private var displayedTimeline: [ScheduleAggregator.DayEntry] {
        showingTomorrow ? tomorrowRemainingTimeline : todayRemainingTimeline
    }

    private var todayCoursesCount: Int {
        todayRemainingTimeline.reduce(0) { count, entry in
            if case .course = entry { return count + 1 }
            return count
        }
    }

    private var todayTotalCoursesCount: Int {
        todaySchedule.timelineEntries.reduce(0) { count, entry in
            if case .course = entry { return count + 1 }
            return count
        }
    }

    private var tomorrowWeekdayLabel: String {
        guard let nextDay else { return "" }
        return "周" + weekdayNames[ScheduleAggregator.isoWeekday(of: nextDay, in: campusCalendar) - 1]
    }

    private var todayWeekdayLabel: String {
        "周" + weekdayNames[ScheduleAggregator.isoWeekday(of: now, in: campusCalendar) - 1]
    }

    private let weekdayNames = ["一", "二", "三", "四", "五", "六", "日"]

    // MARK: - 近期 DDL

    private var upcomingDeadlines: [ScheduleItem] {
        ScheduleAggregator.upcomingDeadlines(from: app.scheduleItems, limit: 3, now: now, calendar: campusCalendar)
    }

    // MARK: - 放假/开学

    private struct HolidayEvent {
        let title: String
        let date: Date
        let dateText: String
        let days: Int
    }

    private static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let dayTextFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M月d日"
        return f
    }()

    /// 校历里缓存的下一个「开学 / 放假」
    private var nextHoliday: HolidayEvent? {
        guard let info = calendarInfo, !info.semesters.isEmpty else { return nil }
        let today = Calendar.current.startOfDay(for: Date())
        var candidates: [(String, Date)] = []

        for (index, span) in info.semesters.enumerated() {
            if let start = Self.dayKeyFormatter.date(from: span.start) {
                candidates.append(("\(span.label)开学", start))
            }
            if index < info.semesters.count - 1,
               let end = Self.dayKeyFormatter.date(from: span.end),
               let dayAfter = Calendar.current.date(byAdding: .day, value: 1, to: end) {
                candidates.append((index == 0 ? "放寒假" : "放暑假", dayAfter))
            }
        }
        if let last = info.semesters.last, let end = Self.dayKeyFormatter.date(from: last.end),
           let dayAfter = Calendar.current.date(byAdding: .day, value: 1, to: end) {
            candidates.append(("放暑假", dayAfter))
        }

        return candidates
            .filter { $0.1 >= today }
            .sorted { $0.1 < $1.1 }
            .first
            .map { title, date in
                HolidayEvent(
                    title: title,
                    date: date,
                    dateText: Self.dayTextFormatter.string(from: date),
                    days: Calendar.current.dateComponents([.day], from: today, to: date).day ?? 0
                )
            }
    }

    private func holidayCard(_ event: HolidayEvent) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(event.title)还有")
                .font(.headline)
                .lineLimit(1)
            Text(event.days == 0 ? "今天" : "\(event.days) 天")
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .foregroundStyle(.teal)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(event.dateText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    // MARK: - 视图

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                homeOverview(width: proxy.size.width, height: proxy.size.height)
            }
            .background {
                ZStack(alignment: .top) {
                    Color(.systemGroupedBackground)
                    homeBackground
                }
                .ignoresSafeArea()
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .campusSidebarToolbar()
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $destination) { dest in
                switch dest {
                case .electricity: ElectricityView()
                case .calendar: SchoolCalendarView()
                case .exam: ExamView()
                case .schedule(let mode): ScheduleView(initialMode: mode)
                }
            }
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now = $0 }
        .onAppear {
            now = Date()
            if !app.isStandaloneMode {
                calendarInfo = CalendarCache.load()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = Date() }
        }
        .onReceive(NotificationCenter.default.publisher(for: CalendarCache.didChange)) { _ in
            if !app.isStandaloneMode {
                calendarInfo = CalendarCache.load()
            }
        }
        .sheet(isPresented: $showsAddCourse) {
            TimetableEditSheet(operation: .add, week: max(1, app.homeWeek))
        }
        .sheet(isPresented: $showsTimetableSettings) {
            TimetableSettingsSheet()
        }
        .sheet(isPresented: $showsUniversalImport) {
            UniversalImportSheet()
        }
        .sheet(isPresented: $showsAddScheduleItem) {
            ScheduleItemEditorSheet(initialKind: addingScheduleKind)
        }
        .sheet(item: $editingScheduleItem) { item in
            ScheduleItemEditorSheet(editingItem: item)
        }
        .task {
            guard !app.hasPlayedIntro else {
                showsGreeting = true
                showsContent = true
                return
            }
            app.hasPlayedIntro = true
            withAnimation(.smooth(duration: 0.8)) { showsGreeting = true }
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation(.smooth(duration: 0.8)) { showsContent = true }
        }
    }

    // MARK: - 首页

    private func homeOverview(width: CGFloat, height: CGFloat) -> some View {
        let _ = app.periodSchedule
        let hasSupporting = !app.isStandaloneMode || !upcomingDeadlines.isEmpty || nextExamItem != nil
        let wide = hasSupporting && width >= 740 && !dynamicTypeSize.isAccessibilitySize
        let layout = wide
            ? AnyLayout(AlignedHomeColumns())
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))

        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if showsGreeting {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(now.formatted(.dateTime.month(.wide).day().weekday(.wide)))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(greeting)
                            .font(.largeTitle.bold())
                        Text(statusLine)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .transition(.offset(y: 40).combined(with: .opacity))
                }

                if showsContent {
                    if app.isStandaloneMode && app.reminderOccurrences.isEmpty && app.scheduleItems.isEmpty {
                        standaloneOverviewCard
                            .transition(.offset(y: 40).combined(with: .opacity))
                    } else if app.isStandaloneMode {
                        VStack(alignment: .leading, spacing: 20) {
                            overviewButton(.schedule, fillHeight: false) {
                                scheduleOverview
                            }
                            if !upcomingDeadlines.isEmpty {
                                upcomingDDLCard
                            }
                            if let exam = nextExamItem {
                                overviewButton(.exam, fillHeight: false) {
                                    examCard(exam)
                                }
                            }
                        }
                        .transition(.offset(y: 40).combined(with: .opacity))
                    } else {
                        layout {
                            VStack(alignment: .leading, spacing: 20) {
                                overviewButton(.schedule, fillHeight: wide && upcomingDeadlines.isEmpty) {
                                    scheduleOverview
                                }
                                if !upcomingDeadlines.isEmpty {
                                    upcomingDDLCard
                                }
                            }

                            supportingCards(fillHeight: wide)
                        }
                        .transition(.offset(y: 40).combined(with: .opacity))
                    }

                    if let fetchedAt = app.homeFetchedAt {
                        Label("课表更新于 \(fetchedAt.formatted(date: .abbreviated, time: .shortened))", systemImage: "arrow.clockwise")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(width >= 600 ? 28 : 20)
            .padding(.top, height < 500 ? 24 : 100)
            .frame(maxWidth: 1180, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }

    @ViewBuilder
    private var standaloneOverviewCard: some View {
        let shape = RoundedRectangle(cornerRadius: 20)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("还没有课程")
                    .font(.title3.weight(.semibold))
                Text("可以从学校教务系统导入课表，或手动添加课程、日程与作息。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Button {
                showsUniversalImport = true
            } label: {
                Label("从教务系统导入", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            HStack(spacing: 12) {
                Button {
                    showsAddCourse = true
                } label: {
                    Label("手动添加课程", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    showsTimetableSettings = true
                } label: {
                    Text("作息与学期")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            Button {
                addingScheduleKind = .event
                showsAddScheduleItem = true
            } label: {
                Label("添加日程 / 作业 DDL", systemImage: "checklist")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: shape)
    }

    private func supportingCards(fillHeight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if app.isGraduateMode {
                if !usesWorkspace && !dynamicTypeSize.isAccessibilitySize {
                    HStack(alignment: .top, spacing: 12) {
                        overviewButton(.electricity, fillHeight: true) { electricityCard }
                        if let holiday = nextHoliday {
                            overviewButton(.calendar, fillHeight: true) { holidayCard(holiday) }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    if nextExamItem != nil {
                        examOverview(fillHeight: false)
                    }
                } else {
                    overviewButton(.electricity, fillHeight: fillHeight) { electricityCard }
                    if nextExamItem != nil {
                        examOverview(fillHeight: fillHeight)
                    }
                    if let holiday = nextHoliday {
                        overviewButton(.calendar, fillHeight: fillHeight) { holidayCard(holiday) }
                    }
                }
            } else if !usesWorkspace && !dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 12) {
                    overviewButton(.electricity, fillHeight: true) { electricityCard }
                    if let holiday = nextHoliday {
                        overviewButton(.calendar, fillHeight: true) { holidayCard(holiday) }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                examOverview(fillHeight: false)
            } else {
                overviewButton(.electricity, fillHeight: fillHeight) { electricityCard }
                examOverview(fillHeight: fillHeight)
                if let holiday = nextHoliday {
                    overviewButton(.calendar, fillHeight: fillHeight) { holidayCard(holiday) }
                }
            }
        }
    }

    private func examOverview(fillHeight: Bool) -> some View {
        overviewButton(.exam, fillHeight: fillHeight) {
            if let exam = nextExamItem {
                examCard(exam)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("考试安排").font(.headline)
                    Text("暂无待考科目").font(.subheadline).foregroundStyle(.secondary)
                    Text("查看或添加考试")
                        .font(.subheadline)
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
    }

    private func overviewButton<Content: View>(
        _ page: CampusPage,
        fillHeight: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20)
        return Button { openHomePage(page) } label: {
            content()
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
                .background(Color(.secondarySystemGroupedBackground), in: shape)
                .contentShape(.interaction, shape)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
    }

    // MARK: - 近期 DDL 卡片（独立交互按钮，避免按钮嵌套）

    private var upcomingDDLCard: some View {
        let shape = RoundedRectangle(cornerRadius: 20)
        let summary = ScheduleAggregator.urgentDeadlineCount(from: app.scheduleItems, now: now, calendar: campusCalendar)
        let badgeCount = summary.overdue + summary.urgent

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Button {
                    openSchedule(.deadlines)
                } label: {
                    HStack(spacing: 8) {
                        Text("近期 DDL")
                            .font(.headline)
                        if badgeCount > 0 {
                            Text("\(badgeCount)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(summary.overdue > 0 ? .red : .orange)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(
                                    (summary.overdue > 0 ? Color.red : Color.orange).opacity(0.14),
                                    in: Capsule()
                                )
                        }
                        Spacer(minLength: 4)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary)

                Button {
                    addingScheduleKind = .homework
                    showsAddScheduleItem = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("添加作业或DDL")
            }

            Divider()

            ForEach(upcomingDeadlines) { item in
                let displayCompleted = pendingToggleIDs.contains(item.id) ? !item.isCompleted : item.isCompleted
                let tint = deadlineTint(item)
                HStack(spacing: 10) {
                    DeadlineCheckButton(
                        isCompleted: displayCompleted,
                        tint: .accentColor,
                        uncheckedTint: tint,
                        size: 20,
                        hitTarget: 28
                    ) {
                        handleHomeToggleCompleted(item)
                    }

                    Button {
                        editingScheduleItem = item
                    } label: {
                        HStack(alignment: .center, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title)
                                    .font(.subheadline.weight(.medium))
                                    .strikethrough(displayCompleted)
                                    .foregroundStyle(displayCompleted ? .secondary : .primary)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    if !item.courseName.isEmpty {
                                        Text(item.courseName)
                                    }
                                    if let taskLabel = item.remainingTaskLabel {
                                        Text(taskLabel)
                                            .foregroundStyle(.teal)
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            if let deadline = item.resolvedDeadline {
                                Text(ddlRelativeText(deadline))
                                    .font(.caption.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundStyle(deadline < now ? .red : .secondary)
                            }
                        }
                        .opacity(displayCompleted ? 0.65 : 1.0)
                        .animation(.easeInOut(duration: 0.2), value: displayCompleted)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.primary)
                }
                if item.id != upcomingDeadlines.last?.id {
                    Divider()
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: shape)
    }

    private func handleHomeToggleCompleted(_ item: ScheduleItem) {
        if let existingTask = pendingToggleTasks[item.id] {
            existingTask.cancel()
            pendingToggleTasks.removeValue(forKey: item.id)
            withAnimation(.easeInOut(duration: 0.18)) {
                _ = pendingToggleIDs.remove(item.id)
            }
            return
        }

        if !item.isCompleted {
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

    private func deadlineTint(_ item: ScheduleItem) -> Color {
        switch item.kind {
        case .homework: return .orange
        case .onlineExam, .customExam: return CampusFeatureColors.exam
        case .onlineStudy: return .teal
        case .event: return .blue
        }
    }

    private func ddlRelativeText(_ deadline: Date) -> String {
        let diff = deadline.timeIntervalSince(now)
        if diff < 0 {
            return "已逾期"
        }
        if campusCalendar.isDate(deadline, inSameDayAs: now) {
            return "今天 \(hmText(deadline))"
        }
        let days = campusCalendar.dateComponents(
            [.day],
            from: campusCalendar.startOfDay(for: now),
            to: campusCalendar.startOfDay(for: deadline)
        ).day ?? 1
        if days == 1 { return "明天 \(hmText(deadline))" }
        return "\(days)天后"
    }

    // MARK: - 今日日程卡片

    private var scheduleTitle: String {
        if showingTomorrow {
            if displayedPinned.isEmpty && displayedTimeline.isEmpty {
                return "明天没有日程，好好休息下吧"
            }
            let hasOnlyCourses = displayedPinned.isEmpty && displayedTimeline.allSatisfy {
                if case .course = $0 { return true }
                return false
            }
            return hasOnlyCourses ? "明天要上这些课：" : "明天有这些安排："
        }
        let hasOnlyCourses = todayRemainingPinned.isEmpty && todayRemainingTimeline.allSatisfy {
            if case .course = $0 { return true }
            return false
        }
        if hasOnlyCourses {
            if currentCourseEntry != nil { return "今天还有这些课：" }
            return todayCoursesCount == todayTotalCoursesCount ? "今天要上这些课：" : "今天还有这些课："
        }
        return "今日日程"
    }

    private var currentCourseEntry: ScheduleAggregator.DayEntry? {
        todayRemainingTimeline.first { entry in
            guard case .course(_, let start, let end) = entry else { return false }
            return start <= now && now < end
        }
    }

    private var scheduleOverview: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(scheduleTitle)
                    .font(.title3.weight(.semibold))
                Spacer()
                Text(showingTomorrow ? tomorrowWeekdayLabel : todayWeekdayLabel)
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Divider()

            if displayedPinned.isEmpty && displayedTimeline.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "sun.horizon.fill")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(.teal)
                        .frame(width: 60, height: 60)
                        .background(Color.teal.opacity(0.08), in: Circle())
                    Text("明天没有日程安排").font(.headline)
                    Text("点击查看日程或添加作业、考试安排")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            } else {
                ForEach(displayedPinned) { item in
                    pinnedOverviewRow(item)
                    if item.id != displayedPinned.last?.id || !displayedTimeline.isEmpty {
                        Divider()
                    }
                }
                ForEach(displayedTimeline) { entry in
                    dayEntryOverviewRow(entry)
                    if entry.id != displayedTimeline.last?.id {
                        Divider()
                    }
                }
            }
        }
    }

    private func pinnedOverviewRow(_ item: ScheduleItem) -> some View {
        let tint = deadlineTint(item)
        return HStack(alignment: .center, spacing: 14) {
            Text(item.isAllDay ? "全天" : "DDL")
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 54, alignment: .leading)

            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(item.kind.shortLabel)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(tint)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(tint.opacity(0.14), in: Capsule())
                    }
                    let sub = [
                        item.courseName.isEmpty ? nil : item.courseName,
                        item.remainingTaskLabel,
                        item.location.isEmpty ? nil : item.location
                    ].compactMap { $0 }.joined(separator: " · ")
                    if !sub.isEmpty {
                        Text(sub)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                if let deadline = item.resolvedDeadline {
                    Text(hmText(deadline))
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(deadline < now ? .red : .secondary)
                }
            }
            .padding(.leading, 14)
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(tint)
                    .frame(width: 3)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func dayEntryOverviewRow(_ entry: ScheduleAggregator.DayEntry) -> some View {
        switch entry {
        case .course(let block, let start, let end):
            courseOverviewRow(block, start: start, end: end)

        case .officialExam(let exam, let start, let end):
            let active = !showingTomorrow && (end.map { start <= now && now < $0 } ?? false)
            scheduleTimelineRow(
                startText: hmText(start),
                endText: end.map(hmText) ?? "",
                title: exam.course.isEmpty ? exam.name : exam.course,
                subtitle: [exam.room, exam.seat.isEmpty ? "" : "座位 \(exam.seat)"].filter { !$0.isEmpty }.joined(separator: " · "),
                tint: CampusFeatureColors.exam,
                badge: active ? "正在考" : "考试",
                highlighted: active
            )

        case .item(let item):
            let displayDay = campusCalendar.startOfDay(for: showingTomorrow ? (nextDay ?? now) : now)
            let moment = item.timelineMoment(on: displayDay, in: campusCalendar)
            let start = moment?.sortDate ?? item.startDate ?? item.resolvedDeadline ?? now
            let end = moment?.endDate ?? item.endDate ?? item.resolvedDeadline
            let endText: String = {
                if let secondary = moment?.secondaryLabel {
                    return secondary
                }
                if let end, end > start {
                    return hmText(end)
                }
                return ""
            }()
            let active = !showingTomorrow && moment?.secondaryLabel == nil && (end.map { start <= now && now < $0 } ?? false)
            let tint = deadlineTint(item)
            scheduleTimelineRow(
                startText: hmText(start),
                endText: endText,
                title: item.title,
                subtitle: [
                    item.courseName.isEmpty ? nil : item.courseName,
                    item.remainingTaskLabel,
                    item.location.isEmpty ? nil : item.location
                ].compactMap { $0 }.joined(separator: " · "),
                tint: tint,
                badge: active ? "进行中" : item.kind.shortLabel,
                highlighted: active
            )
        }
    }

    private func scheduleTimelineRow(
        startText: String,
        endText: String,
        title: String,
        subtitle: String,
        tint: Color,
        badge: String?,
        highlighted: Bool
    ) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(startText).font(.headline)
                if !endText.isEmpty && endText != startText {
                    Text(endText).font(.caption).foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .frame(width: 54, alignment: .leading)

            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.headline)
                    if !subtitle.isEmpty {
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if let badge {
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(tint.opacity(0.15), in: Capsule())
                        .fixedSize()
                }
            }
            .padding(.leading, 14)
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(tint)
                    .frame(width: 3)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(highlighted ? tint.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
    }

    private func courseOverviewRow(_ block: CourseBlock, start: Date, end: Date) -> some View {
        let tint = CoursePalette.color(for: block)
        let active = !showingTomorrow && start <= now && now < end
        let next = !showingTomorrow && currentCourseEntry == nil && todayRemainingTimeline.first(where: {
            if case .course = $0 { return true }
            return false
        })?.id == "course-\(block.id)-\(Int(start.timeIntervalSince1970))"
        let badge: String? = active ? "正在上" : next ? "下一节" : nil

        return HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(hmText(start))
                    .font(.headline)
                Text(hmText(end))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .frame(width: 54, alignment: .leading)

            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(block.name).font(.headline)
                    if !block.room.isEmpty {
                        Label(block.shortRoom, systemImage: "location.fill")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !block.teacher.isEmpty {
                        Text(block.teacher).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if let badge {
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(tint.opacity(0.15), in: Capsule())
                        .fixedSize()
                }
            }
            .padding(.leading, 14)
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(tint)
                    .frame(width: 3)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(badge == nil ? Color.clear : tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    /// 顶部那片浅蓝渐变，往下化到页面底色，跟健康 App 的摘要页一个意思
    private var homeBackground: some View {
        LinearGradient(
            stops: [
                .init(color: Color(red: 0.16, green: 0.44, blue: 0.94).opacity(0.34), location: 0),
                .init(color: Color(red: 0.40, green: 0.66, blue: 0.98).opacity(0.16), location: 0.55),
                .init(color: Color(.systemGroupedBackground).opacity(0), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 300)
        .frame(maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
    }

    // MARK: - 顶部那行状态

    /// 第 N 周 · 今天还有 2 节课 · 2 项 DDL 临近 · 下次考试还有 6 天
    private var statusLine: String {
        var parts: [String] = []
        if app.hasHomeTimetable, app.homeWeek > 0 {
            parts.append("第 \(app.homeWeek) 周")
        }
        if todayCoursesCount == 0 {
            parts.append("今天没课了")
        } else {
            parts.append("今天还有 \(todayCoursesCount) 节课")
        }
        let ddlCount = ScheduleAggregator.urgentDeadlineCount(from: app.scheduleItems, now: now, calendar: campusCalendar)
        if ddlCount.overdue > 0 {
            parts.append("\(ddlCount.overdue) 项 DDL 已逾期")
        } else if ddlCount.urgent > 0 {
            parts.append("\(ddlCount.urgent) 项 DDL 临近")
        }
        if let exam = nextExamItem, let days = exam.daysUntil(from: now, in: campusCalendar) {
            parts.append(days <= 0 ? "今天有考试" : "下次考试还有 \(days) 天")
        }
        return parts.joined(separator: " · ")
    }

    private var nextExamItem: ExamDisplayItem? {
        ScheduleAggregator.nextUpcomingExam(
            officialExams: app.activeOfficialExams,
            scheduleItems: app.scheduleItems,
            includeOnlineExams: includeOnlineExamInNextExam,
            now: now,
            calendar: campusCalendar
        )
    }

    private func examCard(_ item: ExamDisplayItem) -> some View {
        let exam = item.exam
        let days = item.daysUntil(from: now, in: campusCalendar)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("下一场考试")
                    .font(.headline)
                if item.isOnline {
                    Text("线上")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.teal)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.teal.opacity(0.14), in: Capsule())
                }
                Spacer(minLength: 8)
                if let days {
                    Text(days <= 0 ? "今天" : "还有 \(days) 天")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.orange)
                }
            }

            Text(exam.course)
                .font(.title3.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 3) {
                if !exam.time.isEmpty {
                    Text(exam.time)
                }
                HStack(spacing: 6) {
                    if !exam.room.isEmpty { Text(exam.room) }
                    if !exam.seat.isEmpty {
                        if !exam.room.isEmpty { Text("·") }
                        Text("座位 \(exam.seat)")
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    /// 电费卡片：余额低于 10 度变黄
    private var electricityCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(app.electricityBalanceLabel)
                    .font(.headline)
                if app.electricityLoading {
                    ProgressView().controlSize(.mini)
                }
            }

            if app.isGraduateMode && !app.isGraduateCASBound {
                Text("绑定统一身份认证后查看")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else if let balance = app.electricityBalance {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(balance)
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .foregroundStyle(app.isLowBalance ? Color.orange : Color.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(app.electricityUnit)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(electricityCaption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if app.dorm == nil {
                Text("还没选宿舍")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(app.electricityError == nil ? "还没查到" : "查询失败")
                    .font(.caption)
                    .foregroundStyle(app.electricityError == nil ? Color.secondary : Color.red)
                    .lineLimit(1)
            }
        }
    }

    private var electricityCaption: String {
        var parts: [String] = []
        if let dorm = app.dorm { parts.append(dorm.buildName.isEmpty ? dorm.roomName : dorm.buildName) }
        if let checked = app.electricityCheckedAt {
            parts.append(checked.formatted(date: .omitted, time: .shortened))
        }
        return parts.joined(separator: " · ")
    }

    private func hmText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = campusCalendar
        formatter.timeZone = campusCalendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

#Preview {
    HomeView()
        .environmentObject(AppState())
}

/// 两列使用各自的自然高度测量，再共同填充较高的一列，保持卡片组上下对齐。
private struct AlignedHomeColumns: Layout {
    private let spacing: CGFloat = 20

    private func widths(_ width: CGFloat) -> (main: CGFloat, secondary: CGFloat) {
        let secondary = min(260, width * 0.35)
        return (max(0, width - secondary - spacing), secondary)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 900
        let columns = widths(width)
        let main = subviews[0].sizeThatFits(ProposedViewSize(width: columns.main, height: nil))
        let secondary = subviews[1].sizeThatFits(ProposedViewSize(width: columns.secondary, height: nil))
        return CGSize(width: width, height: max(main.height, secondary.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let columns = widths(bounds.width)
        subviews[0].place(at: bounds.origin, anchor: .topLeading,
                          proposal: ProposedViewSize(width: columns.main, height: bounds.height))
        subviews[1].place(at: CGPoint(x: bounds.minX + columns.main + spacing, y: bounds.minY), anchor: .topLeading,
                          proposal: ProposedViewSize(width: columns.secondary, height: bounds.height))
    }
}
