import Foundation
import SwiftUI
import Combine

// MARK: - 应用内通知

/// 拿到新数据时顶部弹的那条横幅
enum InAppNoticeKind: String, Identifiable {
    case exam
    case grade
    case loginFailure
    case sessionExpired
    case tipThankYou

    var id: String { rawValue }

    var title: String {
        switch self {
        case .exam: return "有新的考试安排"
        case .grade: return "有新的成绩公布"
        case .loginFailure: return "登录失败"
        case .sessionExpired: return "登录已过期"
        case .tipThankYou: return "感谢你的赞助支持"
        }
    }
}

struct InAppNotice: Identifiable, Equatable {
    var kind: InAppNoticeKind
    var message: String
    var id = UUID()
}

/// 点横幅后要打开的页面
enum DeepLink: String, Identifiable {
    case exam
    case grade

    var id: String { rawValue }
}

@MainActor
final class AppState: ObservableObject {
    let isDemoMode: Bool
    static let standaloneAccountID = "__standalone__"

    @Published private(set) var appMode: AppMode = .unauthenticated
    @Published private(set) var campusIdentity: CampusIdentity = .undergraduate
    var isStandaloneMode: Bool { appMode == .standalone }
    var isCampusMode: Bool { appMode == .campus }
    var isGraduateMode: Bool { isCampusMode && campusIdentity == .graduate }
    var isUndergraduateMode: Bool { isCampusMode && campusIdentity == .undergraduate }
    @Published private(set) var isGraduateCASBound = false
    @Published var showsGraduateCASBind = false
    var canUseCAS: Bool { isCampusMode && (!isGraduateMode || isGraduateCASBound) }

    @Published private(set) var periodSchedule: PeriodScheduleConfig = .xatuDefault
    @Published private(set) var standaloneSemesters: [StandaloneSemester] = []
    @Published private(set) var standaloneSchoolName: String?

    @Published var showsDemoAccount = false
    @Published var occurrences: [CourseOccurrence] = [] {
        didSet {
            let keys = occurrences.filter { !$0.isRemote && !$0.isPlaceholder }.map(\.courseKey)
            guard !keys.isEmpty else { return }
            CoursePalette.register(keys)
        }
    }
    @Published var unitCount = 12
    @Published var studentID = ""
    @Published var fetchedAt: Date?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var isLoggedIn = false

    /// 本次启动是否已经播过首页入场动画（只在进程内有效）
    var hasPlayedIntro = false

    /// 所有学期
    @Published var semesters: [Semester] = []
    /// 当前正在看的学期
    @Published var selectedSemesterID = ""
    /// 学校给的当前学期
    @Published var currentSemesterID = ""
    /// 学生课表 / 班级课表
    @Published var kind: TableKind = .student

    /// 电费：选好的宿舍 + 上次查到的余额
    @Published var dorm: DormSelection?
    @Published var electricityBalance: String?
    @Published var electricityCheckedAt: Date?
    @Published var electricityLoading = false
    @Published var electricityError: String?
    @Published var backgroundElectricityScheduleError: String?
    /// 按天的余额存档，画曲线和历史页都用它
    @Published var electricityHistory: [ElectricityRecord] = []

    @Published var exams: [ExamRecord] = []
    @Published var examsFetchedAt: Date?
    @Published var examsLoading = false
    @Published var examsError: String?
    @Published var examsNotice: String?

    @Published var grades: [GradeRecord] = []
    /// 成绩页看的是当前学期还是所有学期
    @Published var gradeScope: GradeScope = .current
    @Published var gradesFetchedAt: Date?
    @Published var gradesLoading = false
    @Published var plan: PlanSnapshot = .empty
    @Published var planCatalog = PlanCatalog(updatedAt: .distantPast, courses: [])
    @Published var inAppNotice: InAppNotice?
    @Published var deepLink: DeepLink?
    @Published var pendingCampusPage: CampusPage?
    @Published var planFetchedAt: Date?
    @Published var planLoading = false
    @Published var planError: String?
    @Published var gradesError: String?
    /// 成绩页自带的汇总（门数/总学分/平均绩点），页面里有就用页面的
    @Published var gradeSummary: EamsService.GradeSummary?

    @Published var weekOneMonday: Date = AppState.fallStart
    /// 需要验证码/动态码时弹出网页登录
    @Published var showsWebLogin = false
    @Published var webLoginSessionID = UUID()
    /// 研究生系统会话过期时弹出图形验证码续期
    @Published var showsGraduateRelogin = false

    /// 2026-09-07 是第 1 周周一
    static let fallStart: Date = {
        var components = DateComponents()
        components.year = 2026
        components.month = 9
        components.day = 7
        return Calendar(identifier: .gregorian).date(from: components) ?? Date()
    }()

    private var studentTableID: String?
    private var classTableID: String?
    private var projectID = ""
    /// 登录页填的账号密码，网页兜底登录成功后存进 Keychain
    private var pendingCredentials: (student: String, password: String)?
    private var pendingPasswordVerified = false

    private var sessionGeneration = UUID()
    private let currentTableStore = TimetableStore(fileName: "current-timetable.json")
    @Published private(set) var currentTable: TimetableSnapshot?
    private let currentExamStore = ExamStore(fileName: "current-exams.json")
    @Published private(set) var currentExams: [ExamRecord] = []
    private var currentExamsFetchedAt: Date?
    private var examContext = ""
    private var gradeContext = ""
    private let scheduleStore = ScheduleStore()
    @Published var scheduleItems: [ScheduleItem] = []

    private let chaoxingStore = ChaoxingStore()
    @Published var isChaoxingConnected = false
    @Published var chaoxingAccountHint: String? = nil
    @Published var chaoxingCourses: [ChaoxingCourseProgress] = []
    @Published var chaoxingSyncedAt: Date? = nil
    @Published var chaoxingSyncing = false
    @Published var chaoxingSyncProgress: String? = nil
    @Published var chaoxingError: String? = nil
    @Published var chaoxingWarnings: [String] = []
    @Published var chaoxingAuthExpired = false
    @Published var chaoxingTrackedCourseIDs: Set<String> = []
    @Published var chaoxingExcludedCourseIDs: Set<String> = []
    @Published var chaoxingActiveTaskCourseIDs: Set<Int64> = []

    func hasExamContext(_ semester: String) -> Bool { examContext == semester }
    func hasGradeContext(_ semester: String) -> Bool {
        gradeContext == (gradeScope == .all ? "all" : semester)
    }

    private var cachedCalendarSpans: [SemesterMatcher.CalendarSpan] {
        CalendarCache.scheduleSpans.map { .init(start: $0.start, end: $0.end) }
    }

    private func resolveCurrentSemesterID(from list: [Semester], serverSemesterID: String?) -> String {
        SemesterMatcher.resolveCurrentSemesterID(
            semesters: list,
            serverSemesterID: serverSemesterID,
            calendarSpans: cachedCalendarSpans,
            today: Date()
        )
    }

    private var validCurrentTable: TimetableSnapshot? {
        guard let table = currentTable else { return nil }
        guard table.studentID.isEmpty || table.studentID == studentID else { return nil }
        if !currentSemesterID.isEmpty && table.semesterID != currentSemesterID { return nil }
        guard table.kind == nil || table.kind == TableKind.student.rawValue else { return nil }
        return table
    }

    var hasHomeTimetable: Bool {
        if isStandaloneMode { return standaloneWorkspace != nil }
        if isDemoMode { return true }
        return (isCurrentSemester && kind == .student) || validCurrentTable != nil
    }

    var homeSemesterID: String {
        if isStandaloneMode {
            return standaloneWorkspace?.currentSemester().id ?? currentSemesterID
        }
        return currentSemesterID.isEmpty ? selectedSemesterID : currentSemesterID
    }

    var homeSemesterName: String {
        semesters.first(where: { $0.id == homeSemesterID })?.name ?? "当前学期"
    }

    var homeFetchedAt: Date? {
        if isStandaloneMode {
            return standaloneWorkspace?.currentSemester().updatedAt
        }
        if isDemoMode { return fetchedAt }
        return (isCurrentSemester && kind == .student) ? fetchedAt : validCurrentTable?.fetchedAt
    }

    var reminderMonday: Date {
        if isStandaloneMode {
            return standaloneWorkspace?.currentSemester().weekOneMonday ?? weekOneMonday
        }
        if isDemoMode { return semesterStartMonday }
        if isCurrentSemester && kind == .student { return semesterStartMonday }
        let targetID = currentSemesterID
        if let anchor = manualWeekAnchor, anchor.semesterID == targetID { return anchor.monday }
        if let anchor = validCurrentTable?.manualWeekAnchor, anchor.semesterID == targetID { return anchor.monday }
        if let raw = semesters.first(where: { $0.id == targetID })?.startDate
            ?? validCurrentTable?.semesters?.first(where: { $0.id == targetID })?.startDate,
           let date = Self.parseDate(raw),
           let monday = Self.mondayOfWeek(containing: date) {
            return monday
        }
        if isGraduateMode,
           let semester = semesters.first(where: { $0.id == targetID })
            ?? validCurrentTable?.semesters?.first(where: { $0.id == targetID }) {
            return GraduateParser.inferGraduateSemesterMonday(
                semesterName: semester.name,
                calendarSpans: cachedCalendarSpans
            )
        }
        return validCurrentTable?.weekOneMonday ?? weekOneMonday
    }
    var reminderOccurrences: [CourseOccurrence] {
        if isStandaloneMode {
            guard let workspace = standaloneWorkspace else { return occurrences }
            let current = workspace.currentSemester()
            if current.id == selectedSemesterID { return occurrences }
            let edits = (try? editStore.load())?[Self.standaloneAccountID]?[current.id] ?? []
            return EditedTimetable(
                base: current.occurrences,
                edits: edits,
                monday: current.weekOneMonday,
                unitCount: workspace.periodSchedule.periodCount
            ).occurrences
        }
        if isDemoMode { return occurrences }
        if isCurrentSemester && kind == .student { return occurrences }
        guard let table = validCurrentTable else { return [] }
        let edits = (try? editStore.load())?[studentID]?[currentSemesterID] ?? []
        return EditedTimetable(base: table.occurrences, edits: edits,
                               monday: reminderMonday, unitCount: table.unitCount).occurrences
    }

    var homeWeek: Int {
        guard hasHomeTimetable else { return 0 }
        let raw = TimetableDates.week(of: Date(), monday: reminderMonday)
        return min(max(raw, TimetableDates.weeks.lowerBound), TimetableDates.weeks.upperBound)
    }

    func homeOccurrences(in week: Int) -> [CourseOccurrence] {
        reminderOccurrences.compactMap { occurrence in
            guard occurrence.weeks.contains(week) else { return nil }
            var item = occurrence
            item.weeks = [week]
            return item
        }
    }

    private let store = TimetableStore()
    private let editStore = TimetableEditStore()
    private let peerStore = PeerTimetableStore()
    private let standaloneStore = StandaloneTimetableStore()
    private var standaloneWorkspace: StandaloneWorkspace?
    private var officialOccurrences: [CourseOccurrence] = []
    private var hasHiddenCoursesInSnapshot = false
    private var manualWeekAnchor: TimetableSnapshot.WeekAnchor?
    @Published private(set) var timetableEdits: [TimetableEdit] = []
    @Published private(set) var pendingTimetableEdits: [UUID: [Int]] = [:]
    @Published private(set) var peerTimetables: [PeerTimetable] = []
    @Published var selectedParticipantIDs: [String] = [TimetableMemberID.selfID]
    @Published private(set) var calendarSyncing = false
    @Published private(set) var calendarLastSyncedAt: Date?
    @Published private(set) var calendarSyncError: String?
    @Published private(set) var reminderSyncing = false
    @Published private(set) var reminderLastSyncedAt: Date?
    @Published private(set) var reminderSyncError: String?
    private var notificationRefresh: Task<Void, Never>?
    private var calendarSyncTask: Task<Void, Never>?
    private var reminderSyncTask: Task<Void, Never>?
    private let cas = CASService()
    private let eams = EamsService()
    private let graduate = GraduateService()
    private let pay = PayService()
    private let freeClassroomService = FreeClassroomService()
    private var electricProjectsCache: [PayProject] = []

    /// 正在进行的自动登录任务，多个请求共用
    private var reloginTask: Task<Void, Error>?
    private var casReloginTask: Task<Void, Error>?
    private var pendingGraduateCASAction: (() -> Void)?
    private let examStore = ExamStore()
    private let gradeStore = GradeStore()
    private let planStore = PlanStore()

    init(isDemo: Bool = false) {
        isDemoMode = isDemo
        if isDemo {
            appMode = .campus
            applyPeriodSchedule(.xatuDefault)
            configureDemoAccount()
            return
        }
        calendarLastSyncedAt = CalendarSyncSettings.lastSyncedAt
        calendarSyncError = CalendarSyncSettings.lastError
        reminderLastSyncedAt = ReminderSyncSettings.lastSyncedAt
        reminderSyncError = ReminderSyncSettings.lastError

        if Preferences.appMode == .standalone {
            activateStandaloneWorkspace(persistMode: false)
            return
        }

        applyPeriodSchedule(.xatuDefault)
        if Preferences.appMode == .unauthenticated {
            CookieVault.restore()
            studentID = Preferences.studentID ?? ""
            appMode = .unauthenticated
            return
        }

        restoreCampusAccountFromDisk()
        if isLoggedIn {
            appMode = .campus
            Preferences.appMode = .campus
        } else {
            appMode = .unauthenticated
        }
    }

    private func restoreCampusAccountFromDisk() {
        campusIdentity = Preferences.campusIdentity
        // 先把上次存的登录 cookie 塞回来，再读缓存
        CookieVault.restore()
        studentID = Preferences.studentID ?? ""
        dorm = Preferences.dorm
        electricityBalance = Preferences.electricityBalance
        electricityCheckedAt = Preferences.electricityCheckedAt
        electricityHistory = ElectricityHistoryStore.load()
        if let payload = currentExamStore.load(), payload.account == studentID {
            currentExams = payload.exams
            currentExamsFetchedAt = payload.fetchedAt
        }
        if let payload = examStore.load(), payload.account == studentID {
            examContext = payload.context ?? ""
            exams = payload.exams
            examsFetchedAt = payload.fetchedAt
        }
        if let payload = gradeStore.load(), payload.account == studentID {
            gradeContext = payload.context ?? ""
            gradeScope = gradeContext == "all" ? .all : .current
            grades = payload.grades
            gradesFetchedAt = payload.fetchedAt
        }
        if let payload = planStore.load(), payload.account == studentID {
            plan = payload.plan
            planFetchedAt = payload.fetchedAt
            planCatalog = PlanCatalogStore.load()
        }
        let diskCurrentTable = currentTableStore.load()
        if let snapshot = store.load(),
           studentID.isEmpty || snapshot.studentID.isEmpty || snapshot.studentID == studentID {
            officialOccurrences = snapshot.occurrences
            hasHiddenCoursesInSnapshot = snapshot.includesHiddenCourses == true
            manualWeekAnchor = snapshot.manualWeekAnchor
            unitCount = snapshot.unitCount
            weekOneMonday = snapshot.weekOneMonday
            fetchedAt = snapshot.fetchedAt
            studentID = snapshot.studentID.isEmpty ? studentID : snapshot.studentID
            semesters = snapshot.semesters ?? []
            selectedSemesterID = snapshot.selectedSemesterID ?? snapshot.semesterID
            let savedCurrent = snapshot.currentSemesterID ?? snapshot.semesterID
            currentSemesterID = semesters.isEmpty
                ? savedCurrent
                : resolveCurrentSemesterID(from: semesters, serverSemesterID: savedCurrent)
            if let raw = snapshot.kind, let parsed = TableKind(rawValue: raw) {
                kind = parsed
            }
            rebuildTimetable()
            reloadScheduleItems()
            if isCurrentSemester && kind == .student {
                currentTable = snapshot
                if diskCurrentTable?.semesterID != snapshot.semesterID || diskCurrentTable?.studentID != studentID {
                    currentTableStore.save(snapshot)
                }
            }
            isLoggedIn = true
        }
        if currentTable == nil,
           let table = diskCurrentTable,
           table.studentID.isEmpty || table.studentID == studentID,
           currentSemesterID.isEmpty || table.semesterID == currentSemesterID,
           table.kind == nil || table.kind == TableKind.student.rawValue {
            currentTable = table
        }
        if currentExamStore.load()?.context != currentSemesterID {
            currentExams = []
            currentExamsFetchedAt = nil
        }
        syncGraduateCASBindState()
    }

