import SwiftUI
import UIKit

struct HomeView: View {

    @Binding var openExamRequest: Bool
    @EnvironmentObject var app: AppState

    init(openExamRequest: Binding<Bool> = .constant(false)) {
        _openExamRequest = openExamRequest
    }
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.campusNavigation) private var navigate
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()
    @State private var calendarInfo: CalendarService.Info?
    @State private var cachedSnapshot: HomeCachedSnapshot?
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
    @AppStorage(TimetableScheduleHubView.segmentStorageKey) private var timetableHubSegmentRaw: String = TimetableScheduleHubView.Segment.timetable.rawValue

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

    private func openTimetableTab() {
        if usesWorkspace {
            let target: CampusPage = timetableHubSegmentRaw == TimetableScheduleHubView.Segment.schedule.rawValue ? .schedule : .timetable
            navigate?(target)
        } else {
            navigate?(.timetable)
        }
    }

    // MARK: - 问候语与首页快照缓存

    private struct SnapshotKey: Equatable {
        let minuteBucket: Int
        let hasHomeTimetable: Bool
        let occurrences: [CourseOccurrence]
        let reminderMonday: Date
        let periodSchedule: PeriodScheduleConfig
        let hideRemoteCourses: Bool
        let includeOnlineExamInNextExam: Bool
        let officialExams: [ExamRecord]
        let scheduleItems: [ScheduleItem]
        let homeWeek: Int
        let isStandaloneMode: Bool
        let calendarFetchedAt: Date?
    }

    private struct HomeCachedSnapshot {
        let referenceNow: Date
        let dateHeaderText: String
        let greeting: String
        let showingTomorrow: Bool
        let displayedPinned: [ScheduleItem]
        let displayedTimeline: [ScheduleAggregator.DayEntry]
        let todayCoursesCount: Int
        let todayTotalCoursesCount: Int
        let currentCourseID: String?
        let nextCourseID: String?
        let scheduleTitle: String
        let weekdayLabel: String
        let upcomingDeadlines: [ScheduleItem]
        let urgentSummary: (overdue: Int, urgent: Int)
        let nextExamItem: ExamDisplayItem?
        let nextHoliday: HolidayEvent?
        let statusLine: String
    }

    private var currentSnapshotKey: SnapshotKey {
        SnapshotKey(
            minuteBucket: Int(now.timeIntervalSince1970 / 60),
            hasHomeTimetable: app.hasHomeTimetable,
            occurrences: app.hasHomeTimetable ? app.reminderOccurrences : [],
            reminderMonday: app.reminderMonday,
            periodSchedule: app.periodSchedule,
            hideRemoteCourses: hideRemoteCourses,
            includeOnlineExamInNextExam: includeOnlineExamInNextExam,
            officialExams: app.activeOfficialExams,
            scheduleItems: app.scheduleItems,
            homeWeek: app.homeWeek,
            isStandaloneMode: app.isStandaloneMode,
            calendarFetchedAt: app.isStandaloneMode ? nil : calendarInfo?.fetchedAt
        )
    }

    private func computeSnapshot(for key: SnapshotKey, at referenceNow: Date) -> HomeCachedSnapshot {
        let todaySchedule = ScheduleAggregator.daySchedule(
            for: referenceNow,
            occurrences: key.occurrences,
            weekOneMonday: key.reminderMonday,
            periodSchedule: key.periodSchedule,
            hideRemoteCourses: key.hideRemoteCourses,
            officialExams: key.officialExams,
            items: key.scheduleItems,
            calendar: campusCalendar
        )

        let dayStart = campusCalendar.startOfDay(for: referenceNow)
        let todayRemainingTimeline = todaySchedule.timelineEntries.filter { entry in
            if case .item(let item) = entry, item.isCompleted {
                return false
            }
            let end = entry.endDate(on: dayStart, in: campusCalendar) ?? entry.sortDate(on: dayStart, in: campusCalendar)
            return end > referenceNow
        }
        let todayRemainingPinned = todaySchedule.pinnedItems.filter { !$0.isCompleted }
        let showingTomorrow = todayRemainingTimeline.isEmpty && todayRemainingPinned.isEmpty

        let nextDay = campusCalendar.date(byAdding: .day, value: 1, to: referenceNow)
        let tomorrowSchedule: ScheduleAggregator.DaySchedule = {
            guard showingTomorrow, let nextDay else {
                return ScheduleAggregator.DaySchedule(date: referenceNow, pinnedItems: [], timelineEntries: [])
            }
            return ScheduleAggregator.daySchedule(
                for: nextDay,
                occurrences: key.occurrences,
                weekOneMonday: key.reminderMonday,
                periodSchedule: key.periodSchedule,
                hideRemoteCourses: key.hideRemoteCourses,
                officialExams: key.officialExams,
                items: key.scheduleItems,
                calendar: campusCalendar
            )
        }()

        let tomorrowRemainingTimeline = tomorrowSchedule.timelineEntries.filter { entry in
            if case .item(let item) = entry, item.isCompleted {
                return false
            }
            return true
        }
        let displayedPinned = showingTomorrow
            ? tomorrowSchedule.pinnedItems.filter { !$0.isCompleted }
            : todayRemainingPinned
        let displayedTimeline = showingTomorrow ? tomorrowRemainingTimeline : todayRemainingTimeline

        let todayCoursesCount = todayRemainingTimeline.reduce(0) { count, entry in
            if case .course = entry { return count + 1 }
            return count
        }
        let todayTotalCoursesCount = todaySchedule.timelineEntries.reduce(0) { count, entry in
            if case .course = entry { return count + 1 }
            return count
        }

        let currentCourseID = todayRemainingTimeline.first { entry in
            guard case .course(_, let start, let end) = entry else { return false }
            return start <= referenceNow && referenceNow < end
        }?.id

        let nextCourseID: String? = {
            guard !showingTomorrow, currentCourseID == nil else { return nil }
            return todayRemainingTimeline.first { entry in
                if case .course = entry { return true }
                return false
            }?.id
        }()

        let scheduleTitle: String = {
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
                if currentCourseID != nil { return "今天还有这些课：" }
                return todayCoursesCount == todayTotalCoursesCount ? "今天要上这些课：" : "今天还有这些课："
            }
            return "今日日程"
        }()

        let todayWeekdayLabel = "周" + Self.weekdayNames[ScheduleAggregator.isoWeekday(of: referenceNow, in: campusCalendar) - 1]
        let tomorrowWeekdayLabel: String = {
            guard let nextDay else { return "" }
            return "周" + Self.weekdayNames[ScheduleAggregator.isoWeekday(of: nextDay, in: campusCalendar) - 1]
        }()

        let upcomingDeadlines = ScheduleAggregator.upcomingDeadlines(
            from: key.scheduleItems,
            limit: 3,
            now: referenceNow,
            calendar: campusCalendar
        )
        let urgentSummary = ScheduleAggregator.urgentDeadlineCount(
            from: key.scheduleItems,
            now: referenceNow,
            calendar: campusCalendar
        )
        let nextExamItem = ScheduleAggregator.nextUpcomingExam(
            officialExams: key.officialExams,
            scheduleItems: key.scheduleItems,
            includeOnlineExams: key.includeOnlineExamInNextExam,
            now: referenceNow,
            calendar: campusCalendar
        )
        let nextHoliday = computeNextHoliday(referenceNow: referenceNow)

        var parts: [String] = []
        if todayCoursesCount == 0 {
            parts.append("今天没课了")
        } else {
            parts.append("今天还有 \(todayCoursesCount) 节课")
        }
        if urgentSummary.overdue > 0 {
            parts.append("\(urgentSummary.overdue) 项待办已逾期")
        } else if urgentSummary.urgent > 0 {
            parts.append("\(urgentSummary.urgent) 项待办临近")
        }
        if let exam = nextExamItem, let days = exam.daysUntil(from: referenceNow, in: campusCalendar) {
            parts.append(days <= 0 ? "今天有考试" : "下次考试还有 \(days) 天")
        }

        return HomeCachedSnapshot(
            referenceNow: referenceNow,
            dateHeaderText: Self.dateHeaderFormatter.string(from: referenceNow),
            greeting: CampusGreeting.text(at: referenceNow),
            showingTomorrow: showingTomorrow,
            displayedPinned: displayedPinned,
            displayedTimeline: displayedTimeline,
            todayCoursesCount: todayCoursesCount,
            todayTotalCoursesCount: todayTotalCoursesCount,
            currentCourseID: currentCourseID,
            nextCourseID: nextCourseID,
            scheduleTitle: scheduleTitle,
            weekdayLabel: showingTomorrow ? tomorrowWeekdayLabel : todayWeekdayLabel,
            upcomingDeadlines: upcomingDeadlines,
            urgentSummary: urgentSummary,
            nextExamItem: nextExamItem,
            nextHoliday: nextHoliday,
            statusLine: parts.joined(separator: " · ")
        )
    }

    private static let weekdayNames = ["一", "二", "三", "四", "五", "六", "日"]

    private static let dateHeaderFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = ExamRecord.campusCalendar
        f.timeZone = ExamRecord.campusCalendar.timeZone
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f
    }()

    private static let cachedHMFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = ExamRecord.campusCalendar
        formatter.timeZone = ExamRecord.campusCalendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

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
    private func computeNextHoliday(referenceNow: Date) -> HolidayEvent? {
        guard let info = calendarInfo, !info.semesters.isEmpty else { return nil }
        let today = Calendar.current.startOfDay(for: referenceNow)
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
        let iconName = event.title.contains("寒假") ? "snowflake" : (event.title.contains("暑假") ? "sun.max.fill" : "calendar")
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                XIconBadge(systemName: iconName, tint: .teal, size: 24)
                Text(event.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 10)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(event.days == 0 ? "今天" : "\(event.days)")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if event.days != 0 {
                        Text("天后")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.teal)
                    }
                }
                Text(event.dateText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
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
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { next in
            if Int(next.timeIntervalSince1970 / 60) != Int(now.timeIntervalSince1970 / 60) {
                now = next
            }
        }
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
        .onChange(of: currentSnapshotKey, initial: true) { _, nextKey in
            cachedSnapshot = computeSnapshot(for: nextKey, at: now)
        }
        .onChange(of: openExamRequest, initial: true) { _, requested in
            guard requested else { return }
            openExamRequest = false
            destination = .exam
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

    private func heroCourseEntry(_ snapshot: HomeCachedSnapshot) -> (entry: ScheduleAggregator.DayEntry, block: CourseBlock, start: Date, end: Date, isActive: Bool)? {
        guard !snapshot.showingTomorrow,
              let targetID = snapshot.currentCourseID ?? snapshot.nextCourseID,
              let entry = snapshot.displayedTimeline.first(where: { $0.id == targetID }),
              case .course(let block, let start, let end) = entry else {
            return nil
        }
        return (entry, block, start, end, snapshot.currentCourseID == entry.id)
    }

    private func homeHeader(_ snapshot: HomeCachedSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text(snapshot.dateHeaderText)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    if app.hasHomeTimetable && app.homeWeek > 0 {
                        Button(action: openTimetableTab) {
                            XGlassCapsule {
                                Text("第 \(app.homeWeek) 周")
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 12)
                                    .frame(height: 34)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("当前第 \(app.homeWeek) 周，打开课程表")
                    }

                    Menu {
                        Button {
                            addingScheduleKind = .homework
                            showsAddScheduleItem = true
                        } label: {
                            Label("添加作业 / 待办", systemImage: "checklist")
                        }
                        Button {
                            addingScheduleKind = .event
                            showsAddScheduleItem = true
                        } label: {
                            Label("添加日程", systemImage: "calendar.badge.plus")
                        }
                        Button {
                            showsAddCourse = true
                        } label: {
                            Label("手动添加课程", systemImage: "book.closed")
                        }
                    } label: {
                        XGlassCircle {
                            Image(systemName: "plus")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.primary)
                                .frame(width: 34, height: 34)
                        }
                    }
                    .accessibilityLabel("快捷添加")
                }
            }
            Text(snapshot.greeting)
                .font(.largeTitle.bold())
                .tracking(-0.3)
            if !snapshot.statusLine.isEmpty {
                Text(snapshot.statusLine)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func focusCourseCard(
        block: CourseBlock,
        start: Date,
        end: Date,
        isActive: Bool,
        referenceNow: Date
    ) -> some View {
        let tint = CoursePalette.color(for: block)
        let total = max(1, end.timeIntervalSince(start))
        let progress = isActive ? min(1, max(0, referenceNow.timeIntervalSince(start) / total)) : 0
        let remainingMinutes = max(1, Int(ceil(end.timeIntervalSince(referenceNow) / 60)))
        let waitMinutes = max(1, Int(ceil(start.timeIntervalSince(referenceNow) / 60)))
        let relativeText: String = {
            if isActive { return "还剩 \(remainingMinutes) 分钟" }
            if waitMinutes >= 60 {
                let hours = waitMinutes / 60
                let mins = waitMinutes % 60
                return mins == 0 ? "\(hours) 小时后" : "\(hours) 小时 \(mins) 分钟后"
            }
            return "\(waitMinutes) 分钟后"
        }()

        return Button(action: openTimetableTab) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 8) {
                    Text(isActive ? "正在上课" : "下一节课")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(tint.opacity(0.15), in: Capsule())
                    Spacer(minLength: 8)
                    Text(relativeText)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(tint)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(block.name)
                        .font(.title2.bold())
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 12) {
                        Text("\(hmText(start)) – \(hmText(end))")
                            .monospacedDigit()
                        if !block.room.isEmpty {
                            Label(block.shortRoom, systemImage: "location.fill")
                                .lineLimit(1)
                        }
                        if !block.teacher.isEmpty {
                            Label(block.teacher, systemImage: "person.fill")
                                .lineLimit(1)
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .labelStyle(.titleAndIcon)
                }

                if isActive {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(tint.opacity(0.14))
                            Capsule()
                                .fill(tint)
                                .frame(width: max(6, geo.size.width * progress))
                        }
                    }
                    .frame(height: 4)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .xCard(tint: tint, tintStrength: 0.14)
            .contentShape(.interaction, RoundedRectangle(cornerRadius: XRadius.card, style: .continuous))
        }
        .buttonStyle(XCardPressStyle())
        .foregroundStyle(.primary)
    }

    private func homeOverview(width: CGFloat, height: CGFloat) -> some View {
        let snapshot = cachedSnapshot ?? computeSnapshot(for: currentSnapshotKey, at: now)
        let isStandaloneEmpty = app.isStandaloneMode && app.reminderOccurrences.isEmpty && app.scheduleItems.isEmpty
        let hasSupporting = !isStandaloneEmpty
        let wide = hasSupporting && width >= 740 && !dynamicTypeSize.isAccessibilitySize
        let hero = heroCourseEntry(snapshot)
        let remainingTimeline = hero.map { h in snapshot.displayedTimeline.filter { $0.id != h.entry.id } } ?? snapshot.displayedTimeline
        let hasRemainingSchedule = !snapshot.displayedPinned.isEmpty || !remainingTimeline.isEmpty

        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if showsGreeting {
                    homeHeader(snapshot)
                        .transition(.offset(y: 40).combined(with: .opacity))
                }

                if showsContent {
                    if isStandaloneEmpty {
                        VStack(alignment: .leading, spacing: 20) {
                            standaloneOverviewCard
                            examOverview(snapshot, fillHeight: false)
                        }
                        .transition(.offset(y: 40).combined(with: .opacity))
                    } else if wide {
                        AlignedHomeColumns {
                            VStack(alignment: .leading, spacing: 20) {
                                if let hero {
                                    focusCourseCard(
                                        block: hero.block,
                                        start: hero.start,
                                        end: hero.end,
                                        isActive: hero.isActive,
                                        referenceNow: snapshot.referenceNow
                                    )
                                }
                                if hero == nil || hasRemainingSchedule {
                                    overviewButton(action: openTimetableTab, fillHeight: snapshot.upcomingDeadlines.isEmpty) {
                                        scheduleOverview(snapshot, excludingID: hero?.entry.id)
                                    }
                                }
                                if !snapshot.upcomingDeadlines.isEmpty {
                                    upcomingDDLCard(snapshot)
                                }
                            }

                            if app.isStandaloneMode {
                                examOverview(snapshot, fillHeight: true)
                            } else {
                                supportingCards(snapshot, fillHeight: true)
                            }
                        }
                        .transition(.offset(y: 40).combined(with: .opacity))
                    } else {
                        VStack(alignment: .leading, spacing: 20) {
                            if let hero {
                                focusCourseCard(
                                    block: hero.block,
                                    start: hero.start,
                                    end: hero.end,
                                    isActive: hero.isActive,
                                    referenceNow: snapshot.referenceNow
                                )
                            }
                            if hero == nil || hasRemainingSchedule {
                                overviewButton(action: openTimetableTab, fillHeight: false) {
                                    scheduleOverview(snapshot, excludingID: hero?.entry.id)
                                }
                            }
                            if !snapshot.upcomingDeadlines.isEmpty {
                                upcomingDDLCard(snapshot)
                            }

                            if app.isStandaloneMode {
                                examOverview(snapshot, fillHeight: false)
                            } else {
                                supportingCards(snapshot, fillHeight: false)
                            }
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
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("还没有课程")
                    .font(.title3.weight(.semibold))
                Text("可以从学校教务系统导入课表，或手动添加课程、日程、待办与考试。")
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
                Label("添加日程 / 待办", systemImage: "checklist")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard()
    }

    private var electricityCardTint: Color {
        app.isLowBalance ? .orange : Color(red: 0.92, green: 0.56, blue: 0.10)
    }

    private func supportingCards(_ snapshot: HomeCachedSnapshot, fillHeight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if app.isGraduateMode {
                if !usesWorkspace && !dynamicTypeSize.isAccessibilitySize {
                    HStack(alignment: .top, spacing: 14) {
                        overviewButton(.electricity, fillHeight: true, tint: electricityCardTint, padding: 16) { electricityCard }
                        if let holiday = snapshot.nextHoliday {
                            overviewButton(.calendar, fillHeight: true, tint: .teal, padding: 16) { holidayCard(holiday) }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    if snapshot.nextExamItem != nil {
                        examOverview(snapshot, fillHeight: false, padding: 16)
                    }
                } else {
                    overviewButton(.electricity, fillHeight: fillHeight, tint: electricityCardTint, padding: 16) { electricityCard }
                    if snapshot.nextExamItem != nil {
                        examOverview(snapshot, fillHeight: fillHeight, padding: 16)
                    }
                    if let holiday = snapshot.nextHoliday {
                        overviewButton(.calendar, fillHeight: fillHeight, tint: .teal, padding: 16) { holidayCard(holiday) }
                    }
                }
            } else if !usesWorkspace && !dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 14) {
                    overviewButton(.electricity, fillHeight: true, tint: electricityCardTint, padding: 16) { electricityCard }
                    if let holiday = snapshot.nextHoliday {
                        overviewButton(.calendar, fillHeight: true, tint: .teal, padding: 16) { holidayCard(holiday) }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                examOverview(snapshot, fillHeight: false, padding: 16)
            } else {
                overviewButton(.electricity, fillHeight: fillHeight, tint: electricityCardTint, padding: 16) { electricityCard }
                examOverview(snapshot, fillHeight: fillHeight, padding: 16)
                if let holiday = snapshot.nextHoliday {
                    overviewButton(.calendar, fillHeight: fillHeight, tint: .teal, padding: 16) { holidayCard(holiday) }
                }
            }
        }
    }

    private func examOverview(_ snapshot: HomeCachedSnapshot, fillHeight: Bool, padding: CGFloat = 16) -> some View {
        overviewButton(.exam, fillHeight: fillHeight, tint: CampusFeatureColors.exam, tintStrength: 0.10, padding: padding) {
            if let exam = snapshot.nextExamItem {
                examCard(exam, referenceNow: snapshot.referenceNow)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        XIconBadge(systemName: "doc.text.fill", tint: CampusFeatureColors.exam, size: 24)
                        Text("考试安排")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    Text("暂无待考科目").font(.subheadline).foregroundStyle(.secondary)
                    Text("查看或添加考试")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(CampusFeatureColors.exam)
                }
            }
        }
    }

    private func overviewButton<Content: View>(
        _ page: CampusPage,
        fillHeight: Bool,
        tint: Color? = nil,
        tintStrength: Double = 0.09,
        padding: CGFloat = 20,
        @ViewBuilder content: () -> Content
    ) -> some View {
        overviewButton(
            action: { openHomePage(page) },
            fillHeight: fillHeight,
            tint: tint,
            tintStrength: tintStrength,
            padding: padding,
            content: content
        )
    }

    private func overviewButton<Content: View>(
        action: @escaping () -> Void,
        fillHeight: Bool,
        tint: Color? = nil,
        tintStrength: Double = 0.09,
        padding: CGFloat = 20,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: XRadius.card, style: .continuous)
        return Button(action: action) {
            content()
                .padding(padding)
                .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
                .xCard(tint: tint, tintStrength: tintStrength)
                .contentShape(.interaction, shape)
        }
        .buttonStyle(XCardPressStyle())
        .foregroundStyle(.primary)
    }

    // MARK: - 近期 DDL 卡片（独立交互按钮，避免按钮嵌套）

    private func upcomingDDLCard(_ snapshot: HomeCachedSnapshot) -> some View {
        let summary = snapshot.urgentSummary
        let badgeCount = summary.overdue + summary.urgent
        let deadlines = snapshot.upcomingDeadlines
        let lastID = deadlines.last?.id

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Button {
                    openSchedule(.deadlines)
                } label: {
                    HStack(spacing: 8) {
                        XIconBadge(
                            systemName: "checklist",
                            tint: summary.overdue > 0 ? .red : .orange,
                            size: 26
                        )
                        Text("近期待办")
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
                .accessibilityLabel("添加作业或待办")
            }

            Divider().opacity(0.45)

            ForEach(deadlines) { item in
                let displayCompleted = pendingToggleIDs.contains(item.id) ? !item.isCompleted : item.isCompleted
                let tint = deadlineTint(item)
                HStack(spacing: 10) {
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
                                Text(ddlRelativeText(deadline, referenceNow: snapshot.referenceNow))
                                    .font(.caption.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundStyle(deadline < snapshot.referenceNow ? .red : .secondary)
                            }
                        }
                        .opacity(displayCompleted ? 0.65 : 1.0)
                        .animation(.easeInOut(duration: 0.2), value: displayCompleted)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.primary)

                    DeadlineCheckButton(
                        isCompleted: displayCompleted,
                        tint: tint,
                        uncheckedTint: tint,
                        size: 20,
                        hitTarget: 28
                    ) {
                        handleHomeToggleCompleted(item)
                    }
                }
                if item.id != lastID {
                    Divider().opacity(0.45)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(tint: summary.overdue > 0 ? .red : nil, tintStrength: 0.06)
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

    private func ddlRelativeText(_ deadline: Date, referenceNow: Date) -> String {
        let diff = deadline.timeIntervalSince(referenceNow)
        if diff < 0 {
            return "已逾期"
        }
        if campusCalendar.isDate(deadline, inSameDayAs: referenceNow) {
            return "今天 \(hmText(deadline))"
        }
        let days = campusCalendar.dateComponents(
            [.day],
            from: campusCalendar.startOfDay(for: referenceNow),
            to: campusCalendar.startOfDay(for: deadline)
        ).day ?? 1
        if days == 1 { return "明天 \(hmText(deadline))" }
        return "\(days)天后"
    }

    // MARK: - 今日日程卡片

    private func scheduleOverview(_ snapshot: HomeCachedSnapshot, excludingID: String? = nil) -> some View {
        let timeline = excludingID.map { id in
            snapshot.displayedTimeline.filter { $0.id != id }
        } ?? snapshot.displayedTimeline
        let headerTitle: String = {
            if excludingID != nil {
                let onlyCourses = snapshot.displayedPinned.isEmpty && timeline.allSatisfy {
                    if case .course = $0 { return true }
                    return false
                }
                return onlyCourses ? "今天还有这些课" : "今日其余安排"
            }
            return snapshot.scheduleTitle
        }()

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                XIconBadge(systemName: "calendar", tint: .blue, size: 26)
                Text(headerTitle)
                    .font(.headline)
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    Text(snapshot.weekdayLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }

            if snapshot.displayedPinned.isEmpty && timeline.isEmpty {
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
                VStack(spacing: 8) {
                    ForEach(snapshot.displayedPinned) { item in
                        pinnedOverviewRow(item, referenceNow: snapshot.referenceNow)
                    }
                    if !snapshot.displayedPinned.isEmpty && !timeline.isEmpty {
                        Divider().opacity(0.45)
                            .padding(.vertical, 2)
                    }
                    ForEach(timeline) { entry in
                        dayEntryOverviewRow(entry, snapshot: snapshot)
                    }
                }
            }
        }
    }

    private func pinnedOverviewRow(_ item: ScheduleItem, referenceNow: Date) -> some View {
        let tint = deadlineTint(item)
        return HStack(alignment: .center, spacing: 14) {
            Text(item.isAllDay ? "全天" : "待办")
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
                        Text(item.displayTypeLabel)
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
                        .foregroundStyle(deadline < referenceNow ? .red : .secondary)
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
    private func dayEntryOverviewRow(_ entry: ScheduleAggregator.DayEntry, snapshot: HomeCachedSnapshot) -> some View {
        let referenceNow = snapshot.referenceNow
        switch entry {
        case .course(let block, let start, let end):
            courseOverviewRow(block, start: start, end: end, entryID: entry.id, snapshot: snapshot)

        case .officialExam(let exam, let start, let end):
            let active = !snapshot.showingTomorrow && (end.map { start <= referenceNow && referenceNow < $0 } ?? false)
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
            let baseDay = snapshot.showingTomorrow ? (campusCalendar.date(byAdding: .day, value: 1, to: referenceNow) ?? referenceNow) : referenceNow
            let displayDay = campusCalendar.startOfDay(for: baseDay)
            let moment = item.timelineMoment(on: displayDay, in: campusCalendar)
            let start = moment?.sortDate ?? item.startDate ?? item.resolvedDeadline ?? referenceNow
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
            let active = !snapshot.showingTomorrow && moment?.secondaryLabel == nil && (end.map { start <= referenceNow && referenceNow < $0 } ?? false)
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
                badge: active ? "进行中" : item.displayTypeLabel,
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
        .background(highlighted ? tint.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
    }

    private func courseOverviewRow(
        _ block: CourseBlock,
        start: Date,
        end: Date,
        entryID: String,
        snapshot: HomeCachedSnapshot
    ) -> some View {
        let tint = CoursePalette.color(for: block)
        let active = snapshot.currentCourseID == entryID
        let next = snapshot.nextCourseID == entryID
        let badge = active ? "正在上" : next ? "下一节" : "课程"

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
                Text(badge)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(tint.opacity(0.15), in: Capsule())
                    .fixedSize()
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
        .background((active || next) ? tint.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
    }

    /// 顶部氛围光，往下自然溶入页面底色
    private var homeBackground: some View {
        XAmbientTopGlow()
    }

    private func examCard(_ item: ExamDisplayItem, referenceNow: Date) -> some View {
        let exam = item.exam
        let days = item.daysUntil(from: referenceNow, in: campusCalendar)
        let locationText = [
            exam.room.isEmpty ? nil : exam.room,
            exam.seat.isEmpty ? nil : "座位 \(exam.seat)"
        ].compactMap { $0 }.joined(separator: " · ")

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                XIconBadge(systemName: "doc.text.fill", tint: CampusFeatureColors.exam, size: 24)
                Text("下一场考试")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                if item.isOnline {
                    Text("线上")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.teal)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.teal.opacity(0.14), in: Capsule())
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(exam.course)
                    .font(.title3.bold())
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let days {
                    if days <= 0 {
                        Text("今天")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .foregroundStyle(CampusFeatureColors.exam)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("\(days)")
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(CampusFeatureColors.exam)
                                .contentTransition(.numericText())
                            Text("天后")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CampusFeatureColors.exam.opacity(0.85))
                        }
                    }
                }
            }

            if !exam.time.isEmpty || !locationText.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    if !exam.time.isEmpty {
                        Label(exam.time, systemImage: "clock")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    if !locationText.isEmpty {
                        Label(locationText, systemImage: "mappin.and.ellipse")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    /// 电费卡片：余额低于 10 度变橙
    private var electricityCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                XIconBadge(systemName: "bolt.fill", tint: .orange, size: 24)
                Text(app.electricityBalanceLabel)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if app.electricityLoading {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer(minLength: 10)

            VStack(alignment: .leading, spacing: 4) {
                if app.isGraduateMode && !app.isGraduateCASBound {
                    Text("绑定统一身份认证后查看")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                } else if let balance = app.electricityBalance {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(balance)
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(app.isLowBalance ? Color.orange : Color.primary)
                            .contentTransition(.numericText())
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(app.electricityUnit)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Text(electricityCaption)
                        .font(.caption)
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
        Self.cachedHMFormatter.string(from: date)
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
