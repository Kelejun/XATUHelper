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
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isMainTabActive) private var isMainTabActive
    @State private var now = Date()
    @State private var calendarInfo: CalendarService.Info?
    @State private var cachedSnapshot: HomeCachedSnapshot?
    @State private var path: [HomeDestination] = []
    @State private var showsGreeting = false
    @State private var showsContent = false
    @State private var showsAddCourse = false
    @State private var showsTimetableSettings = false
    @State private var showsUniversalImport = false
    @State private var showsAddScheduleItem = false
    @State private var addingScheduleKind: ScheduleItemKind = .homework
    @State private var editingScheduleItem: ScheduleItem?
    @State private var selectedCourseSelection: TimetableSelection?
    @State private var pendingToggleIDs: Set<String> = []
    @State private var pendingToggleTasks: [String: Task<Void, Never>] = [:]
    @AppStorage(TimetableDisplaySettings.hideRemoteCoursesKey) private var hideRemoteCourses = true
    @AppStorage(ScheduleDisplaySettings.includeOnlineExamInNextExamKey) private var includeOnlineExamInNextExam = false
    @AppStorage(TimetableScheduleHubView.segmentStorageKey) private var timetableHubSegmentRaw: String = TimetableScheduleHubView.Segment.timetable.rawValue
    @AppStorage(HomeCardLayoutConfig.orderStorageKey) private var homeCardOrderRaw = HomeCardLayoutConfig.defaultOrderRaw
    @AppStorage(HomeCardLayoutConfig.hiddenStorageKey) private var homeCardHiddenRaw = ""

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
            case .electricity: path = [.electricity]
            case .calendar: path = [.calendar]
            case .exam: path = [.exam]
            case .schedule: path = [.schedule(.day)]
            default: navigate?(page)
            }
        }
    }

    private func openSchedule(_ mode: ScheduleDisplayMode) {
        if usesWorkspace {
            navigate?(.schedule)
        } else {
            path = [.schedule(mode)]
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

    private func openCourseDetail(_ block: CourseBlock, showingTomorrow: Bool, referenceNow: Date) {
        let targetDate = showingTomorrow
            ? (campusCalendar.date(byAdding: .day, value: 1, to: referenceNow) ?? referenceNow)
            : referenceNow
        let computedWeek = TimetableDates.week(of: targetDate, monday: app.reminderMonday)
        let week = max(1, computedWeek > 0 ? computedWeek : app.homeWeek)
        selectedCourseSelection = TimetableSelection(
            week: week,
            blocks: [block],
            readOnly: false
        )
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
        if key.hasHomeTimetable, key.homeWeek > 0 {
            parts.append("第 \(key.homeWeek) 周")
        }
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
            HStack(alignment: .center, spacing: 6) {
                Image(systemName: iconName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.teal)
                    .accessibilityHidden(true)
                Text(event.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 14)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(event.days == 0 ? "今天" : "\(event.days)")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if event.days != 0 {
                        Text("天后")
                            .font(.subheadline.weight(.semibold))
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
        NavigationStack(path: $path) {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                homeBackground

                if usesWorkspace {
                    GeometryReader { proxy in
                        homeOverview(width: proxy.size.width, compactHeight: proxy.size.height < 500)
                    }
                } else {
                    homeOverview(width: 0, compactHeight: verticalSizeClass == .compact)
                }
            }
            .background {
                HomeTransparentTitleConfigurator(active: !usesWorkspace)
                    .allowsHitTesting(false)
            }
            .campusSidebarToolbar(enabled: usesWorkspace)
            .navigationTitle(!usesWorkspace ? "首页" : "")
            .navigationBarTitleDisplayMode(!usesWorkspace ? .large : .inline)
            .navigationDestination(for: HomeDestination.self) { dest in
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
            path = [.exam]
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
        .sheet(item: $selectedCourseSelection) { selection in
            CourseDetailSheet(selection: selection)
                .presentationDetents([.medium, .large])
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
            Text(snapshot.dateHeaderText)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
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

        let metaParts: [String?] = [
            "\(hmText(start)) – \(hmText(end))",
            block.room.isEmpty ? nil : block.shortRoom,
            block.teacher.isEmpty ? nil : block.teacher
        ]
        let meta = metaParts.compactMap { $0 }.joined(separator: " · ")

        return Button {
            openCourseDetail(block, showingTomorrow: false, referenceNow: referenceNow)
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 6) {
                    Image(systemName: isActive ? "book.fill" : "clock.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(tint)
                        .accessibilityHidden(true)
                    Text(isActive ? "正在上课" : "下一节课")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(relativeText)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(tint)
                        .lineLimit(1)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(block.name)
                        .font(.title2.bold())
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(meta)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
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

    private func homeOverview(width: CGFloat, compactHeight: Bool) -> some View {
        let snapshot = cachedSnapshot ?? computeSnapshot(for: currentSnapshotKey, at: now)
        let isStandaloneEmpty = app.isStandaloneMode && app.reminderOccurrences.isEmpty && app.scheduleItems.isEmpty
        let orderedCards = HomeCardLayoutConfig.resolvedOrder(from: homeCardOrderRaw)
        let hiddenCards = HomeCardLayoutConfig.resolvedHidden(from: homeCardHiddenRaw)
        let showsFocusCard = !hiddenCards.contains(.focusCourse)
        let hero = showsFocusCard ? heroCourseEntry(snapshot) : nil
        let remainingTimeline = hero.map { h in snapshot.displayedTimeline.filter { $0.id != h.entry.id } } ?? snapshot.displayedTimeline
        let hasRemainingSchedule = !snapshot.displayedPinned.isEmpty || !remainingTimeline.isEmpty

        let visibleCards: [HomeCardKind] = orderedCards.filter { kind in
            guard kind.isAvailable(standaloneMode: app.isStandaloneMode),
                  !hiddenCards.contains(kind) else {
                return false
            }
            switch kind {
            case .focusCourse:
                return hero != nil
            case .todaySchedule:
                return hero == nil || hasRemainingSchedule
            case .upcomingDeadlines:
                return !snapshot.upcomingDeadlines.isEmpty
            case .electricity:
                return true
            case .holiday:
                return snapshot.nextHoliday != nil
            case .nextExam:
                return app.isGraduateMode ? snapshot.nextExamItem != nil : true
            }
        }

        let primaryCards = visibleCards.filter(\.isPrimaryColumn)
        let secondaryCards = visibleCards.filter { !$0.isPrimaryColumn }
        let wide = !primaryCards.isEmpty && !secondaryCards.isEmpty && width >= 740 && !dynamicTypeSize.isAccessibilitySize

        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if showsGreeting {
                    homeHeader(snapshot)
                        .transition(.offset(y: 40).combined(with: .opacity))
                }

                if showsContent {
                    if isStandaloneEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            standaloneOverviewCard
                            if !hiddenCards.contains(.nextExam) {
                                examOverview(snapshot, fillHeight: false)
                            }
                        }
                        .transition(.offset(y: 40).combined(with: .opacity))
                    } else if visibleCards.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            XCardHeader(
                                systemName: "square.grid.2x2",
                                tint: .secondary,
                                title: "已隐藏所有首页卡片",
                                showsChevron: false
                            )
                            Text("可在「设置 → 首页卡片」中重新开启并调整顺序。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .xCard()
                        .transition(.offset(y: 40).combined(with: .opacity))
                    } else if wide {
                        AlignedHomeColumns {
                            VStack(alignment: .leading, spacing: 14) {
                                ForEach(primaryCards) { card in
                                    renderHomeCard(
                                        card,
                                        snapshot: snapshot,
                                        hero: hero,
                                        fillHeight: shouldFillColumnCard(card, in: primaryCards, isPrimary: true)
                                    )
                                }
                            }

                            VStack(alignment: .leading, spacing: 14) {
                                ForEach(secondaryCards) { card in
                                    renderHomeCard(
                                        card,
                                        snapshot: snapshot,
                                        hero: hero,
                                        fillHeight: shouldFillColumnCard(card, in: secondaryCards, isPrimary: false)
                                    )
                                }
                            }
                        }
                        .transition(.offset(y: 40).combined(with: .opacity))
                    } else {
                        compactHomeCardsStack(visibleCards: visibleCards, snapshot: snapshot, hero: hero)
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
            .padding(.top, compactHeight ? 24 : (usesWorkspace ? 100 : 48))
            .frame(maxWidth: 1180, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .modifier(HomeTopScrollEdgeHidden())
        .xTabContentTransition(isActive: isMainTabActive)
    }

    private func shouldFillColumnCard(_ card: HomeCardKind, in columnCards: [HomeCardKind], isPrimary: Bool) -> Bool {
        if isPrimary {
            return card == .todaySchedule && !columnCards.contains(.upcomingDeadlines)
        }
        return true
    }

    private func compactHomeCardsStack(
        visibleCards: [HomeCardKind],
        snapshot: HomeCachedSnapshot,
        hero: (entry: ScheduleAggregator.DayEntry, block: CourseBlock, start: Date, end: Date, isActive: Bool)?
    ) -> some View {
        let canPairCompact = !usesWorkspace && !dynamicTypeSize.isAccessibilitySize
        var groups: [[HomeCardKind]] = []
        var idx = 0
        while idx < visibleCards.count {
            let current = visibleCards[idx]
            if canPairCompact,
               idx + 1 < visibleCards.count {
                let next = visibleCards[idx + 1]
                let isPair = (current == .electricity && next == .holiday) || (current == .holiday && next == .electricity)
                if isPair {
                    groups.append([current, next])
                    idx += 2
                    continue
                }
            }
            groups.append([current])
            idx += 1
        }

        return VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                if group.count == 2 {
                    HStack(alignment: .top, spacing: 14) {
                        renderHomeCard(group[0], snapshot: snapshot, hero: hero, fillHeight: true)
                        renderHomeCard(group[1], snapshot: snapshot, hero: hero, fillHeight: true)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } else if let only = group.first {
                    renderHomeCard(only, snapshot: snapshot, hero: hero, fillHeight: false)
                }
            }
        }
    }

    @ViewBuilder
    private func renderHomeCard(
        _ kind: HomeCardKind,
        snapshot: HomeCachedSnapshot,
        hero: (entry: ScheduleAggregator.DayEntry, block: CourseBlock, start: Date, end: Date, isActive: Bool)?,
        fillHeight: Bool
    ) -> some View {
        switch kind {
        case .focusCourse:
            if let hero {
                focusCourseCard(
                    block: hero.block,
                    start: hero.start,
                    end: hero.end,
                    isActive: hero.isActive,
                    referenceNow: snapshot.referenceNow
                )
            }
        case .todaySchedule:
            scheduleOverviewCard(snapshot, excludingID: hero?.entry.id, fillHeight: fillHeight)
        case .upcomingDeadlines:
            upcomingDDLCard(snapshot)
        case .electricity:
            overviewButton(.electricity, fillHeight: fillHeight, tint: electricityCardTint) {
                electricityCard
            }
        case .holiday:
            if let holiday = snapshot.nextHoliday {
                overviewButton(.calendar, fillHeight: fillHeight, tint: .teal) {
                    holidayCard(holiday)
                }
            }
        case .nextExam:
            examOverview(snapshot, fillHeight: fillHeight)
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

    private func examOverview(_ snapshot: HomeCachedSnapshot, fillHeight: Bool, padding: CGFloat = 20) -> some View {
        overviewButton(.exam, fillHeight: fillHeight, tint: CampusFeatureColors.exam, tintStrength: 0.10, padding: padding) {
            if let exam = snapshot.nextExamItem {
                examCard(exam, referenceNow: snapshot.referenceNow)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 6) {
                        Image(systemName: "doc.text.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(CampusFeatureColors.exam)
                            .accessibilityHidden(true)
                        Text("考试安排")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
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

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Button {
                    openSchedule(.deadlines)
                } label: {
                    HStack(alignment: .center, spacing: 6) {
                        Image(systemName: "checklist")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(summary.overdue > 0 ? .red : .orange)
                            .accessibilityHidden(true)
                        Text("近期待办")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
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
                .buttonStyle(XRowPressStyle(cornerRadius: XRadius.inner))
                .foregroundStyle(.primary)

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
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 22, height: 22)
                        .background(Color.accentColor.opacity(0.12), in: Circle())
                        .padding(.vertical, -2)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("快捷添加")
            }

            ForEach(deadlines) { item in
                let displayCompleted = pendingToggleIDs.contains(item.id) ? !item.isCompleted : item.isCompleted
                let tint = deadlineTint(item)
                HStack(spacing: 10) {
                    Button {
                        editingScheduleItem = item
                    } label: {
                        HStack(alignment: .center, spacing: 8) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title)
                                    .font(.body.weight(.medium))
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
                    .buttonStyle(XRowPressStyle(cornerRadius: XRadius.inner))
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

    private func scheduleOverviewCard(
        _ snapshot: HomeCachedSnapshot,
        excludingID: String? = nil,
        fillHeight: Bool = false
    ) -> some View {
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

        return VStack(alignment: .leading, spacing: 14) {
            Button(action: openTimetableTab) {
                XCardHeader(
                    systemName: "calendar",
                    tint: .blue,
                    title: headerTitle,
                    trailing: snapshot.weekdayLabel
                )
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(XRowPressStyle(cornerRadius: XRadius.inner))
            .foregroundStyle(.primary)

            if snapshot.displayedPinned.isEmpty && timeline.isEmpty {
                Button(action: openTimetableTab) {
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
                    .contentShape(Rectangle())
                }
                .buttonStyle(XRowPressStyle(cornerRadius: XRadius.inner))
                .foregroundStyle(.primary)
            } else {
                VStack(spacing: 8) {
                    ForEach(snapshot.displayedPinned) { item in
                        Button {
                            editingScheduleItem = item
                        } label: {
                            pinnedOverviewRow(item, referenceNow: snapshot.referenceNow)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(XRowPressStyle(cornerRadius: XRadius.inner))
                        .foregroundStyle(.primary)
                    }
                    if !snapshot.displayedPinned.isEmpty && !timeline.isEmpty {
                        Divider().opacity(0.45)
                            .padding(.vertical, 4)
                    }
                    ForEach(timeline) { entry in
                        dayEntryOverviewButton(entry, snapshot: snapshot)
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
        .xCard()
    }

    @ViewBuilder
    private func dayEntryOverviewButton(_ entry: ScheduleAggregator.DayEntry, snapshot: HomeCachedSnapshot) -> some View {
        switch entry {
        case .course(let block, _, _):
            Button {
                openCourseDetail(block, showingTomorrow: snapshot.showingTomorrow, referenceNow: snapshot.referenceNow)
            } label: {
                dayEntryOverviewRow(entry, snapshot: snapshot)
                    .contentShape(Rectangle())
            }
            .buttonStyle(XRowPressStyle(cornerRadius: XRadius.inner))
            .foregroundStyle(.primary)
        case .officialExam:
            Button {
                openHomePage(.exam)
            } label: {
                dayEntryOverviewRow(entry, snapshot: snapshot)
                    .contentShape(Rectangle())
            }
            .buttonStyle(XRowPressStyle(cornerRadius: XRadius.inner))
            .foregroundStyle(.primary)
        case .item(let item):
            Button {
                editingScheduleItem = item
            } label: {
                dayEntryOverviewRow(entry, snapshot: snapshot)
                    .contentShape(Rectangle())
            }
            .buttonStyle(XRowPressStyle(cornerRadius: XRadius.inner))
            .foregroundStyle(.primary)
        }
    }

    private func pinnedOverviewRow(_ item: ScheduleItem, referenceNow: Date) -> some View {
        let tint = deadlineTint(item)
        let sub = [
            item.courseName.isEmpty ? nil : item.courseName,
            item.remainingTaskLabel,
            item.location.isEmpty ? nil : item.location
        ].compactMap { $0 }.joined(separator: " · ")
        let timeText = item.resolvedDeadline.map(hmText) ?? (item.isAllDay ? "全天" : "待办")
        let overdue = item.resolvedDeadline.map { $0 < referenceNow } ?? false

        return HStack(alignment: .top, spacing: 10) {
            Text(timeText)
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(overdue ? Color.red : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 54, alignment: .leading)

            overviewRowMarker(tint)

            VStack(alignment: .leading, spacing: 5) {
                Text(item.title)
                    .font(.headline)
                    .lineLimit(1)
                if !sub.isEmpty {
                    Text(sub)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            overviewRowBadge(item.displayTypeLabel, tint: tint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func overviewRowMarker(_ tint: Color) -> some View {
        Circle()
            .fill(tint)
            .frame(width: 8, height: 8)
            .padding(.top, 6)
            .accessibilityHidden(true)
    }

    private func overviewRowBadge(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
            .fixedSize()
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
        HStack(alignment: .top, spacing: 10) {
            overviewTimeColumn(startText, endText: endText)
            overviewRowMarker(tint)
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(.headline)
                    .lineLimit(2)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let badge {
                overviewRowBadge(badge, tint: tint)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(highlighted ? tint.opacity(0.09) : Color.clear, in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
    }

    private func overviewTimeColumn(_ startText: String, endText: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(startText)
                .font(.headline)
            if !endText.isEmpty && endText != startText {
                Text(endText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(width: 54, alignment: .leading)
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
        let badge: String? = active ? "正在上" : next ? "下一节" : nil
        let metaParts: [String?] = [
            block.room.isEmpty ? nil : block.shortRoom,
            block.teacher.isEmpty ? nil : block.teacher
        ]
        let meta = metaParts.compactMap { $0 }.joined(separator: " · ")

        return HStack(alignment: .top, spacing: 10) {
            overviewTimeColumn(hmText(start), endText: hmText(end))
            overviewRowMarker(tint)
            VStack(alignment: .leading, spacing: 5) {
                Text(block.name)
                    .font(.headline)
                    .lineLimit(2)
                if !meta.isEmpty {
                    Text(meta)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if let badge {
                overviewRowBadge(badge, tint: tint)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((active || next) ? tint.opacity(0.09) : Color.clear, in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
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

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 6) {
                Image(systemName: "doc.text.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(CampusFeatureColors.exam)
                    .accessibilityHidden(true)
                Text("下一场考试")
                    .font(.subheadline.weight(.semibold))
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
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(exam.course)
                        .font(.title3.bold())
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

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

                Spacer(minLength: 8)

                if let days {
                    if days <= 0 {
                        Text("今天")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(CampusFeatureColors.exam)
                            .fixedSize()
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text("\(days)")
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(CampusFeatureColors.exam)
                                .contentTransition(.numericText())
                            Text("天后")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(CampusFeatureColors.exam.opacity(0.85))
                        }
                        .fixedSize()
                    }
                }
            }
        }
    }

    /// 电费卡片：余额低于 10 度变橙
    private var electricityCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text(app.electricityBalanceLabel)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if app.electricityLoading {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }

            Spacer(minLength: 14)

            VStack(alignment: .leading, spacing: 4) {
                if app.isGraduateMode && !app.isGraduateCASBound {
                    Text("绑定统一身份认证后查看")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                } else if let balance = app.electricityBalance {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(balance)
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(app.isLowBalance ? Color.orange : Color.primary)
                            .contentTransition(.numericText())
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(app.electricityUnit)
                            .font(.subheadline.weight(.semibold))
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
    private let spacing: CGFloat = 14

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

/// 仅对首页根节点的 `navigationItem` 应用透明背景与透明标题外观，
/// 保持原生 `.large` 导航栏高度以对齐子页面，同时不影响任何推入页面的导航栏样式。
private struct HomeTransparentTitleConfigurator: UIViewControllerRepresentable {
    var active: Bool

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.isActive = active
        return controller
    }

    func updateUIViewController(_ uiViewController: Controller, context: Context) {
        uiViewController.isActive = active
        uiViewController.applyAppearanceIfNeeded()
    }

    final class Controller: UIViewController {
        var isActive: Bool = false

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            applyAppearanceIfNeeded()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            applyAppearanceIfNeeded()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            applyAppearanceIfNeeded()
        }

        func applyAppearanceIfNeeded() {
            var current: UIViewController? = self
            while let vc = current {
                if vc.parent is UINavigationController {
                    if isActive {
                        let appearance = UINavigationBarAppearance()
                        appearance.configureWithTransparentBackground()
                        appearance.titleTextAttributes = [.foregroundColor: UIColor.clear]
                        appearance.largeTitleTextAttributes = [.foregroundColor: UIColor.clear]
                        vc.navigationItem.standardAppearance = appearance
                        vc.navigationItem.scrollEdgeAppearance = appearance
                        vc.navigationItem.compactAppearance = appearance
                        vc.navigationItem.compactScrollEdgeAppearance = appearance
                    } else {
                        vc.navigationItem.standardAppearance = nil
                        vc.navigationItem.scrollEdgeAppearance = nil
                        vc.navigationItem.compactAppearance = nil
                        vc.navigationItem.compactScrollEdgeAppearance = nil
                    }
                    return
                }
                current = vc.parent
            }
        }
    }
}

/// 隐藏 iOS 26 滚动区域顶部的默认模糊遮罩，不影响底部 Tab 栏边缘效果。
private struct HomeTopScrollEdgeHidden: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
        }
    }
}