    private func syncGraduateCASBindState() {
        let bound = campusIdentity == .graduate
            && !studentID.isEmpty
            && !(Keychain.loadCASPassword(account: studentID) ?? "").isEmpty
        if isGraduateCASBound != bound {
            isGraduateCASBound = bound
        }
    }

    private func applyPeriodSchedule(_ config: PeriodScheduleConfig) {
        let normalized = config.normalized()
        PeriodSchedule.current = normalized
        periodSchedule = PeriodSchedule.current
    }

    private func clearCampusMemoryState() {
        exams = []
        currentExams = []
        grades = []
        gradeSummary = nil
        plan = .empty
        planCatalog = PlanCatalog(updatedAt: .distantPast, courses: [])
        examsFetchedAt = nil
        gradesFetchedAt = nil
        planFetchedAt = nil
        currentExamsFetchedAt = nil
        examContext = ""
        gradeContext = ""
        currentTable = nil
        electricProjectsCache = []
        studentTableID = nil
        classTableID = nil
        projectID = ""
        dorm = nil
        electricityBalance = nil
        electricityCheckedAt = nil
        electricityError = nil
        electricityHistory = []
        errorMessage = nil
        planError = nil
        examsError = nil
        examsNotice = nil
        gradesError = nil
        backgroundElectricityScheduleError = nil
        showsWebLogin = false
        deepLink = nil
        pendingCampusPage = nil
        hasHiddenCoursesInSnapshot = false
        manualWeekAnchor = nil
    }

    private func syncFromStandaloneWorkspace(_ workspace: StandaloneWorkspace) {
        standaloneWorkspace = workspace
        standaloneSemesters = workspace.semesters
        standaloneSchoolName = workspace.schoolName
        let selected = workspace.selectedSemester
        let current = workspace.currentSemester()
        studentID = Self.standaloneAccountID
        kind = .student
        semesters = workspace.semesters.map(\.asSemester)
        selectedSemesterID = selected.id
        currentSemesterID = current.id
        weekOneMonday = selected.weekOneMonday
        officialOccurrences = selected.occurrences
        fetchedAt = selected.updatedAt
        manualWeekAnchor = nil
        hasHiddenCoursesInSnapshot = false
        applyPeriodSchedule(workspace.periodSchedule)
        unitCount = workspace.periodSchedule.periodCount
        rebuildTimetable()
    }

    private func activateStandaloneWorkspace(persistMode: Bool) {
        var workspace = standaloneStore.load() ?? StandaloneWorkspace.initial()
        workspace.normalize()
        standaloneStore.save(workspace)
        clearCampusMemoryState()
        appMode = .standalone
        if persistMode {
            Preferences.appMode = .standalone
        }
        syncFromStandaloneWorkspace(workspace)
        reloadScheduleItems()
        isLoggedIn = true
    }

    func enterStandaloneMode() {
        guard !isDemoMode, !isLoading else { return }
        sessionGeneration = UUID()
        reloginTask?.cancel()
        reloginTask = nil
        webLoginSessionID = UUID()
        pendingCredentials = nil
        pendingPasswordVerified = false
        dismissNotice()
        activateStandaloneWorkspace(persistMode: true)
        publishWidgetSnapshot()
        PhoneWatchBridge.shared.start(app: self)
        PhoneWatchBridge.shared.publish(force: true)
        scheduleBackgroundElectricityRefresh()
        Task {
            await rescheduleNotifications()
            await syncCalendarIfNeeded()
        }
    }

    func leaveStandaloneMode() {
        guard !isDemoMode, isStandaloneMode else { return }
        sessionGeneration = UUID()
        reloginTask?.cancel()
        reloginTask = nil
        dismissNotice()
        standaloneWorkspace = nil
        standaloneSemesters = []
        standaloneSchoolName = nil
        officialOccurrences = []
        occurrences = []
        timetableEdits = []
        pendingTimetableEdits = [:]
        peerTimetables = []
        selectedParticipantIDs = [TimetableMemberID.selfID]
        scheduleItems = []
        clearInMemoryChaoxingState()
        semesters = []
        selectedSemesterID = ""
        currentSemesterID = ""
        fetchedAt = nil
        errorMessage = nil
        studentID = Preferences.studentID ?? ""
        applyPeriodSchedule(.xatuDefault)
        unitCount = PeriodSchedule.periodCount
        weekOneMonday = Self.fallStart
        appMode = .unauthenticated
        Preferences.appMode = .unauthenticated
        campusIdentity = Preferences.campusIdentity
        isLoggedIn = false
        syncGraduateCASBindState()
        publishWidgetSnapshot()
        Task { await rescheduleNotifications() }
        PhoneWatchBridge.shared.start(app: self)
        PhoneWatchBridge.shared.publish(force: true)
        scheduleBackgroundElectricityRefresh()
    }

    func addStandaloneSemester(name: String, weekOneMonday: Date) {
        guard isStandaloneMode, var workspace = standaloneWorkspace else { return }
        workspace.addSemester(name: name, weekOneMonday: weekOneMonday, select: true)
        workspace.normalize()
        standaloneStore.save(workspace)
        syncFromStandaloneWorkspace(workspace)
        publishWidgetSnapshot()
        PhoneWatchBridge.shared.publish(force: true)
        Task {
            await rescheduleNotifications()
            await syncCalendarIfNeeded()
        }
    }

    func updateStandaloneSemester(id: String, name: String, weekOneMonday: Date) {
        guard isStandaloneMode, var workspace = standaloneWorkspace else { return }
        workspace.updateSemester(id: id, name: name, weekOneMonday: weekOneMonday)
        workspace.normalize()
        standaloneStore.save(workspace)
        syncFromStandaloneWorkspace(workspace)
        publishWidgetSnapshot()
        PhoneWatchBridge.shared.publish(force: true)
        Task {
            await rescheduleNotifications()
            await syncCalendarIfNeeded()
        }
    }

    @discardableResult
    func deleteStandaloneSemester(id: String) -> Bool {
        guard isStandaloneMode, var workspace = standaloneWorkspace,
              workspace.deleteSemester(id: id) else { return false }
        workspace.normalize()
        standaloneStore.save(workspace)
        if var accounts = try? editStore.load() {
            accounts[Self.standaloneAccountID]?[id] = nil
            try? editStore.save(accounts)
        }
        let peersToDelete = peerStore.peers(account: Self.standaloneAccountID, semesterID: id)
        for peer in peersToDelete {
            _ = peerStore.delete(peerID: peer.id, account: Self.standaloneAccountID, semesterID: id)
        }
        syncFromStandaloneWorkspace(workspace)
        publishWidgetSnapshot()
        PhoneWatchBridge.shared.publish(force: true)
        Task {
            await rescheduleNotifications()
            await syncCalendarIfNeeded()
        }
        return true
    }

    func updateStandalonePeriodSchedule(_ config: PeriodScheduleConfig) {
        guard isStandaloneMode, var workspace = standaloneWorkspace else { return }
        workspace.updatePeriodSchedule(config)
        workspace.normalize()
        standaloneStore.save(workspace)
        syncFromStandaloneWorkspace(workspace)
        publishWidgetSnapshot()
        PhoneWatchBridge.shared.publish(force: true)
        Task {
            await rescheduleNotifications()
            await syncCalendarIfNeeded()
        }
    }

    func applyStandaloneImport(
        schoolName: String?,
        semesterName: String,
        mode: StandaloneImportMode,
        weekOneMonday: Date,
        occurrences: [CourseOccurrence],
        periodSchedule: PeriodScheduleConfig?
    ) {
        guard isStandaloneMode, var workspace = standaloneWorkspace else { return }
        let targetSemesterID = workspace.applyImport(
            schoolName: schoolName,
            semesterName: semesterName,
            mode: mode,
            weekOneMonday: weekOneMonday,
            occurrences: occurrences,
            periodSchedule: periodSchedule
        )
        workspace.normalize()
        standaloneStore.save(workspace)
        if mode == .overwriteCurrent,
           var accounts = try? editStore.load() {
            accounts[Self.standaloneAccountID]?[targetSemesterID] = nil
            try? editStore.save(accounts)
        }
        syncFromStandaloneWorkspace(workspace)
        publishWidgetSnapshot()
        PhoneWatchBridge.shared.publish(force: true)
        Task {
            await rescheduleNotifications()
            await syncCalendarIfNeeded()
        }
    }

    // MARK: - 缓存策略

    /// 某类数据是否已经过期（没数据也算过期）
    func isStale(_ kind: CacheKind) -> Bool {
        guard !isDemoMode, !isStandaloneMode else { return false }
        if !AcademicRefreshSettings.reduced {
            let now = Date()
            switch kind {
            case .timetable:
                return AcademicRefreshPolicy.needsDailyRefresh(homeFetchedAt, now: now)
            case .plan:
                return plan.sections.isEmpty || planFetchedAt == nil
            case .grades:
                return AcademicRefreshPolicy.gradesEnabled(terms: refreshTerms, now: now) &&
                    AcademicRefreshPolicy.needsDailyRefresh(gradesFetchedAt, now: now)
            case .exams:
                return !AcademicRefreshPolicy.isVacation(terms: refreshTerms, now: now) &&
                    AcademicRefreshPolicy.needsDailyRefresh(currentExamsFetchedAt, now: now)
            }
        }
        switch kind {
        case .timetable:
            guard let fetched = homeFetchedAt else { return true }
            return Date().timeIntervalSince(fetched) >= kind.lifetime
        case .plan:
            guard !plan.sections.isEmpty, let fetched = planFetchedAt else { return true }
            return Date().timeIntervalSince(fetched) >= kind.lifetime
        case .grades:
            guard !grades.isEmpty, let fetched = gradesFetchedAt else { return true }
            return Date().timeIntervalSince(fetched) >= kind.lifetime
        case .exams:
            guard let fetched = currentExamsFetchedAt else { return true }
            return Date().timeIntervalSince(fetched) >= kind.lifetime
        }
    }

    private var refreshTerms: [AcademicRefreshPolicy.Term] {
        let spans = CalendarCache.scheduleSpans
        var terms = spans.compactMap { span -> AcademicRefreshPolicy.Term? in
            guard let start = Self.parseDate(span.start), let end = Self.parseDate(span.end), end >= start else { return nil }
            return .init(start: start, end: end)
        }
        // School metadata supplies dates when no calendar is cached, including a newly started term.
        for semester in semesters {
            guard let raw = semester.startDate, let start = Self.parseDate(raw),
                  !terms.contains(where: { abs($0.start.timeIntervalSince(start)) < 30 * 86400 }) else { continue }
            terms.append(.init(start: start, end: nil))
        }
        if let first = CalendarCache.load()?.semesters.sorted(by: { $0.start < $1.start }).first,
           let start = Self.parseDate(first.start),
           let nextStart = Calendar.current.date(byAdding: .day, value: 364, to: start),
           !terms.contains(where: { abs($0.start.timeIntervalSince(nextStart)) < 30 * 86400 }) {
            terms.append(.init(start: nextStart, end: nil))
        }
        if terms.isEmpty { terms = [.init(start: weekOneMonday, end: nil)] }
        return terms
    }

    /// 按类型刷新一份数据
    func refresh(_ kind: CacheKind) async {
        switch kind {
        case .timetable:
            await refreshCurrentTimetable()
        case .plan:
            await refreshPlan()
        case .grades:
            await refreshGrades()
        case .exams:
            await refreshExams(semesterID: currentSemesterID)
        }
    }

// MARK: - 派生状态

    var currentWeek: Int { week(of: Date()) }

    var isCurrentSemester: Bool {
        selectedSemesterID.isEmpty || selectedSemesterID == currentSemesterID
    }

    var semesterName: String {
        semesters.first(where: { $0.id == selectedSemesterID })?.name ?? "当前学期"
    }

    var hasClassTable: Bool { classTableID != nil }

    /// 当前查看学期第 1 周的周一，优先使用手动校正，其次使用教务开学日期，研究生使用学年推断。
    var semesterStartMonday: Date {
        if let anchor = manualWeekAnchor, anchor.semesterID == timetableSemesterID {
            return anchor.monday
        }
        if let semester = semesters.first(where: { $0.id == timetableSemesterID }),
           let raw = semester.startDate,
           let day = AppState.parseDate(raw),
           let monday = AppState.mondayOfWeek(containing: day) {
            return monday
        }
        if isGraduateMode,
           let semester = semesters.first(where: { $0.id == timetableSemesterID }) {
            return GraduateParser.inferGraduateSemesterMonday(
                semesterName: semester.name,
                calendarSpans: cachedCalendarSpans
            )
        }
        return weekOneMonday
    }

    func week(of date: Date) -> Int {
        let week = TimetableDates.week(of: date, monday: semesterStartMonday)
        return min(max(week, TimetableDates.weeks.lowerBound), TimetableDates.weeks.upperBound)
    }

    func occurrences(in week: Int) -> [CourseOccurrence] {
        occurrences.compactMap { occurrence in
            guard occurrence.weeks.contains(week) else { return nil }
            var item = occurrence
            item.weeks = [week]
            return item
        }
    }

    // MARK: - 周次对齐

    static func parseDate(_ raw: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd", "yyyy/MM/dd", "yyyy-MM-dd HH:mm:ss"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: raw.trimmingCharacters(in: .whitespaces)) {
                return date
            }
        }
        return nil
    }

    /// 取某一天所在那一周的周一
    static func mondayOfWeek(containing date: Date) -> Date? {
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: start) // 1=周日
        let offset = (weekday + 5) % 7 // 周一=0
        return calendar.date(byAdding: .day, value: -offset, to: start)
    }

    /// 用教务首页的"现在是第几周"反过来校准第 1 周周一
    func applyOfficialWeek(_ week: Int, on date: Date = Date()) {
        guard week > 0, let thisMonday = AppState.mondayOfWeek(containing: date) else { return }
        let calendar = Calendar(identifier: .gregorian)
        if let base = calendar.date(byAdding: .day, value: -(week - 1) * 7, to: thisMonday) {
            weekOneMonday = base
            rebuildTimetable()
        }
    }

    /// 登录后先问一次教务首页，别按自己猜的校历算
    func calibrateFromServer() async {
        guard !isDemoMode, !isStandaloneMode, !isGraduateMode else { return }
        let generation = sessionGeneration
        guard let week = await eams.fetchOfficialWeek(), generation == sessionGeneration, !Task.isCancelled else { return }
        applyOfficialWeek(week)
        persist()
    }

    // MARK: - 登录 / 刷新

    func login(student: String, password: String) async {
        guard !isLoading, !isDemoMode else { return }
        sessionGeneration = UUID()
        reloginTask?.cancel()
        let generation = sessionGeneration
        pendingPasswordVerified = false
        isLoading = true
        errorMessage = nil
        pendingCredentials = (student, password)
        if let saved = Preferences.studentID, !saved.isEmpty, saved != student {
            CASService.recordDiagnostic("login 检测到切换账号，清理旧校园 Cookie")
            clearXatuCookies()
            CookieVault.clear()
        }
        do {
            try await cas.login(username: student, password: password)
            guard generation == sessionGeneration else { throw CancellationError() }
            pendingPasswordVerified = true
            try Keychain.savePassword(password, account: student)
            Preferences.studentID = student
            Preferences.campusIdentity = .undergraduate
            campusIdentity = .undergraduate
            syncGraduateCASBindState()
            applyPeriodSchedule(.xatuDefault)
            restoreCampusPreferencesIfNeeded()
            setTimetableAccount(student)
            try await bootstrap()
            selectedSemesterID = currentSemesterID
            await calibrateFromServer()
            try await loadTable()
            CookieVault.pinAndSave()
            showsWebLogin = false
            showsGraduateRelogin = false
            dismissNotice()
            appMode = .campus
            Preferences.appMode = .campus
            isLoggedIn = true
            syncGraduateCASBindState()
            pendingCredentials = nil
        } catch {
            if generation == sessionGeneration, !Task.isCancelled {
                CASService.recordDiagnostic("login 失败: \(String(describing: type(of: error))) - \(error.localizedDescription)", isError: true)
                if (error as NSError).domain == NSOSStatusErrorDomain {
                    errorMessage = "无法保存登录凭证，请稍后重试。"
                } else if pendingPasswordVerified, case AppError.parseFailed = error {
                    presentPostAuthFailure(error)
                } else { presentLoginFailure() }
            }
        }
        isLoading = false
    }

    func prepareGraduateLoginSession() async throws -> GraduateService.LoginSession {
        try await graduate.prepareLoginSession()
    }

    /// 研究生管理信息系统登录；返回是否成功，失败时调用方刷新验证码
    @discardableResult
    func loginGraduate(
        student: String,
        password: String,
        captcha: String,
        session: GraduateService.LoginSession
    ) async -> Bool {
        guard !isLoading, !isDemoMode else { return false }
        let cleanStudent = student.trimmingCharacters(in: .whitespacesAndNewlines)
        sessionGeneration = UUID()
        reloginTask?.cancel()
        let generation = sessionGeneration
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            try await graduate.login(
                username: cleanStudent,
                password: password,
                captcha: captcha,
                session: session
            )
            guard generation == sessionGeneration else { throw CancellationError() }
            try Keychain.savePassword(password, account: cleanStudent)
            Preferences.studentID = cleanStudent
            Preferences.campusIdentity = .graduate
            campusIdentity = .graduate
            applyPeriodSchedule(.xatuDefault)
            restoreCampusPreferencesIfNeeded()
            setTimetableAccount(cleanStudent)
            syncGraduateCASBindState()

            var fetched = try await graduate.fetchTimetable(studentID: cleanStudent)
            guard generation == sessionGeneration else { throw CancellationError() }
            let resolvedCurrent = resolveCurrentSemesterID(from: fetched.semesters, serverSemesterID: fetched.currentSemesterID)
            if !resolvedCurrent.isEmpty && resolvedCurrent != fetched.currentSemesterID {
                fetched = try await graduate.fetchTimetable(studentID: cleanStudent, semesterID: resolvedCurrent)
                guard generation == sessionGeneration else { throw CancellationError() }
            }
            semesters = fetched.semesters
            currentSemesterID = resolvedCurrent.isEmpty ? fetched.currentSemesterID : resolvedCurrent
            selectedSemesterID = currentSemesterID
            if let currentSem = semesters.first(where: { $0.id == selectedSemesterID }) {
                weekOneMonday = GraduateParser.inferGraduateSemesterMonday(
                    semesterName: currentSem.name,
                    calendarSpans: cachedCalendarSpans
                )
            }
            officialOccurrences = fetched.occurrences
            hasHiddenCoursesInSnapshot = true
            unitCount = 12
            kind = .student
            fetchedAt = Date()
            rebuildTimetable()
            persist()
            CookieVault.pinAndSave()
            showsWebLogin = false
            showsGraduateRelogin = false
            dismissNotice()
            appMode = .campus
            Preferences.appMode = .campus
            isLoggedIn = true
            syncGraduateCASBindState()
            publishWidgetSnapshot()
            await rescheduleNotifications()
            await syncCalendarIfNeeded()
            return true
        } catch {
            if generation == sessionGeneration, !Task.isCancelled {
                let message = (error as NSError).domain == NSOSStatusErrorDomain
                    ? "无法保存登录凭证，请稍后重试。"
                    : (error.localizedDescription.isEmpty ? "登录失败，请检查学号、密码或验证码" : error.localizedDescription)
                showNotice(InAppNotice(kind: .loginFailure, message: message))
            }
            return false
        }
    }

    /// 研究生系统会话过期后，用保存的学号密码配合新验证码续期，再重新加载当前课表
    @discardableResult
    func reloginGraduate(captcha: String, session: GraduateService.LoginSession) async -> Bool {
        guard !isDemoMode, isGraduateMode else { return false }
        let account = Preferences.studentID ?? studentID
        guard !account.isEmpty,
              let password = Keychain.loadPassword(account: account), !password.isEmpty else {
            showsGraduateRelogin = false
            logout()
            return false
        }
        isLoading = true
        defer { isLoading = false }
        do {
            try await graduate.login(
                username: account,
                password: password,
                captcha: captcha,
                session: session
            )
            CookieVault.pinAndSave()
            showsGraduateRelogin = false
            dismissNotice()
            let target = selectedSemesterID.isEmpty ? nil : selectedSemesterID
            let fetched = try await graduate.fetchTimetable(studentID: account, semesterID: target)
            let previousCurrent = currentSemesterID
            let wasViewingCurrent = selectedSemesterID.isEmpty || selectedSemesterID == previousCurrent
            let resolvedCurrent = resolveCurrentSemesterID(from: fetched.semesters, serverSemesterID: fetched.currentSemesterID)
            semesters = fetched.semesters
            if !resolvedCurrent.isEmpty {
                currentSemesterID = resolvedCurrent
            } else if !fetched.currentSemesterID.isEmpty {
                currentSemesterID = fetched.currentSemesterID
            }
            if selectedSemesterID.isEmpty || wasViewingCurrent {
                selectedSemesterID = currentSemesterID
            }
            let activeID = selectedSemesterID.isEmpty ? currentSemesterID : selectedSemesterID
            if manualWeekAnchor?.semesterID != activeID,
               let activeSem = semesters.first(where: { $0.id == activeID }) {
                weekOneMonday = GraduateParser.inferGraduateSemesterMonday(
                    semesterName: activeSem.name,
                    calendarSpans: cachedCalendarSpans
                )
            }
            officialOccurrences = fetched.occurrences
            hasHiddenCoursesInSnapshot = true
            unitCount = 12
            kind = .student
            fetchedAt = Date()
            rebuildTimetable()
            persist()
            publishWidgetSnapshot()
            return true
        } catch {
            showNotice(InAppNotice(
                kind: .loginFailure,
                message: error.localizedDescription.isEmpty ? "验证码错误，请重试" : error.localizedDescription
            ))
            return false
        }
    }

    /// 网页登录成功后，cookie 已经落进共享存储，这里把该拉的都拉一遍
    func completeWebLogin(capturedCredentials: CASWebLoginView.CapturedCredentials? = nil) async {
        guard !isLoading, !isDemoMode else { return }
        isLoading = true
        let session = webLoginSessionID
        defer { isLoading = false }
        errorMessage = nil
        let webUser = capturedCredentials?.username?.trimmingCharacters(in: .whitespacesAndNewlines)
        let webPass = capturedCredentials?.password
        let resolvedStudent = (webUser?.isEmpty == false ? webUser : nil)
            ?? pendingCredentials?.student
            ?? Preferences.studentID
        let resolvedPassword = (webPass?.isEmpty == false ? webPass : nil)
            ?? pendingCredentials?.password
        CASService.recordDiagnostic("completeWebLogin 开始 hasStudent=\(!(resolvedStudent ?? "").isEmpty) hasPassword=\(!(resolvedPassword ?? "").isEmpty) fromWeb=\(!(webPass ?? "").isEmpty)")
        do {
            applyPeriodSchedule(.xatuDefault)
            restoreCampusPreferencesIfNeeded()
            if let student = resolvedStudent, !student.isEmpty {
                setTimetableAccount(student)
            }
            try await bootstrap()
            try Task.checkCancellation()
            guard session == webLoginSessionID else { return }
            if selectedSemesterID.isEmpty {
                selectedSemesterID = currentSemesterID
            }
            await calibrateFromServer()
            try await loadTable()

            try Task.checkCancellation()
            guard session == webLoginSessionID else { return }
            CookieVault.pinAndSave()
            if let student = resolvedStudent, !student.isEmpty {
                if let password = resolvedPassword, !password.isEmpty {
                    do {
                        try Keychain.savePassword(password, account: student)
                        CASService.recordDiagnostic("completeWebLogin 已保存密码到 Keychain (fromWeb=\(!(webPass ?? "").isEmpty))")
                    } catch {
                        CASService.recordDiagnostic("completeWebLogin 保存密码失败: \(error.localizedDescription)", isError: true)
                    }
                }
                Preferences.studentID = student
                Preferences.campusIdentity = .undergraduate
                campusIdentity = .undergraduate
            }
            pendingCredentials = nil
            pendingPasswordVerified = false
            showsWebLogin = false
            dismissNotice()
            appMode = .campus
            Preferences.appMode = .campus
            isLoggedIn = true
            syncGraduateCASBindState()
            await rescheduleNotifications()
            await syncCalendarIfNeeded()
        } catch {
            guard !Task.isCancelled, session == webLoginSessionID else { return }
            CASService.recordDiagnostic("completeWebLogin 失败: \(error.localizedDescription)", isError: true)
            if case AppError.parseFailed = error {
                presentPostAuthFailure(error)
            } else {
                presentLoginFailure()
            }
        }
    }

    func cancelWebLogin() {
        webLoginSessionID = UUID()
        showsWebLogin = false
        pendingCredentials = nil
        pendingPasswordVerified = false
        if inAppNotice?.kind == .loginFailure { dismissNotice() }
    }

    private func presentLoginFailure() {
        errorMessage = nil
        webLoginSessionID = UUID()
        showsWebLogin = true
        showNotice(InAppNotice(kind: .loginFailure, message: "可能是因为密码错误、触发验证码等原因"))
    }

    private func presentPostAuthFailure(_ error: Error) {
        errorMessage = nil
        webLoginSessionID = UUID()
        showsWebLogin = false
        showNotice(InAppNotice(kind: .loginFailure, message: error.localizedDescription))
    }

    private func restoreCampusPreferencesIfNeeded() {
        dorm = Preferences.dorm
        electricityBalance = Preferences.electricityBalance
        electricityCheckedAt = Preferences.electricityCheckedAt
        electricityHistory = ElectricityHistoryStore.load()
    }

    func refresh() async {
        guard !isDemoMode, !isStandaloneMode else { return }
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        do {
            try await withRelogin {
                if !self.isGraduateMode, self.studentTableID == nil || self.semesters.isEmpty {
                    try await self.bootstrap()
                    if self.selectedSemesterID.isEmpty {
                        self.selectedSemesterID = self.currentSemesterID
                    }
                }
                try await self.loadTable()
            }
            isLoggedIn = true
            publishWidgetSnapshot()
            if isCurrentSemester && kind == .student {
                await rescheduleNotifications()
                await syncCalendarIfNeeded()
            }
        } catch {
            handle(error)
        }
        isLoading = false
    }

    /// 换学期
    func selectSemester(_ id: String) async {
        if isStandaloneMode {
            guard !isLoading, id != selectedSemesterID, var workspace = standaloneWorkspace,
                  workspace.selectSemester(id: id) else { return }
            workspace.normalize()
            standaloneStore.save(workspace)
            syncFromStandaloneWorkspace(workspace)
            publishWidgetSnapshot()
            PhoneWatchBridge.shared.publish(force: true)
            await rescheduleNotifications()
            await syncCalendarIfNeeded()
            return
        }
        guard !isLoading, id != selectedSemesterID else { return }
        if isCurrentSemester && kind == .student && fetchedAt != nil {
            persist()
        }
        selectedSemesterID = id
        officialOccurrences = []
        fetchedAt = nil
        rebuildTimetable()
        await reloadTable()
    }

    /// 换课表类型
    func selectKind(_ newKind: TableKind) async {
        guard !isStandaloneMode, !isGraduateMode else { return }
        guard !isLoading, newKind != kind else { return }
        if isCurrentSemester && kind == .student && fetchedAt != nil {
            persist()
        }
        kind = newKind
        officialOccurrences = []
        fetchedAt = nil
        rebuildTimetable()
        await reloadTable()
    }

    /// 回到当前学期的学生课表（合并切换学期与课表类型，避免重复拉取）
    func returnToCurrentStudentTimetable() async {
        if isStandaloneMode {
            let targetID = standaloneWorkspace?.currentSemester().id ?? currentSemesterID
            if !targetID.isEmpty, targetID != selectedSemesterID {
                await selectSemester(targetID)
            }
            return
        }
        let targetSemester = currentSemesterID.isEmpty ? selectedSemesterID : currentSemesterID
        let targetKind: TableKind = .student
        guard !isLoading, !targetSemester.isEmpty else { return }
        guard selectedSemesterID != targetSemester || kind != targetKind else { return }
        if isCurrentSemester && kind == .student && fetchedAt != nil {
            persist()
        }
        selectedSemesterID = targetSemester
        kind = targetKind
        if let cached = validCurrentTable {
            officialOccurrences = cached.occurrences
            unitCount = cached.unitCount
            fetchedAt = cached.fetchedAt
            hasHiddenCoursesInSnapshot = cached.includesHiddenCourses == true
            rebuildTimetable()
            if isDemoMode { return }
        } else {
            officialOccurrences = []
            fetchedAt = nil
            rebuildTimetable()
            if isDemoMode { return }
        }
        await reloadTable()
    }

    func logout() {
        sessionGeneration = UUID()
        reloginTask?.cancel()
        reloginTask = nil
        webLoginSessionID = UUID()
        if isDemoMode {
            isLoggedIn = false
            return
        }
        if isStandaloneMode {
            leaveStandaloneMode()
            return
        }
        pendingCredentials = nil
        pendingPasswordVerified = false
        showsWebLogin = false
        showsGraduateRelogin = false
        dismissNotice()
        ElectricityRefreshSettings.resetAttempts()
        BackgroundElectricityRefresh.clearExitReminder()
        if let account = Preferences.studentID {
            Keychain.deletePassword(account: account)
            Keychain.deleteCASPassword(account: account)
        }
        showsGraduateCASBind = false
        pendingGraduateCASAction = nil
        isGraduateCASBound = false
        XgYjService.shared.clearSession()
        LibraryService.shared.clearSession()
        Preferences.studentID = nil
        CookieVault.clear()
        HTTPCookieStorage.shared.cookies?.forEach { HTTPCookieStorage.shared.deleteCookie($0) }
        store.clear()
        currentTableStore.clear()
        currentExamStore.clear()
        currentTable = nil
        currentExams = []
        currentExamsFetchedAt = nil
        examContext = ""
        gradeContext = ""
        gradeSummary = nil
        electricProjectsCache = []
        examStore.clear()
        gradeStore.clear()
        planStore.clear()
        exams = []
        examsFetchedAt = nil
        grades = []
        gradesFetchedAt = nil
        plan = PlanSnapshot.empty
        planFetchedAt = nil
        planCatalog = PlanCatalog(updatedAt: Date(), courses: [])
        PlanCatalogStore.clear()
        officialOccurrences = []
        hasHiddenCoursesInSnapshot = false
        manualWeekAnchor = nil
        timetableEdits = []
        pendingTimetableEdits = [:]
        peerTimetables = []
        selectedParticipantIDs = [TimetableMemberID.selfID]
        scheduleItems = []
        clearInMemoryChaoxingState()
        occurrences = []
        studentID = ""
        semesters = []
        selectedSemesterID = ""
        currentSemesterID = ""
        kind = .student
        studentTableID = nil
        classTableID = nil
        fetchedAt = nil
        applyPeriodSchedule(.xatuDefault)
        unitCount = PeriodSchedule.periodCount
        weekOneMonday = AppState.fallStart
        appMode = .unauthenticated
        Preferences.appMode = .unauthenticated
        campusIdentity = Preferences.campusIdentity
        isLoggedIn = false
        syncGraduateCASBindState()
        publishWidgetSnapshot()
        Task { await rescheduleNotifications() }
        PhoneWatchBridge.shared.start(app: self)
        PhoneWatchBridge.shared.publish(force: true)
        scheduleBackgroundElectricityRefresh()
    }

    /// 用当前周次反推第 1 周周一，方便手动校正
    func calibrate(currentWeek: Int) {
        guard let monday = Self.mondayOfWeek(containing: Date()) else { return }
        let targetMonday = TimetableDates.date(week: 2 - currentWeek, day: 1, monday: monday)
        if isStandaloneMode, var workspace = standaloneWorkspace {
            workspace.setWeekOneMonday(targetMonday, for: timetableSemesterID)
            workspace.normalize()
            standaloneStore.save(workspace)
            syncFromStandaloneWorkspace(workspace)
            publishWidgetSnapshot()
            PhoneWatchBridge.shared.publish(force: true)
            Task {
                await rescheduleNotifications()
                await syncCalendarIfNeeded()
            }
            return
        }
        manualWeekAnchor = .init(semesterID: timetableSemesterID, monday: targetMonday)
        if isCurrentSemester && kind != .student, var table = validCurrentTable {
            table.manualWeekAnchor = manualWeekAnchor
            currentTable = table
            currentTableStore.save(table)
        }
        rebuildTimetable()
        persist()
        publishWidgetSnapshot()
        Task {
            await rescheduleNotifications()
            await syncCalendarIfNeeded()
        }
    }

    // MARK: - 内部

    private func reloadTable() async {
        isLoading = true
        errorMessage = nil
        do {
            try await withRelogin { try await self.loadTable() }
            publishWidgetSnapshot()
            if isCurrentSemester && kind == .student {
                await rescheduleNotifications()
                await syncCalendarIfNeeded()
            }
        } catch {
            handle(error)
        }
        isLoading = false
    }

    private func withRelogin(_ operation: () async throws -> Void) async throws {
        try await withReloginValue(operation)
    }

    /// 会话过期、或者网络层被 ATS 之类挡住，都是"清掉 cookie 重登一次"能救回来的
    private func isRecoverable(_ error: AppError) -> Bool {
        switch error {
        case .sessionExpired:
            return true
        case .network(let message):
            return message.contains("App Transport Security") || message.contains("secure connection")
        default:
            return false
        }
    }

    private func clearXatuCookies(preservingGraduate: Bool = false) {
        for cookie in HTTPCookieStorage.shared.cookies ?? []
        where cookie.domain.contains("xatu.edu.cn") || cookie.domain.contains("222.25.2.89") {
            if preservingGraduate && (cookie.domain.contains("yjsy.xatu.edu.cn") || cookie.domain == "222.25.2.89") {
                continue
            }
            HTTPCookieStorage.shared.deleteCookie(cookie)
        }
    }

    func requestGraduateCASBind(onBound: (() -> Void)? = nil) {
        guard isGraduateMode else { return }
        pendingGraduateCASAction = onBound
        showsGraduateCASBind = true
    }

    func cancelGraduateCASBind() {
        showsGraduateCASBind = false
        pendingGraduateCASAction = nil
    }

    func bindGraduateCAS(password: String) async throws {
        guard isGraduateMode else { return }
        let account = (Preferences.studentID ?? studentID).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !account.isEmpty else { throw AppError.sessionExpired }
        guard !password.isEmpty else { throw AppError.loginFailed("请输入统一身份认证密码") }

        try await cas.login(
            username: account,
            password: password,
            service: CASService.graduateService,
            preserveGraduateCookies: true
        )
        try Keychain.saveCASPassword(password, account: account)
        CookieVault.pinAndSave()
        isGraduateCASBound = true
        showsGraduateCASBind = false
        electricityError = nil
        scheduleBackgroundElectricityRefresh()
        publishWidgetSnapshot()
        if dorm != nil {
            Task { await self.refreshElectricity(source: .automatic) }
        }
        let action = pendingGraduateCASAction
        pendingGraduateCASAction = nil
        action?()
    }

    func unbindGraduateCAS() {
        let account = Preferences.studentID ?? studentID
        if !account.isEmpty {
            Keychain.deleteCASPassword(account: account)
        }
        clearXatuCookies(preservingGraduate: true)
        CookieVault.pinAndSave()
        LibraryService.shared.clearSession()
        isGraduateCASBound = false
        showsGraduateCASBind = false
        pendingGraduateCASAction = nil
        electricityError = nil
        scheduleBackgroundElectricityRefresh()
        publishWidgetSnapshot()
    }

    var webSessionGeneration: UUID { sessionGeneration }

    func recoverWebSession(expectedGeneration: UUID) async throws {
        try Task.checkCancellation()
        guard expectedGeneration == sessionGeneration, isLoggedIn else { throw CancellationError() }
        do {
            try await performCASRelogin()
            try Task.checkCancellation()
            guard expectedGeneration == sessionGeneration, isLoggedIn else { throw CancellationError() }
        } catch {
            try Task.checkCancellation()
            guard expectedGeneration == sessionGeneration else { throw CancellationError() }
            _ = contentErrorDescription(error, casOnly: isGraduateMode)
            throw error
        }
    }

    /// CAS 服务专用并发恢复（研究生模式读取独立 CAS 密码，不影响研究生教务 Cookie）。
    private func performCASRelogin() async throws {
        if !isGraduateMode {
            try await performRelogin()
            return
        }
        guard isGraduateCASBound else {
            throw AppError.loginFailed("请先绑定统一身份认证")
        }
        if let existing = casReloginTask {
            try await existing.value
            return
        }

        let task = Task<Void, Error> {
            if try await CASService.silentRenew(service: CASService.graduateService) {
                try Task.checkCancellation()
                CookieVault.pinAndSave()
                return
            }
            try await self.rawGraduateCASRelogin()
        }
        casReloginTask = task
        let generation = sessionGeneration
        defer { if generation == sessionGeneration { casReloginTask = nil } }
        try await task.value
    }

    private func rawGraduateCASRelogin() async throws {
        let account = Preferences.studentID ?? studentID
        guard !account.isEmpty,
              let password = Keychain.loadCASPassword(account: account), !password.isEmpty else {
            CASService.recordDiagnostic("rawGraduateCASRelogin 缺少已保存的 CAS 密码", isError: true)
            throw AppError.loginFailed("请先绑定统一身份认证")
        }
        do {
            try await cas.login(
                username: account,
                password: password,
                service: CASService.graduateService,
                preserveGraduateCookies: true
            )
            try Task.checkCancellation()
            CookieVault.pinAndSave()
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw error
            }
            if Net.isNetworkFailure(error) {
                CASService.recordDiagnostic("rawGraduateCASRelogin 网络错误（保留登录态）: \(error.localizedDescription)", isError: true)
                throw error is AppError ? error : AppError.network(Net.describe(error))
            }
            CASService.recordDiagnostic("rawGraduateCASRelogin 失败: \(error.localizedDescription)", isError: true)
            throw AppError.reloginFailed("统一身份认证自动续期失败（\(error.localizedDescription)），请更新认证密码")
        }
    }

    private func withCASReloginValue<T>(_ operation: () async throws -> T) async throws -> T {
        if !isGraduateMode {
            return try await withReloginValue(operation)
        }
        let generation = sessionGeneration
        func checkedOperation() async throws -> T {
            try Task.checkCancellation()
            guard generation == sessionGeneration else { throw CancellationError() }
            let result = try await operation()
            try Task.checkCancellation()
            guard generation == sessionGeneration else { throw CancellationError() }
            return result
        }
        do {
            do {
                return try await checkedOperation()
            } catch let error as AppError {
                guard isRecoverable(error) else { throw error }
            } catch {
                guard Net.isTransportProblem(error) else { throw error }
            }
            guard generation == sessionGeneration else { throw CancellationError() }
            try await performCASRelogin()
            return try await checkedOperation()
        } catch {
            guard generation == sessionGeneration else { throw CancellationError() }
            _ = contentErrorDescription(error, casOnly: true)
            throw error
        }
    }

    /// 并发请求共用完整的会话恢复过程，包括静默续期。
    private func performRelogin() async throws {
        if isGraduateMode {
            showsGraduateRelogin = true
            throw AppError.sessionExpired
        }
        if let existing = reloginTask {
            try await existing.value
            return
        }

        let task = Task<Void, Error> {
            if try await CASService.silentRenew() {
                try Task.checkCancellation()
                CookieVault.pinAndSave()
                return
            }
            try await self.rawRelogin()
        }
        reloginTask = task
        let generation = sessionGeneration
        defer { if generation == sessionGeneration { reloginTask = nil } }
        try await task.value
    }

    private func rawRelogin() async throws {
        guard let saved = Preferences.studentID,
              let password = Keychain.loadPassword(account: saved), !password.isEmpty else {
            CASService.recordDiagnostic("rawRelogin 缺少已保存密码 hasStudentID=\(!(Preferences.studentID ?? "").isEmpty)", isError: true)
            throw AppError.sessionExpired
        }
        do {
            try await cas.login(username: saved, password: password)
            try Task.checkCancellation()
            CookieVault.pinAndSave()
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled {
                throw error
            }
            if Net.isNetworkFailure(error) {
                CASService.recordDiagnostic("rawRelogin 网络错误（保留登录态）: \(error.localizedDescription)", isError: true)
                throw error is AppError ? error : AppError.network(Net.describe(error))
            }
            CASService.recordDiagnostic("rawRelogin 失败: \(error.localizedDescription)", isError: true)
            EamsService.lastError = "自动重登失败：\(error.localizedDescription)"
            throw AppError.reloginFailed("登录已过期，自动重新登录没成功（\(error.localizedDescription)），请手动登录一次")
        }
    }

    /// 带返回值版本的 withRelogin
    private func withReloginValue<T>(_ operation: () async throws -> T) async throws -> T {
        let generation = sessionGeneration
        func checkedOperation() async throws -> T {
            try Task.checkCancellation()
            guard generation == sessionGeneration else { throw CancellationError() }
            let result = try await operation()
            try Task.checkCancellation()
            guard generation == sessionGeneration else { throw CancellationError() }
            return result
        }
        do {
            do {
                return try await checkedOperation()
            } catch let error as AppError {
                guard isRecoverable(error) else { throw error }
            } catch {
                guard Net.isTransportProblem(error) else { throw error }
            }
            guard generation == sessionGeneration else { throw CancellationError() }
            try await performRelogin()
            return try await checkedOperation()
        } catch {
            guard generation == sessionGeneration else { throw CancellationError() }
            _ = contentErrorDescription(error)
            throw error
        }
    }

    /// 重登失败或重试后仍过期时返回登录页，保留本地数据和已保存的账号。
    private func contentErrorDescription(_ error: Error, casOnly: Bool = false) -> String? {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { return nil }
        if let appError = error as? AppError {
            switch appError {
            case .sessionExpired, .reloginFailed:
                CASService.recordDiagnostic("会话失效触发退回登录 casOnly=\(casOnly) error=\(appError.errorDescription ?? "")", isError: false)
                if isGraduateMode {
                    if casOnly {
                        return appError.errorDescription
                    }
                    errorMessage = nil
                    examsError = nil
                    examsNotice = nil
                    gradesError = nil
                    showsGraduateRelogin = true
                    return "登录已过期，请验证后继续"
                }
                let wasLoggedIn = isLoggedIn
                errorMessage = nil
                planError = nil
                examsError = nil
                examsNotice = nil
                gradesError = nil
                electricityError = nil
                showsWebLogin = false
                deepLink = nil
                isLoggedIn = false
                if wasLoggedIn {
                    showNotice(InAppNotice(kind: .sessionExpired,
                                           message: "自动重新登录未成功，请手动重新登录"))
                }
                return nil
            default:
                return appError.errorDescription
            }
        }
        return error.localizedDescription
    }

    // MARK: - 考试

    func refreshExams(semesterID: String? = nil) async {
        guard !isDemoMode, isCampusMode, !isGraduateMode else { return }
        guard !examsLoading else { return }
        examsLoading = true
        examsError = nil
        examsNotice = nil
        do {
            let fallback = selectedSemesterID.isEmpty ? currentSemesterID : selectedSemesterID
            let target = semesterID ?? fallback
            let previous = examContext == target ? exams : []
            let result = try await withReloginValue { try await self.eams.fetchExamsResult(semesterID: target) }
            examsNotice = result.serverErrorNotice
            if result.exams.isEmpty && result.hasServerError {
                if !previous.isEmpty {
                    exams = previous
                } else {
                    exams = []
                }
                examsFetchedAt = Date()
                examContext = target
            } else {
                exams = result.exams
                examsFetchedAt = Date()
                examContext = target
                examStore.save(exams, at: examsFetchedAt ?? Date(), account: studentID, context: target)
                if target == currentSemesterID {
                    currentExams = exams
                    currentExamsFetchedAt = examsFetchedAt
                    currentExamStore.save(exams, at: examsFetchedAt ?? Date(), account: studentID, context: target)
                    publishWidgetSnapshot()
                }
                notifyIfNewExams(previous: previous, current: exams, semesterID: target)
                await rescheduleNotifications()
                if target == currentSemesterID {
                    await syncCalendarIfNeeded()
                }
            }
        } catch {
            examsError = contentErrorDescription(error)
        }
        examsLoading = false
    }

    // MARK: - 成绩

    func refreshGrades(semesterID: String? = nil, scope: GradeScope? = nil) async {
        guard !isDemoMode, isCampusMode else { return }
        guard !gradesLoading else { return }
        gradesLoading = true
        gradesError = nil
        gradeSummary = nil
        if isGraduateMode {
            do {
                let previous = gradeContext == "graduate" ? grades : []
                let result = try await graduate.fetchGrades(studentID: studentID)
                grades = result.grades
                gradeSummary = result.summary
                notifyIfNewGrades(previous: previous, current: grades)
                gradesFetchedAt = Date()
                gradeContext = "graduate"
                gradeStore.save(grades, at: gradesFetchedAt ?? Date(), account: studentID, context: gradeContext)
                CookieVault.pinAndSave()
            } catch {
                gradesError = contentErrorDescription(error)
            }
            gradesLoading = false
            return
        }
        if let scope { gradeScope = scope }
        do {
            let targetContext = gradeScope == .all ? "all" : (semesterID ?? (selectedSemesterID.isEmpty ? currentSemesterID : selectedSemesterID))
            let previous = gradeContext == targetContext ? grades : []
            if gradeScope == .all {
                grades = try await withReloginValue { try await self.eams.fetchAllGrades() }
            } else {
                let fallback = selectedSemesterID.isEmpty ? currentSemesterID : selectedSemesterID
                let target = semesterID ?? fallback
                grades = try await withReloginValue { try await self.eams.fetchGrades(semesterID: target) }
            }
            notifyIfNewGrades(previous: previous, current: grades)
            gradeSummary = EamsService.lastGradeSummary
            gradesFetchedAt = Date()
            gradeContext = gradeScope == .all ? "all" : (semesterID ?? (selectedSemesterID.isEmpty ? currentSemesterID : selectedSemesterID))
            gradeStore.save(grades, at: gradesFetchedAt ?? Date(), account: studentID, context: gradeContext)
            if !AcademicRefreshSettings.reduced {
                let scopeKey = gradeScope == .all ? "all" : (semesterID ?? (selectedSemesterID.isEmpty ? currentSemesterID : selectedSemesterID))
                let key = "academic.gradeFingerprint.\(studentID).\(scopeKey)"
                let fingerprint = try GradeRecord.refreshFingerprint(grades)
                let previousFingerprint = UserDefaults.standard.data(forKey: key)
                if previousFingerprint != fingerprint && (!grades.isEmpty || previousFingerprint != nil) {
                    UserDefaults.standard.set(true, forKey: pendingPlanRefreshKey)
                }
                UserDefaults.standard.set(fingerprint, forKey: key)
                await refreshPlanAfterGradeChangeIfNeeded()
            }
        } catch {
            gradesError = contentErrorDescription(error)
        }
        gradesLoading = false
    }

    // MARK: - 新内容提示

    /// 考试：这次多了几场以前没见过的（按 id + 时间 + 考场认）
    private func notifyIfNewExams(previous: [ExamRecord], current: [ExamRecord], semesterID: String) {
        guard !previous.isEmpty, semesterID == selectedSemesterID else { return }
        let fresh = current.filter { exam in
            !previous.contains { $0.id == exam.id && $0.time == exam.time && $0.room == exam.room }
        }
        guard !fresh.isEmpty else { return }
        let names = fresh.prefix(2).map(\.course).joined(separator: "、")
        let tail = fresh.count > 2 ? " 等 \(fresh.count) 场" : ""
        showNotice(InAppNotice(kind: .exam, message: names + tail))
    }

    /// 成绩：以前没分或者分数变了
    private func notifyIfNewGrades(previous: [GradeRecord], current: [GradeRecord]) {
        guard !previous.isEmpty else { return }
        let fresh = current.filter { grade in
            guard !grade.score.isEmpty, grade.score != "--" else { return false }
            guard let old = previous.first(where: { $0.id == grade.id }) else { return true }
            return old.score.isEmpty || old.score == "--" || old.score != grade.score
        }
        guard !fresh.isEmpty else { return }
        let names = fresh.prefix(2).map { "\($0.course) \($0.score)" }.joined(separator: "、")
        let tail = fresh.count > 2 ? " 等 \(fresh.count) 门" : ""
        showNotice(InAppNotice(kind: .grade, message: names + tail))
    }

    func showTipThankYouNotice(for tier: TipTier) {
        showNotice(InAppNotice(
            kind: .tipThankYou,
            message: "收到你请的\(tier.displayLabel)啦，谢谢你的鼓励与支持！"
        ))
    }

    private func showNotice(_ notice: InAppNotice) {
        withAnimation {
            inAppNotice = notice
        }
    }

    func dismissNotice() {
        withAnimation {
            inAppNotice = nil
        }
    }

    // MARK: - 培养计划

    func refreshPlan() async {
        guard !isDemoMode, isCampusMode, !isGraduateMode else { return }
        guard !planLoading else { return }
        planLoading = true
        planError = nil
        let generation = sessionGeneration
        do {
            plan = try await withReloginValue { try await self.eams.fetchPlan() }
            planFetchedAt = Date()
            planStore.save(plan, at: planFetchedAt ?? Date(), account: studentID, context: "plan")
            await refreshPlanCatalogIfNeeded()
            guard generation == sessionGeneration else { throw CancellationError() }
            if !plan.sections.isEmpty { UserDefaults.standard.removeObject(forKey: pendingPlanRefreshKey) }
            if plan.sections.isEmpty {
                planError = "没从页面里认出学分要求，可能是页面改了"
            }
        } catch {
            planError = contentErrorDescription(error)
        }
        planLoading = false
    }

    /// 教学计划里的课程信息（开课学期 / 学时 / 是否必修）取到一次就存本地
    func refreshPlanCatalogIfNeeded(force: Bool = false) async {
        guard !isDemoMode, isCampusMode, !isGraduateMode else { return }
        guard force || planCatalog.courses.isEmpty else { return }
        do {
            let courses = try await withReloginValue { try await self.eams.fetchPlanCatalog() }
            guard !courses.isEmpty else { return }
            planCatalog = PlanCatalog(updatedAt: Date(), courses: courses)
            PlanCatalogStore.save(planCatalog)
        } catch {
            // 拿不到就安静留着旧的，计划完成情况照常显示
            EamsService.lastError = "教学计划没取到：\(error.localizedDescription)"
        }
    }

    func courseInfo(for course: PlanCourse) -> PlanCourseInfo? {
        let code = course.code.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = course.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !code.isEmpty, let hit = planCatalog.courses.first(where: {
            $0.code.trimmingCharacters(in: .whitespacesAndNewlines) == code
        }) {
            return hit
        }
        return planCatalog.courses.first {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines) == name
        }
    }

    // MARK: - 空教室

    func fetchFreeClassroomOptions() async throws -> FreeClassroomOptions {
        guard !isDemoMode, isCampusMode else { return .fallback }
        let semesterID = currentSemesterID
        return try await withReloginValue { try await self.freeClassroomService.fetchOptions(semesterID: semesterID) }
    }

    func searchFreeClassrooms(_ query: FreeClassroomQuery) async throws -> FreeClassroomSearchResult {
        if isDemoMode {
            let demoItems = Self.demoFreeClassrooms.filter { item in
                if !query.campusID.isEmpty {
                    let targetCampus: String?
                    switch query.campusID {
                    case "4": targetCampus = "未央"
                    case "1": targetCampus = "金花"
                    case "22": targetCampus = "XJCL试读"
                    default: targetCampus = nil
                    }
                    if let targetCampus, item.campus != targetCampus { return false }
                }
                return true
            }
            return FreeClassroomSearchResult(items: demoItems, totalCount: demoItems.count, fetchedAt: Date())
        }
        guard isCampusMode else {
            return FreeClassroomSearchResult(items: [], totalCount: 0, fetchedAt: Date())
        }
        let semesterID = currentSemesterID
        return try await withReloginValue { try await self.freeClassroomService.search(query, semesterID: semesterID) }
    }

    private static let demoFreeClassrooms: [FreeClassroom] = [
        FreeClassroom(id: "demo-1", name: "教2-101", building: "教2楼", campus: "未央", type: "多媒体", capacity: 120),
        FreeClassroom(id: "demo-2", name: "教2-204", building: "教2楼", campus: "未央", type: "多媒体", capacity: 90),
        FreeClassroom(id: "demo-3", name: "教3-305", building: "教3楼", campus: "未央", type: "普通", capacity: 60),
        FreeClassroom(id: "demo-4", name: "教6-402", building: "教6楼", campus: "未央", type: "多媒体", capacity: 150),
        FreeClassroom(id: "demo-5", name: "工4-210", building: "工4楼", campus: "未央", type: "实验室", capacity: 45),
        FreeClassroom(id: "demo-6", name: "教二楼-201", building: "教二楼", campus: "金花", type: "多媒体", capacity: 100),
        FreeClassroom(id: "demo-7", name: "教三楼-308", building: "教三楼", campus: "金花", type: "普通", capacity: 70)
    ]

    // MARK: - 电费

    /// Data changes rebuild the scheduled local reminders.
    func rescheduleNotifications() async {
        guard !isDemoMode else { return }
        let previous = notificationRefresh
        let next = Task {
            await previous?.value
            await applyNotificationSchedule()
        }
        notificationRefresh = next
        await next.value
    }

    private func applyNotificationSchedule() async {
        let classOn = NotificationSettings.classOn
        let examOn = NotificationSettings.examOn
        let ddlOn = NotificationSettings.ddlOn
        let eventOn = NotificationSettings.eventOn
        guard isLoggedIn, classOn || examOn || ddlOn || eventOn else {
            await NotificationService.clearAll()
            return
        }
        let officialExams = isUndergraduateMode ? currentExams : []
        let customExams = scheduleItems.compactMap { item -> ExamRecord? in
            guard item.kind == .customExam else { return nil }
            return item.toExamRecord()
        }
        await NotificationService.reschedule(
            occurrences: classOn ? reminderOccurrences : [],
            weekOneMonday: reminderMonday,
            exams: examOn ? (officialExams + customExams) : [],
            scheduleItems: (ddlOn || eventOn) ? scheduleItems : [],
            classLeadMinutes: NotificationSettings.classLeadMinutes,
            examLeadMinutes: NotificationSettings.examLeadMinutes,
            includeDDLs: ddlOn,
            ddlLeadMinutes: NotificationSettings.ddlLeadMinutes,
            includeDDLMorning: NotificationSettings.ddlMorningOn,
            ddlMorningMinutes: NotificationSettings.ddlMorningMinutes,
            includeEvents: eventOn,
            eventLeadMinutes: NotificationSettings.eventLeadMinutes
        )
    }

    func syncCalendarIfNeeded() async {
        guard !isDemoMode, isLoggedIn, CalendarSyncSettings.enabled else { return }
        let generation = sessionGeneration
        let previous = calendarSyncTask
        let next = Task {
            await previous?.value
            await applyCalendarSync(expectedGeneration: generation)
        }
        calendarSyncTask = next
        await next.value
    }

    func removeManagedCalendars() async -> String? {
        let previous = calendarSyncTask
        var failure: String?
        let next = Task {
            await previous?.value
            calendarSyncing = true
            defer { calendarSyncing = false }
            failure = await CalendarSyncService.removeManagedCalendars()
            if failure == nil {
                calendarSyncError = nil
            } else {
                calendarSyncError = failure
            }
        }
        calendarSyncTask = next
        await next.value
        return failure
    }

    private func applyCalendarSync(expectedGeneration: UUID) async {
        guard !isDemoMode, isLoggedIn, expectedGeneration == sessionGeneration,
              CalendarSyncSettings.enabled else { return }
        let includeCourses = CalendarSyncSettings.includeCourses
        let includeExams = CalendarSyncSettings.includeExams
        let includeScheduleItems = CalendarSyncSettings.includeScheduleItems
        guard includeCourses || includeExams || includeScheduleItems else { return }
        calendarSyncing = true
        defer { calendarSyncing = false }

        let officialExams = isUndergraduateMode ? currentExams : []
        let outcome = await CalendarSyncService.sync(
            occurrences: reminderOccurrences,
            weekOneMonday: reminderMonday,
            exams: includeExams ? officialExams : [],
            scheduleItems: scheduleItems,
            layout: CalendarSyncSettings.layout,
            includeCourses: includeCourses,
            includeExams: includeExams,
            includeScheduleItems: includeScheduleItems,
            includeOnlineExams: ScheduleDisplaySettings.includeOnlineExamInNextExam
        )
        guard expectedGeneration == sessionGeneration else { return }
        switch outcome {
        case .synced(_, _, _, _, let syncedAt):
            calendarLastSyncedAt = syncedAt
            calendarSyncError = nil
        case .permissionDenied:
            calendarSyncError = "未获得系统日历的完全访问权限。"
        case .failed(let message):
            calendarSyncError = message
        }
    }

    func syncRemindersIfNeeded() async {
        guard !isDemoMode, isLoggedIn, ReminderSyncSettings.enabled else { return }
        let generation = sessionGeneration
        let previous = reminderSyncTask
        let next = Task {
            await previous?.value
            await applyReminderSync(expectedGeneration: generation)
        }
        reminderSyncTask = next
        await next.value
    }

    func removeManagedReminders() async -> String? {
        let previous = reminderSyncTask
        var failure: String?
        let next = Task {
            await previous?.value
            reminderSyncing = true
            defer { reminderSyncing = false }
            failure = await ReminderSyncService.removeManagedList()
            if failure == nil {
                reminderSyncError = nil
            } else {
                reminderSyncError = failure
            }
        }
        reminderSyncTask = next
        await next.value
        return failure
    }

    private func applyReminderSync(expectedGeneration: UUID) async {
        guard !isDemoMode, isLoggedIn, expectedGeneration == sessionGeneration,
              ReminderSyncSettings.enabled else { return }
        reminderSyncing = true
        defer { reminderSyncing = false }

        let outcome = await ReminderSyncService.sync(scheduleItems: scheduleItems)
        guard expectedGeneration == sessionGeneration else { return }
        switch outcome {
        case .synced(_, _, _, _, let syncedAt):
            reminderLastSyncedAt = syncedAt
            reminderSyncError = nil
        case .permissionDenied:
            reminderSyncError = "未获得系统提醒事项的完全访问权限。"
        case .failed(let message):
            reminderSyncError = message
        }
    }

    func startupRefreshIfNeeded() async {
        guard !isDemoMode else { return }
        guard isLoggedIn else { return }
        await rescheduleNotifications()
        await syncCalendarIfNeeded()
        await syncRemindersIfNeeded()
        if isChaoxingConnected {
            Task { await self.syncChaoxing(force: false) }
        }
        guard isCampusMode else { return }

        if isGraduateMode {
            let kinds: [CacheKind] = [.timetable, .grades]
            for kind in kinds {
                guard isLoggedIn, !Task.isCancelled else { return }
                let needsTimetable = kind == .timetable && (isStale(kind) || !hasHomeTimetable)
                guard needsTimetable || (kind != .timetable && isStale(kind)) else { continue }
                guard await waitForRefreshSlot() else { return }
                if kind == .timetable {
                    if isStale(kind) || !hasHomeTimetable {
                        await refreshCurrentTimetable()
                    }
                } else if isStale(kind) {
                    if let result = try? await graduate.fetchGrades(studentID: studentID) {
                        let previous = gradeContext == "graduate" ? grades : []
                        grades = result.grades
                        gradeSummary = result.summary
                        notifyIfNewGrades(previous: previous, current: grades)
                        gradesFetchedAt = Date()
                        gradeContext = "graduate"
                        gradeStore.save(grades, at: gradesFetchedAt ?? Date(), account: studentID, context: gradeContext)
                        CookieVault.pinAndSave()
                    }
                }
            }
            await refreshElectricityIfNeeded()
            await refreshCalendarIfNeeded()
            return
        }

        await refreshElectricityIfNeeded()

        if AcademicRefreshSettings.reduced {
            let overdue = [CacheKind.timetable, .grades, .exams].filter {
                isStale($0) || ($0 == .timetable && !hasHomeTimetable)
            }
            guard let target = overdue.max(by: { overdueRatio($0) < overdueRatio($1) }) else { return }
            guard await waitForRefreshSlot() else { return }
            if isStale(target) || (target == .timetable && !hasHomeTimetable) { await refresh(target) }
            return
        }

        var attemptedGrades = false
        if isStale(.plan) {
            guard await waitForRefreshSlot() else { return }
            if isStale(.plan) && !AcademicRefreshSettings.reduced {
                await refreshPlan()
            }
        }
        for kind in [CacheKind.timetable, .grades, .exams] {
            guard isLoggedIn, !Task.isCancelled, !AcademicRefreshSettings.reduced else { return }
            let needsTimetable = kind == .timetable && (isStale(kind) || !hasHomeTimetable)
            guard needsTimetable || (kind != .timetable && isStale(kind)) else { continue }
            guard await waitForRefreshSlot() else { return }
            guard !AcademicRefreshSettings.reduced else { return }
            if isStale(kind) || (kind == .timetable && !hasHomeTimetable) {
                if kind == .grades { attemptedGrades = true }
                await refresh(kind)
            }
        }
        if !attemptedGrades { await refreshPlanAfterGradeChangeIfNeeded() }
        await refreshCalendarIfNeeded()
    }

    private func waitForRefreshSlot() async -> Bool {
        do { try await Task.sleep(for: .seconds(3)) } catch { return false }
        return isLoggedIn && !Task.isCancelled
    }

    private var pendingPlanRefreshKey: String { "academic.pendingPlanRefresh.\(studentID)" }

    private func refreshPlanAfterGradeChangeIfNeeded() async {
        guard !AcademicRefreshSettings.reduced,
              UserDefaults.standard.bool(forKey: pendingPlanRefreshKey), !planLoading,
              await waitForRefreshSlot() else { return }
        guard !AcademicRefreshSettings.reduced else { return }
        await refreshPlan()
    }

    @Published var calendarRefreshError: String?
    private var calendarRefreshing = false

    func refreshCalendarIfNeeded() async {
        guard !isDemoMode, isCampusMode, isLoggedIn, !AcademicRefreshSettings.reduced, !calendarRefreshing else { return }
        let defaults = UserDefaults.standard
        let now = Date()
        let cached = CalendarCache.load()
        let spans = (cached?.semesters ?? []).sorted { $0.start < $1.start }
        let starts = spans.compactMap { Self.parseDate($0.start) }
        let pendingKey = "academic.calendar.targetYear"
        let pendingYear = defaults.integer(forKey: pendingKey)
        let target: Int
        switch AcademicRefreshPolicy.calendarDecision(starts: starts, pendingYear: pendingYear > 0 ? pendingYear : nil, now: now) {
        case .wait:
            defaults.removeObject(forKey: pendingKey)
            return
        case .bootstrap:
            target = pendingYear
        case .update(let year):
            target = year
            defaults.set(year, forKey: pendingKey)
        }
        let attemptKey = "academic.calendar.lastAttempt"
        guard AcademicRefreshPolicy.needsDailyRefresh(defaults.object(forKey: attemptKey) as? Date, now: now) else { return }
        calendarRefreshing = true
        defer { calendarRefreshing = false }
        guard await waitForRefreshSlot(), !AcademicRefreshSettings.reduced else { return }
        defaults.set(Date(), forKey: attemptKey)
        calendarRefreshError = nil
        switch await CalendarCache.refresh() {
        case .failure(let error): calendarRefreshError = error.localizedDescription
        case .success(let info):
            if let first = info.semesters.sorted(by: { $0.start < $1.start }).first,
               let date = Self.parseDate(first.start), info.semesters.count >= 2,
               target > 0, Calendar.current.component(.year, from: date) >= target {
                defaults.removeObject(forKey: pendingKey)
            }
        }
        publishWidgetSnapshot()
    }

    /// 过期了多少（按各自有效期归一化），用来挑最该更新的那一份
    private func overdueRatio(_ kind: CacheKind) -> Double {
        guard let date = lastUpdated(kind) else { return .greatestFiniteMagnitude }
        return Date().timeIntervalSince(date) / kind.lifetime
    }

    private func lastUpdated(_ kind: CacheKind) -> Date? {
        switch kind {
        case .timetable: return homeFetchedAt
        case .plan: return planFetchedAt
        case .grades: return gradesFetchedAt
        case .exams: return examsFetchedAt
        }
    }

    var autoRefreshElectricity: Bool { ElectricityRefreshSettings.automaticEnabled }

    func scheduleBackgroundElectricityRefresh() {
        guard !isDemoMode else { return }
        backgroundElectricityScheduleError = BackgroundElectricityRefresh.schedule(
            isLoggedIn: canUseCAS && isLoggedIn, hasDorm: dorm != nil,
            checkedAt: electricityCheckedAt, hasBalance: electricityBalance != nil
        )
    }

    /// SwiftUI 后台任务到期会取消当前 Task；尝试标记先落盘，避免中断后重复请求。
    func performBackgroundElectricityRefresh() async {
        guard !isDemoMode, canUseCAS else { return }
        defer {
            CookieVault.pinAndSave()
            scheduleBackgroundElectricityRefresh()
        }
        guard isLoggedIn, dorm != nil, !electricityLoading,
              ElectricityRefreshSettings.backgroundEnabled, !Task.isCancelled,
              ElectricityRefreshPolicy.canAttempt(
                now: Date(), checkedAt: electricityCheckedAt, hasBalance: electricityBalance != nil,
                lastAttempt: ElectricityRefreshSettings.lastBackgroundAttempt,
                awaitingForeground: ElectricityRefreshSettings.awaitingForeground
              ) else { return }
        ElectricityRefreshSettings.lastBackgroundAttempt = Date()
        ElectricityRefreshSettings.awaitingForeground = true
        await refreshElectricity(source: .background)
    }

    /// 前台补查允许重试后台失败；当天已有成功记录则直接使用缓存。
    func refreshElectricityIfNeeded() async {
        guard !isDemoMode, canUseCAS else { return }
        guard isLoggedIn, dorm != nil, autoRefreshElectricity, !Task.isCancelled else { return }
        guard !ElectricityRefreshPolicy.hasRefreshedToday(
            checkedAt: electricityCheckedAt, hasBalance: electricityBalance != nil, now: Date()
        ) else {
            // 若上次在保存余额后、清理标记前中断，已有成功记录即可恢复排期。
            ElectricityRefreshSettings.awaitingForeground = false
            scheduleBackgroundElectricityRefresh()
            return
        }
        await refreshElectricity(source: .automatic)
    }

    @discardableResult
    func refreshElectricity(source: ElectricityRefreshSource = .manual) async -> Bool {
        guard !isDemoMode else { return true }
        guard canUseCAS, let dorm, isLoggedIn, !electricityLoading, source.isAllowed, !Task.isCancelled else { return false }
        if source != .manual && source != .shortcut, ElectricityRefreshPolicy.hasRefreshedToday(
            checkedAt: electricityCheckedAt, hasBalance: electricityBalance != nil, now: Date()
        ) {
            ElectricityRefreshSettings.awaitingForeground = false
            scheduleBackgroundElectricityRefresh()
            return true
        }
        electricityLoading = true
        electricityError = nil
        defer {
            electricityLoading = false
            scheduleBackgroundElectricityRefresh()
        }
        do {
            let balance = try await withCASReloginValue {
                let project = try await self.resolveElectricProject(for: dorm)
                try Task.checkCancellation()
                return try await self.pay.balance(projectID: project.id, factoryCode: project.factoryCode, dorm: dorm)
            }
            try Task.checkCancellation()
            // 查询途中关掉自动刷新、退出账号或更换宿舍，不能把旧结果写回去。
            guard isLoggedIn, self.dorm == dorm, source.isAllowed else { return false }
            electricityBalance = balance
            electricityCheckedAt = Date()
            Preferences.electricityBalance = balance
            Preferences.electricityCheckedAt = electricityCheckedAt
            recordElectricity(balance: balance)
            ElectricityRefreshSettings.awaitingForeground = false
            CookieVault.pinAndSave()
            publishWidgetSnapshot()
            return true
        } catch {
            if !Task.isCancelled {
                electricityError = contentErrorDescription(error, casOnly: isGraduateMode)
            }
            return false
        }
    }

    /// 一天只留一条，刷新多少次都只是覆盖当天这条
    private func recordElectricity(balance: String) {
        guard let value = Double(balance) else { return }
        let record = ElectricityRecord(day: ElectricityRecord.dayString(), balance: value)
        electricityHistory = ElectricityHistoryStore.upserting(record, into: electricityHistory)
        ElectricityHistoryStore.save(electricityHistory)
    }

    /// 某天的用量 = 前一天的余额 - 当天的余额（前一天没记录就是 nil）
    func electricityUsage(on record: ElectricityRecord) -> Double? {
        guard let index = electricityHistory.firstIndex(of: record), index > 0 else { return nil }
        let previous = electricityHistory[index - 1]
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        guard let first = formatter.date(from: previous.day), let last = formatter.date(from: record.day),
              Calendar.current.dateComponents([.day], from: first, to: last).day == 1 else { return nil }
        return previous.balance - record.balance
    }

    var isAmountElectricity: Bool { dorm?.isAmountBalance ?? false }
    var electricityUnit: String { dorm?.balanceUnit ?? "度" }
    var electricityBalanceLabel: String { dorm?.balanceLabel ?? "剩余电量" }

    /// 余额低于十度（或十元）就当快没电了，用橙色提醒一下
    var isLowBalance: Bool {
        guard let text = electricityBalance else { return false }
        let cleaned = text.replacingOccurrences(of: "¥", with: "").trimmingCharacters(in: .whitespaces)
        return (Double(cleaned) ?? .infinity) < 10
    }

    func saveDorm(_ selection: DormSelection) async {
        if isDemoMode { dorm = selection; return }
        ElectricityRefreshSettings.resetAttempts()
        dorm = selection
        Preferences.dorm = selection
        electricityHistory = ElectricityHistoryStore.load()
        electricityBalance = nil
        electricityCheckedAt = nil
        Preferences.electricityBalance = nil
        Preferences.electricityCheckedAt = nil
        publishWidgetSnapshot()
        await refreshElectricity()
    }

    func clearDorm() {
        if isDemoMode { dorm = nil; return }
        ElectricityRefreshSettings.resetAttempts()
        BackgroundElectricityRefresh.clearExitReminder()
        dorm = nil
        Preferences.dorm = nil
        electricityHistory = []
        electricityBalance = nil
        electricityCheckedAt = nil
        Preferences.electricityBalance = nil
        Preferences.electricityCheckedAt = nil
        electricityError = nil
        publishWidgetSnapshot()
        scheduleBackgroundElectricityRefresh()
    }

    /// 充值页地址：走缴费平台的 casLogin，用现有 CAS 票据静默登录后停在落地页。
    /// 直接开充值路由/注入 token 都会被页面的登录态校验拦成「系统维护」。
    func chargePage() async -> (url: String, hash: String?)? {
        guard !isDemoMode else { return nil }
        return (url: "https://jfpay.xatu.edu.cn/casLogin/", hash: nil)
    }

    func loadDormBuildingSections() async throws -> [DormBuildingSection] {
        if isDemoMode {
            return [
                DormBuildingSection(
                    project: PayProject(id: "demo-project", name: "电费充值", modelURL: "electric", factoryCode: "E017"),
                    area: DormOption(id: "demo-area", name: "未央校区"),
                    buildings: [DormOption(id: "demo-build", name: "9号公寓")]
                )
            ]
        }
        return try await withCASReloginValue {
            let projects = try await self.electricProjectsOrLoad()
            var sections: [DormBuildingSection] = []
            var firstError: Error?
            for project in projects {
                try Task.checkCancellation()
                do {
                    let areas = try await self.pay.schools(projectID: project.id)
                    for area in areas {
                        try Task.checkCancellation()
                        let buildings = try await self.pay.buildings(
                            projectID: project.id,
                            factoryCode: project.factoryCode,
                            areaID: area.id
                        )
                        if !buildings.isEmpty {
                            sections.append(DormBuildingSection(project: project, area: area, buildings: buildings))
                        }
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    if firstError == nil { firstError = error }
                }
            }
            if sections.isEmpty, let firstError {
                throw firstError
            }
            return sections
        }
    }

    func loadRooms(project: PayProject, areaID: String, buildID: String) async throws -> [DormOption] {
        if isDemoMode { return [DormOption(id: "demo-room", name: "320宿舍")] }
        return try await withCASReloginValue {
            try await self.pay.rooms(
                projectID: project.id,
                factoryCode: project.factoryCode,
                areaID: areaID,
                buildID: buildID
            )
        }
    }

    private func electricProjectsOrLoad() async throws -> [PayProject] {
        if !electricProjectsCache.isEmpty { return electricProjectsCache }
        let generation = sessionGeneration
        let list = try await pay.electricProjects()
        try Task.checkCancellation()
        guard generation == sessionGeneration else { throw CancellationError() }
        guard !list.isEmpty else {
            throw AppError.loginFailed("缴费平台里没找到电费项目，可能学校还没开这个入口")
        }
        electricProjectsCache = list
        return list
    }

    private func resolveElectricProject(for dorm: DormSelection) async throws -> PayProject {
        let list = try await electricProjectsOrLoad()
        if let id = dorm.projectID, !id.isEmpty {
            if let matched = list.first(where: { $0.id == id }) {
                return matched
            }
            return PayProject(
                id: id,
                name: dorm.projectName ?? "电费",
                modelURL: "electric",
                factoryCode: dorm.factoryCode ?? ""
            )
        }
        if let standard = list.first(where: { $0.factoryCode.caseInsensitiveCompare("E017") == .orderedSame }) {
            return standard
        }
        return list[0]
    }

    /// 冷启动后补一次外壳信息：学生/班级记录 ID、学期 tagId，顺便刷新学期列表
    func ensureShell() async {
        guard !isDemoMode, isCampusMode else { return }
        guard studentTableID == nil || semesters.isEmpty else { return }
        do {
            try await bootstrap()
            if selectedSemesterID.isEmpty {
                selectedSemesterID = currentSemesterID
            }
            await calibrateFromServer()
            persist()
            await syncCalendarIfNeeded()
        } catch {
            // 真正的错误留给 refresh 去提示
        }
    }

    private func bootstrap() async throws {
        let generation = sessionGeneration
        let shell = try await eams.loadShell()
        try Task.checkCancellation()
        guard generation == sessionGeneration else { throw CancellationError() }
        studentTableID = shell.studentTableID
        classTableID = shell.classTableID
        projectID = shell.projectID

        let list = await eams.fetchSemesters(tagID: shell.semesterTagID, current: shell.currentSemesterID)
        try Task.checkCancellation()
        guard generation == sessionGeneration else { throw CancellationError() }
        let resolvedList = list.isEmpty ? [Semester(id: shell.currentSemesterID, name: "当前学期")] : list
        let resolvedCurrent = resolveCurrentSemesterID(from: resolvedList, serverSemesterID: shell.currentSemesterID)
        let previousCurrent = currentSemesterID
        let wasViewingCurrentStudent = (selectedSemesterID.isEmpty || selectedSemesterID == previousCurrent) && kind == .student
        if previousCurrent != resolvedCurrent {
            currentExams = []
            currentExamsFetchedAt = nil
            if currentTable?.semesterID != resolvedCurrent { currentTable = nil }
        }
        semesters = resolvedList
        currentSemesterID = resolvedCurrent
        if selectedSemesterID.isEmpty || wasViewingCurrentStudent {
            selectedSemesterID = resolvedCurrent
        }
    }

    private func loadTable() async throws {
        if isGraduateMode {
            let generation = sessionGeneration
            let account = studentID
            let requestedSemester = selectedSemesterID.isEmpty ? nil : selectedSemesterID
            var fetched = try await graduate.fetchTimetable(studentID: account, semesterID: requestedSemester)
            try Task.checkCancellation()
            guard generation == sessionGeneration, account == studentID else { throw CancellationError() }
            let resolvedCurrent = resolveCurrentSemesterID(from: fetched.semesters, serverSemesterID: fetched.currentSemesterID)
            let previousCurrent = currentSemesterID
            let wasViewingCurrent = selectedSemesterID.isEmpty || selectedSemesterID == previousCurrent
            let finalCurrent = resolvedCurrent.isEmpty ? fetched.currentSemesterID : resolvedCurrent
            if requestedSemester == nil && !finalCurrent.isEmpty && finalCurrent != fetched.currentSemesterID {
                fetched = try await graduate.fetchTimetable(studentID: account, semesterID: finalCurrent)
                try Task.checkCancellation()
                guard generation == sessionGeneration, account == studentID else { throw CancellationError() }
            }
            if previousCurrent != finalCurrent && currentTable?.semesterID != finalCurrent {
                currentTable = nil
            }
            semesters = fetched.semesters
            if !finalCurrent.isEmpty {
                currentSemesterID = finalCurrent
            }
            if selectedSemesterID.isEmpty || wasViewingCurrent {
                selectedSemesterID = currentSemesterID
            }
            let activeID = selectedSemesterID.isEmpty ? currentSemesterID : selectedSemesterID
            if manualWeekAnchor?.semesterID != activeID,
               let activeSem = semesters.first(where: { $0.id == activeID }) {
                weekOneMonday = GraduateParser.inferGraduateSemesterMonday(
                    semesterName: activeSem.name,
                    calendarSpans: cachedCalendarSpans
                )
            }
            officialOccurrences = fetched.occurrences
            hasHiddenCoursesInSnapshot = true
            unitCount = 12
            kind = .student
            rebuildTimetable()
            fetchedAt = Date()
            CookieVault.pinAndSave()
            persist()
            return
        }
        let semester = selectedSemesterID.isEmpty ? currentSemesterID : selectedSemesterID
        let ids: String
        switch kind {
        case .student:
            guard let value = studentTableID else { throw AppError.parseFailed }
            ids = value
        case .classGroup:
            guard let value = classTableID else { throw AppError.noClassTable }
            ids = value
        }

        let generation = sessionGeneration
        let account = studentID
        let requestedKind = kind
        let parsed = try await eams.fetchTable(kind: requestedKind, ids: ids,
                                               semesterID: semester, projectID: projectID)
        try Task.checkCancellation()
        guard generation == sessionGeneration, account == studentID, requestedKind == kind,
              semester == timetableSemesterID else { throw CancellationError() }
        officialOccurrences = parsed.occurrences
        hasHiddenCoursesInSnapshot = true
        unitCount = parsed.unitCount
        rebuildTimetable()
        fetchedAt = Date()
        CookieVault.save()
        persist()
    }

    /// 刷新首页/提醒/小组件使用的「当前学期学生课表」；若当前正在浏览其他学期或班级课表，不打断浏览态。
    func refreshCurrentTimetable() async {
        guard !isDemoMode, !isStandaloneMode, isCampusMode else { return }
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        let generation = sessionGeneration
        let account = studentID
        do {
            if isGraduateMode {
                try await withRelogin {
                    var fetched = try await self.graduate.fetchTimetable(studentID: account, semesterID: nil)
                    try Task.checkCancellation()
                    guard generation == self.sessionGeneration, account == self.studentID else { throw CancellationError() }
                    let resolvedCurrent = self.resolveCurrentSemesterID(
                        from: fetched.semesters,
                        serverSemesterID: fetched.currentSemesterID
                    )
                    let finalCurrent = resolvedCurrent.isEmpty ? fetched.currentSemesterID : resolvedCurrent
                    if !finalCurrent.isEmpty && finalCurrent != fetched.currentSemesterID {
                        fetched = try await self.graduate.fetchTimetable(studentID: account, semesterID: finalCurrent)
                        try Task.checkCancellation()
                        guard generation == self.sessionGeneration, account == self.studentID else { throw CancellationError() }
                    }
                    let previousCurrent = self.currentSemesterID
                    let wasViewingCurrent = self.selectedSemesterID.isEmpty || self.selectedSemesterID == previousCurrent
                    self.semesters = fetched.semesters
                    if !finalCurrent.isEmpty {
                        self.currentSemesterID = finalCurrent
                    }
                    if self.selectedSemesterID.isEmpty || wasViewingCurrent {
                        self.selectedSemesterID = self.currentSemesterID
                        if self.manualWeekAnchor?.semesterID != self.currentSemesterID,
                           let activeSem = self.semesters.first(where: { $0.id == self.currentSemesterID }) {
                            self.weekOneMonday = GraduateParser.inferGraduateSemesterMonday(
                                semesterName: activeSem.name,
                                calendarSpans: self.cachedCalendarSpans
                            )
                        }
                        self.officialOccurrences = fetched.occurrences
                        self.hasHiddenCoursesInSnapshot = true
                        self.unitCount = 12
                        self.kind = .student
                        self.rebuildTimetable()
                        self.fetchedAt = Date()
                        self.persist()
                    } else {
                        let currentSem = self.semesters.first(where: { $0.id == self.currentSemesterID })
                        let monday = (self.manualWeekAnchor?.semesterID == self.currentSemesterID ? self.manualWeekAnchor?.monday : nil)
                            ?? currentSem.map {
                                GraduateParser.inferGraduateSemesterMonday(
                                    semesterName: $0.name,
                                    calendarSpans: self.cachedCalendarSpans
                                )
                            }
                            ?? self.weekOneMonday
                        let snapshot = TimetableSnapshot(
                            occurrences: fetched.occurrences,
                            studentID: account,
                            semesterID: self.currentSemesterID,
                            fetchedAt: Date(),
                            weekOneMonday: monday,
                            unitCount: 12,
                            semesters: self.semesters,
                            selectedSemesterID: self.currentSemesterID,
                            currentSemesterID: self.currentSemesterID,
                            kind: TableKind.student.rawValue,
                            manualWeekAnchor: self.manualWeekAnchor?.semesterID == self.currentSemesterID ? self.manualWeekAnchor : nil,
                            includesHiddenCourses: true
                        )
                        self.currentTable = snapshot
                        self.currentTableStore.save(snapshot)
                    }
                    CookieVault.pinAndSave()
                }
            } else {
                try await withRelogin {
                    if self.studentTableID == nil || self.semesters.isEmpty || self.currentSemesterID.isEmpty {
                        try await self.bootstrap()
                    }
                    if self.isCurrentSemester && self.kind == .student {
                        try await self.loadTable()
                    } else {
                        guard let ids = self.studentTableID else { throw AppError.parseFailed }
                        let targetSemester = self.currentSemesterID
                        let parsed = try await self.eams.fetchTable(
                            kind: .student,
                            ids: ids,
                            semesterID: targetSemester,
                            projectID: self.projectID
                        )
                        try Task.checkCancellation()
                        guard generation == self.sessionGeneration, account == self.studentID else { throw CancellationError() }
                        let existingAnchor = self.manualWeekAnchor?.semesterID == targetSemester
                            ? self.manualWeekAnchor
                            : (self.currentTable?.manualWeekAnchor?.semesterID == targetSemester ? self.currentTable?.manualWeekAnchor : nil)
                        let monday = existingAnchor?.monday
                            ?? self.semesters.first(where: { $0.id == targetSemester })?.startDate
                                .flatMap(Self.parseDate)
                                .flatMap(Self.mondayOfWeek)
                            ?? self.currentTable?.weekOneMonday
                            ?? self.weekOneMonday
                        let snapshot = TimetableSnapshot(
                            occurrences: parsed.occurrences,
                            studentID: account,
                            semesterID: targetSemester,
                            fetchedAt: Date(),
                            weekOneMonday: monday,
                            unitCount: parsed.unitCount,
                            semesters: self.semesters,
                            selectedSemesterID: targetSemester,
                            currentSemesterID: targetSemester,
                            kind: TableKind.student.rawValue,
                            manualWeekAnchor: existingAnchor,
                            includesHiddenCourses: true
                        )
                        self.currentTable = snapshot
                        self.currentTableStore.save(snapshot)
                        CookieVault.save()
                    }
                }
            }
            isLoggedIn = true
            publishWidgetSnapshot()
            await rescheduleNotifications()
            await syncCalendarIfNeeded()
        } catch {
            handle(error)
        }
        isLoading = false
    }

    var needsRefreshForHiddenCourses: Bool {
        isLoggedIn && !isDemoMode && isCampusMode && !hasHiddenCoursesInSnapshot
    }

    func refreshHiddenCoursesIfNeeded() async {
        guard needsRefreshForHiddenCourses, !isLoading else { return }
        await refresh()
    }

    private func persist() {
        guard !isDemoMode else { return }
        if isStandaloneMode {
            if var workspace = standaloneWorkspace {
                workspace.normalize()
                standaloneStore.save(workspace)
                standaloneWorkspace = workspace
            }
            return
        }
        guard let fetchedAt else { return }
        let snapshot = TimetableSnapshot(
            occurrences: officialOccurrences,
            studentID: studentID,
            semesterID: selectedSemesterID.isEmpty ? currentSemesterID : selectedSemesterID,
            fetchedAt: fetchedAt,
            weekOneMonday: weekOneMonday,
            unitCount: unitCount,
            semesters: semesters,
            selectedSemesterID: selectedSemesterID,
            currentSemesterID: currentSemesterID,
            kind: kind.rawValue,
            manualWeekAnchor: manualWeekAnchor,
            includesHiddenCourses: hasHiddenCoursesInSnapshot ? true : nil
        )
        store.save(snapshot)
        if isCurrentSemester && kind == .student {
            currentTable = snapshot
            currentTableStore.save(snapshot)
        }
    }

    private var timetableSemesterID: String {
        selectedSemesterID.isEmpty ? currentSemesterID : selectedSemesterID
    }

    var canEditTimetable: Bool {
        isLoggedIn && !isDemoMode && kind == .student && !studentID.isEmpty && !timetableSemesterID.isEmpty
    }

    var canUseTimetableDates: Bool {
        isCurrentSemester || manualWeekAnchor?.semesterID == timetableSemesterID
            || semesters.contains { $0.id == timetableSemesterID && $0.startDate.flatMap(Self.parseDate) != nil }
    }

    private func setTimetableAccount(_ account: String) {
        guard account != studentID else { return }
        exams = []; currentExams = []; grades = []; gradeSummary = nil
        plan = .empty; planCatalog = PlanCatalog(updatedAt: .distantPast, courses: [])
        examsFetchedAt = nil; gradesFetchedAt = nil; planFetchedAt = nil
        currentExamsFetchedAt = nil
        examContext = ""; gradeContext = ""; currentTable = nil
        electricProjectsCache = []
        studentTableID = nil; classTableID = nil
        semesters = []; currentSemesterID = ""
        examStore.clear(); gradeStore.clear(); planStore.clear(); PlanCatalogStore.clear()
        currentTableStore.clear(); currentExamStore.clear()
        studentID = account
        selectedSemesterID = currentSemesterID
        kind = .student
        weekOneMonday = Self.fallStart
        officialOccurrences = []
        hasHiddenCoursesInSnapshot = false
        manualWeekAnchor = nil
        fetchedAt = nil
        rebuildTimetable()
    }

    private func rebuildTimetable() {
        let edits: [TimetableEdit]
        if kind == .student, !studentID.isEmpty, !timetableSemesterID.isEmpty {
            edits = (try? editStore.load())?[studentID]?[timetableSemesterID] ?? []
        } else {
            edits = []
        }
        timetableEdits = edits
        applyTimetable(editedTimetable(edits))
        reloadPeerTimetables()
        reloadScheduleItems()
    }

    // MARK: - 日程与 DDL（按账号独立归档）

    var scheduleAccountKey: String {
        isStandaloneMode ? Self.standaloneAccountID : studentID
    }

    var activeOfficialExams: [ExamRecord] {
        if isDemoMode { return exams }
        if isUndergraduateMode { return currentExams }
        return []
    }

    var suggestedCourseNames: [String] {
        let source = reminderOccurrences.isEmpty ? occurrences : reminderOccurrences
        var names = Set(
            source
                .filter { !$0.isPlaceholder }
                .map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        for course in chaoxingCourses where !course.courseName.isEmpty {
            names.insert(course.courseName)
        }
        return names.sorted()
    }

    func reloadScheduleItems() {
        guard !isDemoMode else { return }
        let account = scheduleAccountKey
        guard !account.isEmpty else {
            scheduleItems = []
            clearInMemoryChaoxingState()
            return
        }
        scheduleItems = scheduleStore.items(account: account)
        reloadChaoxingState()
        publishWidgetSnapshot()
    }

    private func scheduleItemsDidChange() {
        publishWidgetSnapshot()
        Task {
            await rescheduleNotifications()
            await syncCalendarIfNeeded()
            await syncRemindersIfNeeded()
        }
    }

    func upsertScheduleItem(_ item: ScheduleItem) {
        if isDemoMode {
            var next = item
            next.updatedAt = Date()
            if let index = scheduleItems.firstIndex(where: { $0.id == next.id }) {
                scheduleItems[index] = next
            } else {
                scheduleItems.append(next)
            }
            scheduleItems = ScheduleStore.sorted(scheduleItems)
            return
        }
        let account = scheduleAccountKey
        guard !account.isEmpty else { return }
        scheduleItems = scheduleStore.upsert(item, account: account)
        scheduleItemsDidChange()
    }

    func deleteScheduleItem(id: String) {
        if isDemoMode {
            scheduleItems.removeAll { $0.id == id }
            return
        }
        let account = scheduleAccountKey
        guard !account.isEmpty else { return }
        scheduleItems = scheduleStore.delete(id: id, account: account)
        scheduleItemsDidChange()
    }

    func toggleScheduleItemCompleted(id: String) {
        let now = Date()
        if isDemoMode {
            if let index = scheduleItems.firstIndex(where: { $0.id == id }) {
                let nextState = !scheduleItems[index].isCompleted
                scheduleItems[index].isCompleted = nextState
                scheduleItems[index].completedAt = nextState ? now : nil
                scheduleItems[index].manualCompleted = nextState
                scheduleItems[index].updatedAt = now
            }
            scheduleItems = ScheduleStore.sorted(scheduleItems)
            return
        }
        let account = scheduleAccountKey
        guard !account.isEmpty else { return }
        scheduleItems = scheduleStore.toggleCompleted(id: id, account: account, at: now)
        scheduleItemsDidChange()
    }

    /// 供 Apple Watch 等外部同步入口调用的幂等完成状态更新。
    func setScheduleItemCompleted(id: String, isCompleted: Bool, accountID: String? = nil, at timestamp: Date = Date()) {
        guard !isDemoMode else { return }
        let account = scheduleAccountKey
        guard !account.isEmpty else { return }
        if let accountID, !accountID.isEmpty, accountID != account, accountID != studentID {
            return
        }
        let source = scheduleItems.isEmpty ? scheduleStore.items(account: account) : scheduleItems
        guard var item = source.first(where: { $0.id == id }),
              item.kind.supportsCompletion,
              item.updatedAt <= timestamp,
              item.isCompleted != isCompleted else {
            return
        }
        item.isCompleted = isCompleted
        item.completedAt = isCompleted ? timestamp : nil
        item.manualCompleted = isCompleted
        item.updatedAt = timestamp
        scheduleItems = scheduleStore.upsert(item, account: account)
        scheduleItemsDidChange()
    }

    func postponeScheduleItemDeadline(id: String, byDays days: Int = 1) {
        guard let existing = scheduleItems.first(where: { $0.id == id }) else { return }
        let base = existing.resolvedDeadline ?? Date()
        guard let nextDeadline = ExamRecord.campusCalendar.date(byAdding: .day, value: days, to: base) else { return }
        var updated = existing
        updated.deadline = nextDeadline
        updated.manualDeadline = true
        upsertScheduleItem(updated)
    }

    // MARK: - 学习通（超星）同步

    /// 仅取当前学期课表里的课程名（不混入学习通历史课程），供智能筛选活跃课程。
    var currentSemesterTimetableCourseNames: [String] {
        let source = reminderOccurrences.isEmpty ? occurrences : reminderOccurrences
        var seen = Set<String>()
        return source
            .filter { !$0.isPlaceholder }
            .map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    func clearInMemoryChaoxingState() {
        isChaoxingConnected = false
        chaoxingAccountHint = nil
        chaoxingCourses = []
        chaoxingSyncedAt = nil
        chaoxingSyncing = false
        chaoxingSyncProgress = nil
        chaoxingError = nil
        chaoxingWarnings = []
        chaoxingAuthExpired = false
        chaoxingTrackedCourseIDs = []
        chaoxingExcludedCourseIDs = []
        chaoxingActiveTaskCourseIDs = []
    }

    func reloadChaoxingState() {
        guard !isDemoMode else { return }
        let account = scheduleAccountKey
        guard !account.isEmpty else {
            clearInMemoryChaoxingState()
            return
        }
        let cookie = Keychain.loadChaoxingCookie(account: account)
        let snapshot = chaoxingStore.snapshot(account: account)
        isChaoxingConnected = !(cookie ?? "").isEmpty
        chaoxingAccountHint = snapshot.accountHint
        chaoxingCourses = snapshot.courses
        chaoxingSyncedAt = snapshot.syncedAt
        chaoxingWarnings = snapshot.warnings
        chaoxingTrackedCourseIDs = Set(snapshot.trackedCourseIDs)
        chaoxingExcludedCourseIDs = Set(snapshot.excludedCourseIDs)
        chaoxingActiveTaskCourseIDs = Set(snapshot.activeTaskCourseIDs)
        chaoxingError = nil
        chaoxingAuthExpired = false
        repairTruncatedChaoxingCourseNames(account: account)
    }

    private func repairTruncatedChaoxingCourseNames(account: String) {
        let repaired = ChaoxingSyncEngine.repairTruncatedCourseNames(
            in: scheduleItems,
            courses: chaoxingCourses,
            fallbackCourseNames: currentSemesterTimetableCourseNames
        )
        if repaired.changed {
            scheduleItems = scheduleStore.replaceItems(repaired.items, account: account)
        }
    }

    func chaoxingCookieHeaderForWebView() -> String? {
        guard !isDemoMode else { return nil }
        let account = scheduleAccountKey
        guard !account.isEmpty else { return nil }
        return Keychain.loadChaoxingCookie(account: account)
    }

    func completeChaoxingLogin(cookieHeader: String, uidHint: String?) async {
        guard !isDemoMode else { return }
        let account = scheduleAccountKey
        guard !account.isEmpty else { return }
        do {
            try Keychain.saveChaoxingCookie(cookieHeader, account: account)
        } catch {
            chaoxingError = "保存学习通登录凭证失败：\(error.localizedDescription)"
            return
        }

        isChaoxingConnected = true
        chaoxingAuthExpired = false
        chaoxingError = nil
        if let uidHint, !uidHint.isEmpty {
            chaoxingAccountHint = uidHint
            var snapshot = chaoxingStore.snapshot(account: account)
            snapshot.accountHint = uidHint
            chaoxingStore.save(snapshot, account: account)
        }
        await syncChaoxing(force: true)
    }

    func syncChaoxing(force: Bool = false, includeAllActive: Bool = false) async {
        guard !isDemoMode, !chaoxingSyncing else { return }
        let account = scheduleAccountKey
        guard !account.isEmpty else { return }
        guard let cookieHeader = Keychain.loadChaoxingCookie(account: account), !cookieHeader.isEmpty else {
            isChaoxingConnected = false
            return
        }

        if !force, !includeAllActive, !ChaoxingSyncEngine.shouldAutoSync(lastSyncedAt: chaoxingSyncedAt) {
            return
        }

        chaoxingSyncing = true
        chaoxingSyncProgress = "正在连接学习通…"
        chaoxingError = nil
        defer {
            chaoxingSyncing = false
            chaoxingSyncProgress = nil
        }

        do {
            let timetableNames = currentSemesterTimetableCourseNames
            let result = try await ChaoxingSyncEngine.syncAll(
                cookieHeader: cookieHeader,
                previousCourses: chaoxingCourses,
                timetableCourseNames: timetableNames,
                trackedCourseIDs: chaoxingTrackedCourseIDs,
                excludedCourseIDs: chaoxingExcludedCourseIDs,
                includeAllActive: includeAllActive
            ) { [weak self] message in
                Task { @MainActor [weak self] in
                    self?.chaoxingSyncProgress = message
                }
            }

            if includeAllActive {
                let baseReasons = ChaoxingSyncEngine.classifyCourses(
                    result.courses.map {
                        ChaoxingCourseInfo(
                            courseID: $0.courseID,
                            clazzID: $0.clazzID,
                            personID: $0.personID,
                            clazzName: $0.clazzName,
                            courseName: $0.courseName,
                            isRetired: $0.isRetired
                        )
                    },
                    activeTaskCourseIDs: result.activeTaskCourseIDs,
                    timetableCourseNames: timetableNames,
                    trackedCourseIDs: chaoxingTrackedCourseIDs,
                    excludedCourseIDs: chaoxingExcludedCourseIDs,
                    includeAllActive: false
                )
                for course in result.courses where course.pendingTaskPoints > 0 {
                    if baseReasons[course.id]?.shouldFetch == false && !chaoxingExcludedCourseIDs.contains(course.id) {
                        chaoxingTrackedCourseIDs.insert(course.id)
                    }
                }
            }

            let merged = ChaoxingSyncEngine.merge(
                existingItems: scheduleItems,
                homework: result.homework,
                exams: result.exams,
                courses: result.courses,
                measuredAt: result.measuredAt,
                tasksSucceeded: true,
                coursesSucceeded: true,
                syncedCourseIDs: result.fetchedCourseIDs,
                activities: result.activities,
                activitiesSucceeded: true,
                fallbackCourseNames: timetableNames
            )
            scheduleItems = scheduleStore.replaceItems(merged, account: account)
            chaoxingCourses = result.courses
            chaoxingSyncedAt = result.measuredAt
            chaoxingWarnings = result.warnings
            chaoxingActiveTaskCourseIDs = result.activeTaskCourseIDs
            chaoxingAuthExpired = false
            chaoxingError = nil

            saveChaoxingSnapshot(account: account)
            scheduleItemsDidChange()
        } catch ChaoxingError.authExpired {
            Keychain.deleteChaoxingCookie(account: account)
            isChaoxingConnected = false
            chaoxingAuthExpired = true
            chaoxingError = ChaoxingError.authExpired.localizedDescription
        } catch {
            chaoxingError = error.localizedDescription
        }
    }

    /// 轻量级仅刷新作业与考试（2 个接口，不读取课程首页任务点），供"恢复学习通同步时间"等需要刷新远端剩余时间时调用。
    func syncChaoxingTasksOnly() async {
        guard !isDemoMode, !chaoxingSyncing else { return }
        let account = scheduleAccountKey
        guard !account.isEmpty else { return }
        guard let cookieHeader = Keychain.loadChaoxingCookie(account: account), !cookieHeader.isEmpty else {
            isChaoxingConnected = false
            return
        }

        chaoxingSyncing = true
        chaoxingSyncProgress = "正在刷新作业与考试时间…"
        chaoxingError = nil
        defer {
            chaoxingSyncing = false
            chaoxingSyncProgress = nil
        }

        do {
            let client = ChaoxingClient(cookieHeader: cookieHeader)
            let homework = try await client.fetchHomework()
            let exams = try await client.fetchExams()
            let measuredAt = Date()
            let activeIDs = ChaoxingSyncEngine.activeTaskCourseIDs(from: homework + exams)

            let merged = ChaoxingSyncEngine.merge(
                existingItems: scheduleItems,
                homework: homework,
                exams: exams,
                courses: chaoxingCourses,
                measuredAt: measuredAt,
                tasksSucceeded: true,
                coursesSucceeded: false,
                activitiesSucceeded: false,
                fallbackCourseNames: currentSemesterTimetableCourseNames
            )
            scheduleItems = scheduleStore.replaceItems(merged, account: account)
            chaoxingActiveTaskCourseIDs = activeIDs
            chaoxingAuthExpired = false
            chaoxingError = nil

            saveChaoxingSnapshot(account: account)
            scheduleItemsDidChange()
        } catch ChaoxingError.authExpired {
            Keychain.deleteChaoxingCookie(account: account)
            isChaoxingConnected = false
            chaoxingAuthExpired = true
            chaoxingError = ChaoxingError.authExpired.localizedDescription
        } catch {
            chaoxingError = error.localizedDescription
        }
    }

    func chaoxingCourseSyncReasons() -> [String: ChaoxingCourseSyncReason] {
        let infos = chaoxingCourses.map {
            ChaoxingCourseInfo(
                courseID: $0.courseID,
                clazzID: $0.clazzID,
                personID: $0.personID,
                clazzName: $0.clazzName,
                courseName: $0.courseName,
                isRetired: $0.isRetired
            )
        }
        return ChaoxingSyncEngine.classifyCourses(
            infos,
            activeTaskCourseIDs: chaoxingActiveTaskCourseIDs,
            timetableCourseNames: currentSemesterTimetableCourseNames,
            trackedCourseIDs: chaoxingTrackedCourseIDs,
            excludedCourseIDs: chaoxingExcludedCourseIDs
        )
    }

    func setChaoxingCourseSyncEnabled(_ courseKey: String, enabled: Bool) async {
        guard !isDemoMode else { return }
        let account = scheduleAccountKey
        guard !account.isEmpty else { return }

        if enabled {
            chaoxingExcludedCourseIDs.remove(courseKey)
            chaoxingTrackedCourseIDs.insert(courseKey)
        } else {
            chaoxingTrackedCourseIDs.remove(courseKey)
            chaoxingExcludedCourseIDs.insert(courseKey)

            let targetExtID = "course:\(courseKey)"
            let filtered = scheduleItems.filter { $0.externalID != targetExtID }
            if filtered.count != scheduleItems.count {
                scheduleItems = scheduleStore.replaceItems(filtered, account: account)
            }
            if let index = chaoxingCourses.firstIndex(where: { $0.id == courseKey }) {
                chaoxingCourses[index].pendingTaskPoints = 0
                chaoxingCourses[index].leaves = []
            }
            saveChaoxingSnapshot(account: account)
            scheduleItemsDidChange()
            return
        }

        saveChaoxingSnapshot(account: account)

        guard let courseIndex = chaoxingCourses.firstIndex(where: { $0.id == courseKey }),
              let cookieHeader = Keychain.loadChaoxingCookie(account: account), !cookieHeader.isEmpty else {
            return
        }
        let target = chaoxingCourses[courseIndex]
        do {
            let client = ChaoxingClient(cookieHeader: cookieHeader)
            let points = try await client.fetchPendingTaskPoints(
                courseID: target.courseID,
                clazzID: target.clazzID,
                personID: target.personID
            )
            let fid = ChaoxingCookieHelper.cookieValue(named: "fid", in: cookieHeader) ?? "0"
            let uid = ChaoxingCookieHelper.cookieValue(named: "_uid", in: cookieHeader)
            let courseActivities = (try? await client.fetchCourseActivities(
                courseID: target.courseID,
                clazzID: target.clazzID,
                personID: target.personID,
                courseName: target.courseName,
                fid: fid,
                uid: uid
            )) ?? []

            let now = Date()
            var updated = target
            updated.pendingTaskPoints = points.pendingTotal
            updated.leaves = points.leaves
            updated.lastCheckedAt = now
            if let currentIdx = chaoxingCourses.firstIndex(where: { $0.id == courseKey }) {
                chaoxingCourses[currentIdx] = updated
            }

            let merged = ChaoxingSyncEngine.merge(
                existingItems: scheduleItems,
                homework: [],
                exams: [],
                courses: [updated],
                measuredAt: now,
                tasksSucceeded: false,
                coursesSucceeded: true,
                syncedCourseIDs: [updated.id],
                activities: courseActivities,
                activitiesSucceeded: true,
                fallbackCourseNames: currentSemesterTimetableCourseNames
            )
            let targetExtID = "course:\(updated.id)"
            let activityExtIDs = Set(courseActivities.map { "\($0.kind.externalIDPrefix):\($0.activeID)" })
            let updatedItems = merged.filter {
                $0.externalID == targetExtID || ($0.externalID.map { activityExtIDs.contains($0) } ?? false)
            }
            var combined = scheduleItems.filter { item in
                guard let extID = item.externalID else { return true }
                return extID != targetExtID && !activityExtIDs.contains(extID)
            }
            combined.append(contentsOf: updatedItems)
            scheduleItems = scheduleStore.replaceItems(ScheduleStore.sorted(combined), account: account)
            saveChaoxingSnapshot(account: account)
            scheduleItemsDidChange()
        } catch ChaoxingError.authExpired {
            Keychain.deleteChaoxingCookie(account: account)
            isChaoxingConnected = false
            chaoxingAuthExpired = true
            chaoxingError = ChaoxingError.authExpired.localizedDescription
        } catch {
            chaoxingError = error.localizedDescription
        }
    }

    func resetChaoxingCourseSelection() async {
        guard !isDemoMode else { return }
        let account = scheduleAccountKey
        guard !account.isEmpty else { return }
        chaoxingTrackedCourseIDs = []
        chaoxingExcludedCourseIDs = []
        saveChaoxingSnapshot(account: account)
        await syncChaoxing(force: true)
    }

    private func saveChaoxingSnapshot(account: String) {
        let snapshot = ChaoxingAccountSnapshot(
            syncedAt: chaoxingSyncedAt,
            courses: chaoxingCourses,
            warnings: chaoxingWarnings,
            accountHint: chaoxingAccountHint,
            trackedCourseIDs: chaoxingTrackedCourseIDs.sorted(),
            excludedCourseIDs: chaoxingExcludedCourseIDs.sorted(),
            activeTaskCourseIDs: chaoxingActiveTaskCourseIDs.sorted()
        )
        chaoxingStore.save(snapshot, account: account)
    }

    func disconnectChaoxing(removeSyncedItems: Bool) {
        let account = scheduleAccountKey
        if !isDemoMode && !account.isEmpty {
            Keychain.deleteChaoxingCookie(account: account)
            chaoxingStore.clear(account: account)
            if removeSyncedItems {
                let remaining = scheduleItems.filter { $0.source != .chaoxing }
                scheduleItems = scheduleStore.replaceItems(remaining, account: account)
            }
        } else if removeSyncedItems {
            scheduleItems.removeAll { $0.source == .chaoxing }
        }
        clearInMemoryChaoxingState()
        if removeSyncedItems {
            scheduleItemsDidChange()
        }
    }

    // MARK: - 多人课表（按账号与学期独立归档）

    var activeTimetableSemesterID: String { timetableSemesterID }

    var selfShareMemberID: String {
        PeerShareIdentity.memberID(for: studentID)
    }

    var selfShareNickname: String {
        PeerShareIdentity.nickname(for: studentID)
    }

    func saveSelfShareNickname(_ nickname: String) {
        PeerShareIdentity.saveNickname(nickname, for: studentID)
    }

    /// 导出二维码时优先使用个人课表（已应用本地调课/加课/删课）
    var shareableSelfOccurrences: [CourseOccurrence] {
        if kind == .student { return occurrences }
        if isCurrentSemester && currentTable != nil { return reminderOccurrences }
        return occurrences
    }

    func reloadPeerTimetables() {
        guard !isDemoMode else {
            normalizeSelectedParticipants()
            return
        }
        peerTimetables = peerStore.peers(account: studentID, semesterID: timetableSemesterID)
        normalizeSelectedParticipants()
    }

    func isParticipantSelected(_ id: String) -> Bool {
        selectedParticipantIDs.contains(id)
    }

    func toggleParticipant(_ id: String) {
        if let index = selectedParticipantIDs.firstIndex(of: id) {
            guard selectedParticipantIDs.count > 1 else { return }
            selectedParticipantIDs.remove(at: index)
        } else {
            selectedParticipantIDs.append(id)
            normalizeSelectedParticipants()
        }
    }

    func selectPeerInCurrentSemester(_ peerID: String, includeSelf: Bool = true) {
        guard peerTimetables.contains(where: { $0.id == peerID }) else { return }
        var next: [String] = []
        if includeSelf {
            next.append(TimetableMemberID.selfID)
        }
        next.append(peerID)
        selectedParticipantIDs = next
        normalizeSelectedParticipants()
    }

    var shareSchoolName: String? {
        if isStandaloneMode {
            let trimmed = (standaloneSchoolName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return "西安工业大学"
    }

    func existingPeer(id: String, semesterID: String) -> PeerTimetable? {
        if isDemoMode {
            return peerTimetables.first { $0.id == id && $0.semesterID == semesterID }
        }
        return peerStore.peers(account: studentID, semesterID: semesterID).first { $0.id == id }
    }

    func suggestedPeerColorIndex(for semesterID: String) -> Int {
        let existing = isDemoMode
            ? peerTimetables.filter { $0.semesterID == semesterID }
            : peerStore.peers(account: studentID, semesterID: semesterID)
        let used = Set(existing.map(\.colorIndex))
        return PeerPalette.suggestedColorIndex(excluding: used)
    }

    func savePeerTimetable(_ peer: PeerTimetable, replacingPeerID: String? = nil) {
        let shouldReplaceOldID = replacingPeerID != nil && replacingPeerID != peer.id
        if isDemoMode {
            if let oldID = replacingPeerID, shouldReplaceOldID {
                peerTimetables.removeAll { $0.id == oldID && $0.semesterID == peer.semesterID }
            }
            if let index = peerTimetables.firstIndex(where: { $0.id == peer.id && $0.semesterID == peer.semesterID }) {
                peerTimetables[index] = peer
            } else {
                peerTimetables.append(peer)
            }
        } else {
            if let oldID = replacingPeerID, shouldReplaceOldID {
                _ = peerStore.delete(peerID: oldID, account: studentID, semesterID: peer.semesterID)
            }
            let updated = peerStore.upsert(peer, account: studentID)
            if peer.semesterID == timetableSemesterID {
                peerTimetables = updated
            }
        }
        if peer.semesterID == timetableSemesterID {
            if let oldID = replacingPeerID, shouldReplaceOldID {
                selectedParticipantIDs.removeAll { $0 == oldID }
            }
            if !selectedParticipantIDs.contains(peer.id) {
                selectedParticipantIDs.append(peer.id)
            }
            normalizeSelectedParticipants()
        }
    }

    func updatePeerMetadata(
        id: String,
        nickname: String,
        colorIndex: Int,
        schoolName: String? = nil,
        weekOffset: Int? = nil
    ) {
        guard var target = peerTimetables.first(where: { $0.id == id }) else { return }
        target.nickname = nickname
        target.colorIndex = colorIndex
        if let schoolName {
            let trimmed = schoolName.trimmingCharacters(in: .whitespacesAndNewlines)
            target.schoolName = trimmed.isEmpty ? nil : trimmed
        }
        if let weekOffset {
            target.weekOffset = weekOffset == 0 ? nil : min(max(weekOffset, -6), 6)
        }
        persistUpdatedPeer(target)
    }

    @discardableResult
    func createManualPeer(
        nickname: String,
        schoolName: String,
        colorIndex: Int,
        weekOffset: Int
    ) -> PeerTimetable {
        let cleanName = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSchool = schoolName.trimmingCharacters(in: .whitespacesAndNewlines)
        let clampedOffset = min(max(weekOffset, -6), 6)
        let peer = PeerTimetable(
            id: "manual-" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(8)).lowercased(),
            nickname: cleanName.isEmpty ? "外校好友" : cleanName,
            semesterID: timetableSemesterID,
            semesterName: semesterName,
            mode: .full,
            colorIndex: colorIndex,
            importedAt: Date(),
            occurrences: [],
            isManual: true,
            schoolName: cleanSchool.isEmpty ? nil : cleanSchool,
            weekOffset: clampedOffset == 0 ? nil : clampedOffset
        )
        savePeerTimetable(peer)
        return peer
    }

    func addManualPeerCourse(
        peerID: String,
        name: String,
        teacher: String,
        room: String,
        day: Int,
        startPeriod: Int,
        endPeriod: Int,
        weeks: [Int]
    ) {
        guard var target = peerTimetables.first(where: { $0.id == peerID }) else { return }
        target.addManualCourse(
            name: name,
            teacher: teacher,
            room: room,
            day: day,
            startPeriod: startPeriod,
            endPeriod: endPeriod,
            weeks: weeks
        )
        persistUpdatedPeer(target)
    }

    func updateManualPeerCourse(
        peerID: String,
        replacingOccurrenceIDs oldIDs: [String],
        name: String,
        teacher: String,
        room: String,
        day: Int,
        startPeriod: Int,
        endPeriod: Int,
        weeks: [Int]
    ) {
        guard var target = peerTimetables.first(where: { $0.id == peerID }) else { return }
        target.updateManualCourse(
            replacingOccurrenceIDs: oldIDs,
            name: name,
            teacher: teacher,
            room: room,
            day: day,
            startPeriod: startPeriod,
            endPeriod: endPeriod,
            weeks: weeks
        )
        persistUpdatedPeer(target)
    }

    func removeManualPeerCourse(peerID: String, occurrenceIDs: [String]) {
        guard var target = peerTimetables.first(where: { $0.id == peerID }) else { return }
        target.removeManualCourse(occurrenceIDs: occurrenceIDs)
        persistUpdatedPeer(target)
    }

    private func persistUpdatedPeer(_ peer: PeerTimetable) {
        if isDemoMode {
            if let index = peerTimetables.firstIndex(where: { $0.id == peer.id }) {
                peerTimetables[index] = peer
            }
        } else {
            peerTimetables = peerStore.upsert(peer, account: studentID)
        }
    }

    func deletePeerTimetable(id: String) {
        if isDemoMode {
            peerTimetables.removeAll { $0.id == id }
        } else {
            peerTimetables = peerStore.delete(peerID: id, account: studentID, semesterID: timetableSemesterID)
        }
        selectedParticipantIDs.removeAll { $0 == id }
        normalizeSelectedParticipants()
    }

    private func normalizeSelectedParticipants() {
        let validPeerIDs = Set(peerTimetables.map(\.id))
        let filtered = selectedParticipantIDs.filter { id in
            id == TimetableMemberID.selfID || validPeerIDs.contains(id)
        }
        if filtered.isEmpty {
            selectedParticipantIDs = [TimetableMemberID.selfID]
            return
        }
        let selectedSet = Set(filtered)
        var ordered: [String] = []
        if selectedSet.contains(TimetableMemberID.selfID) {
            ordered.append(TimetableMemberID.selfID)
        }
        for peer in peerTimetables where selectedSet.contains(peer.id) {
            ordered.append(peer.id)
        }
        selectedParticipantIDs = ordered.isEmpty ? [TimetableMemberID.selfID] : ordered
    }

    func editedTimetable(_ edits: [TimetableEdit]) -> EditedTimetable {
        EditedTimetable(base: officialOccurrences, edits: edits, monday: semesterStartMonday, unitCount: unitCount)
    }

    private func applyTimetable(_ result: EditedTimetable) {
        occurrences = result.occurrences
        pendingTimetableEdits = result.pending
    }

    func saveTimetableEdits(_ edits: [TimetableEdit]) throws {
        guard canEditTimetable else { throw TimetableEditError.unavailable }
        var accounts = try editStore.load()
        accounts[studentID, default: [:]][timetableSemesterID] = edits
        try editStore.save(accounts)
        timetableEdits = edits
        applyTimetable(editedTimetable(edits))
        persist()
        publishWidgetSnapshot()
        if isCurrentSemester {
            Task {
                await rescheduleNotifications()
                await syncCalendarIfNeeded()
            }
        }
    }

    private func handle(_ error: Error) {
        if let appError = error as? AppError {
            if case .needCaptcha = appError {
                // 这种错不该在界面上干挂着，直接开网页
                errorMessage = nil
                showsWebLogin = true
                return
            }
            errorMessage = contentErrorDescription(appError)
        } else {
            errorMessage = contentErrorDescription(error)
        }
    }
}
