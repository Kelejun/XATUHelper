import SwiftUI

/// 宽屏侧边栏与窄屏校园页共用的目的地。
enum CampusPage: String, Identifiable, Hashable {
    case home, schedule, timetable, exam, grade, plan, info, electricity, calendar, netfee, checkin, leave, ehall, jwgl, yjsy, xgyj, library, notices, freeClassroom, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "首页"
        case .schedule: return "日程"
        case .timetable: return "课程表"
        case .exam: return "考试安排"
        case .grade: return "成绩"
        case .plan: return "学业完成情况"
        case .info: return "校园服务"
        case .electricity: return "电费"
        case .calendar: return "校历"
        case .netfee: return "校园网充值"
        case .checkin: return "签到"
        case .leave: return "请销假"
        case .ehall: return "一网通办"
        case .jwgl: return "教务系统"
        case .yjsy: return "研究生系统"
        case .xgyj: return "西工印迹"
        case .library: return "图书馆"
        case .notices: return "通知公告"
        case .freeClassroom: return "空教室"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .home: return "square.grid.2x2"
        case .schedule: return "calendar.day.timeline.left"
        case .timetable: return "calendar"
        case .exam: return "calendar.badge.clock"
        case .grade: return "chart.bar.xaxis"
        case .plan: return "graduationcap"
        case .info: return "building.columns"
        case .electricity: return "bolt"
        case .calendar: return "calendar.badge.checkmark"
        case .netfee: return "wifi"
        case .checkin: return "checkmark.seal"
        case .leave: return "doc.text"
        case .ehall: return "square.grid.2x2"
        case .jwgl: return "graduationcap"
        case .yjsy: return "graduationcap"
        case .xgyj: return "rosette"
        case .library: return "books.vertical"
        case .notices: return "newspaper"
        case .freeClassroom: return "door.left.hand.open"
        case .settings: return "gearshape"
        }
    }

    var webURL: String? {
        switch self {
        case .netfee: return "https://self.xatu.edu.cn/Self/sso/packageChange"
        case .checkin: return "https://ehall.xatu.edu.cn/xsfw/sys/swmqdzsapp/*default/index.do#/jrqd"
        case .leave: return "https://ehall.xatu.edu.cn/xsfw/sys/swmxsqjapp/*default/index.do?wxType=1"
        case .ehall: return "https://ywtb.xatu.edu.cn/"
        case .jwgl: return "http://jwgl2018.xatu.edu.cn/"
        case .yjsy: return "http://yjsy.xatu.edu.cn/pyxx/"
        default: return nil
        }
    }

}

private struct CampusSidebarToggleKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

private struct CampusNavigationKey: EnvironmentKey {
    static let defaultValue: ((CampusPage) -> Void)? = nil
}

extension EnvironmentValues {
    var campusSidebarToggle: (() -> Void)? {
        get { self[CampusSidebarToggleKey.self] }
        set { self[CampusSidebarToggleKey.self] = newValue }
    }

    /// 主导航路由，宽窄窗口之间共享目的地。
    var campusNavigation: ((CampusPage) -> Void)? {
        get { self[CampusNavigationKey.self] }
        set { self[CampusNavigationKey.self] = newValue }
    }
}

private struct CampusSidebarToolbar: ViewModifier {
    @Environment(\.campusSidebarToggle) private var toggle
    var enabled: Bool

    func body(content: Content) -> some View {
        content.toolbar {
            if enabled, let toggle {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: toggle) {
                        Image(systemName: "sidebar.left")
                    }
                    .accessibilityLabel("显示或隐藏侧边栏")
                }
            }
        }
    }
}

extension View {
    func campusSidebarToolbar(enabled: Bool = true) -> some View {
        modifier(CampusSidebarToolbar(enabled: enabled))
    }
}

struct MainTabView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selection: Tab = .home
    @State private var previousTabIndex: Int?
    @State private var timetableWeek: Int?
    @State private var showsSettings = false
    @State private var standaloneExamRequest = false
    @State private var sidebarSelection: CampusPage? = .home
    @State private var preferredCompactColumn: NavigationSplitViewColumn = .detail
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @AppStorage(TimetableScheduleHubView.segmentStorageKey) private var timetableHubSegmentRaw: String = TimetableScheduleHubView.Segment.timetable.rawValue

    enum Tab: Hashable {
        case home, timetable, info, settings

        var index: Int {
            switch self {
            case .home: return 0
            case .timetable: return 1
            case .info, .settings: return 2
            }
        }
    }

    private var usesWorkspace: Bool {
        UIDevice.current.userInterfaceIdiom == .pad || horizontalSizeClass == .regular
    }

    private var tabSelection: Binding<Tab> {
        Binding(
            get: { selection },
            set: { newValue in
                guard newValue != selection else { return }
                previousTabIndex = selection.index
                selection = newValue
            }
        )
    }

    var body: some View {
        Group {
            if usesWorkspace {
                workspace
                    .environment(\.campusNavigation, { sidebarSelection = $0 })
                    .environment(\.campusSidebarToggle, toggleSidebar)
            } else {
                tabs
            }
        }
        .onOpenURL { url in
            guard url.scheme == "xatuhelper" else { return }
            showsSettings = false
            switch url.host {
            case "timetable":
                timetableWeek = nil
                timetableHubSegmentRaw = TimetableScheduleHubView.Segment.timetable.rawValue
                sidebarSelection = .timetable
                selection = .timetable
            case "schedule":
                let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
                if components?.queryItems?.first(where: { $0.name == "mode" })?.value == "deadlines" {
                    UserDefaults.standard.set("deadlines", forKey: "scheduleHubDisplayMode")
                } else {
                    UserDefaults.standard.set("day", forKey: "scheduleHubDisplayMode")
                }
                navigateToPage(.schedule)
            case "exam":
                navigateToPage(.exam)
            default:
                break
            }
        }
        .onChange(of: sidebarSelection) { _, page in
            guard let page else { return }
            preferredCompactColumn = .detail
            switch page {
            case .home:
                selection = .home
            case .schedule:
                selection = .timetable
            case .timetable:
                selection = .timetable
            case .settings:
                selection = app.isStandaloneMode ? .settings : .info
            default:
                selection = app.isStandaloneMode ? .home : .info
            }
        }
        .onChange(of: selection) { oldTab, tab in
            previousTabIndex = oldTab.index
            guard !usesWorkspace else { return }
            switch tab {
            case .home: sidebarSelection = .home
            case .timetable: sidebarSelection = .timetable
            case .settings: sidebarSelection = .settings
            case .info:
                if sidebarSelection == .home || sidebarSelection == .timetable {
                    sidebarSelection = .info
                }
            }
        }
        .onChange(of: app.appMode) { _, _ in
            selection = .home
            sidebarSelection = .home
            timetableWeek = nil
            showsSettings = false
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await handlePendingRefresh()
            await app.startupRefreshIfNeeded()
            app.publishWidgetSnapshot()
        }
        .onReceive(NotificationCenter.default.publisher(for: RefreshRequest.notification)) { _ in
            Task { await handlePendingRefresh() }
        }
        .onChange(of: app.pendingCampusPage, initial: true) { _, target in
            guard let target else { return }
            app.pendingCampusPage = nil
            showsSettings = false
            let resolved: CampusPage
            if app.isStandaloneMode {
                switch target {
                case .home, .schedule, .timetable, .exam, .settings:
                    resolved = target
                default:
                    resolved = .home
                }
            } else if app.isGraduateMode {
                switch target {
                case .home, .schedule, .timetable, .exam, .grade, .calendar, .electricity, .netfee, .leave, .library, .notices, .ehall, .yjsy, .settings:
                    resolved = target
                default:
                    resolved = .home
                }
            } else {
                resolved = target
            }
            if requiresGraduateCASBind(resolved) {
                app.requestGraduateCASBind {
                    navigateToPage(resolved)
                }
                return
            }
            navigateToPage(resolved)
        }
    }

    private func requiresGraduateCASBind(_ page: CampusPage) -> Bool {
        app.isGraduateMode && !app.isGraduateCASBound && (
            page == .electricity || page == .netfee || page == .leave || page == .library || page == .ehall
        )
    }

    private func navigateToPage(_ resolved: CampusPage) {
        if resolved == .timetable {
            timetableWeek = nil
            timetableHubSegmentRaw = TimetableScheduleHubView.Segment.timetable.rawValue
        } else if resolved == .schedule {
            timetableHubSegmentRaw = TimetableScheduleHubView.Segment.schedule.rawValue
        }
        sidebarSelection = resolved
        switch resolved {
        case .home:
            selection = .home
        case .timetable, .schedule:
            selection = .timetable
        case .exam:
            if app.isStandaloneMode && !usesWorkspace {
                selection = .home
                standaloneExamRequest = true
            } else {
                selection = .info
            }
        case .settings:
            selection = app.isStandaloneMode ? .settings : .info
        default:
            selection = app.isStandaloneMode ? .home : .info
        }
    }

    private var sidebarSelectionBinding: Binding<CampusPage?> {
        Binding(
            get: { sidebarSelection },
            set: { next in
                guard let next else {
                    sidebarSelection = nil
                    return
                }
                if requiresGraduateCASBind(next) {
                    app.requestGraduateCASBind {
                        navigateToPage(next)
                    }
                } else {
                    sidebarSelection = next
                }
            }
        )
    }

    private var workspace: some View {
        // 系统负责在分屏和窄窗口中折叠侧边栏，保留当前目的地和返回路径。
        NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: $preferredCompactColumn) {
            List(selection: sidebarSelectionBinding) {
                Section("日常") {
                    sidebarLink(.home)
                    sidebarLink(.schedule)
                    sidebarLink(.timetable)
                    if app.isStandaloneMode {
                        sidebarLink(.exam)
                    }
                }
                if !app.isStandaloneMode {
                    if app.isGraduateMode {
                        Section("教务") {
                            sidebarLink(.exam)
                            sidebarLink(.grade)
                            sidebarLink(.calendar)
                        }
                        Section("生活") {
                            sidebarLink(.electricity)
                            sidebarLink(.netfee)
                            sidebarLink(.leave)
                        }
                        Section("课外") {
                            sidebarLink(.library)
                            sidebarLink(.notices)
                        }
                        Section("杂项") {
                            sidebarLink(.ehall)
                            sidebarLink(.yjsy)
                        }
                    } else {
                        Section("教务") {
                            sidebarLink(.exam)
                            sidebarLink(.grade)
                            sidebarLink(.plan)
                            sidebarLink(.calendar)
                        }
                        Section("生活") {
                            sidebarLink(.electricity)
                            sidebarLink(.netfee)
                            sidebarLink(.checkin)
                            sidebarLink(.leave)
                        }
                        Section("课外") {
                            sidebarLink(.library)
                            sidebarLink(.xgyj)
                            sidebarLink(.notices)
                            sidebarLink(.freeClassroom)
                        }
                        Section("杂项") {
                            sidebarLink(.ehall)
                            sidebarLink(.jwgl)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .toolbar(removing: .sidebarToggle)
            .navigationTitle("XATune")
            .navigationBarTitleDisplayMode(.inline)
            .navigationSplitViewColumnWidth(min: 200, ideal: 224, max: 260)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack {
                    settingsButton
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
        } detail: {
            page(sidebarSelection ?? .home)
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar(removing: .sidebarToggle)
    }

    private var settingsButton: some View {
        Button { showsSettings = true } label: {
            settingsIcon
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .accessibilityLabel("设置")
        .sheet(isPresented: $showsSettings) {
            SettingsSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder
    private var settingsIcon: some View {
        if #available(iOS 26.0, *) {
            Image(systemName: "gearshape")
                .font(.system(size: 19))
                .frame(width: 44, height: 44)
                .glassEffect(.regular.interactive(), in: Circle())
        } else {
            Image(systemName: "gearshape")
                .font(.system(size: 19))
                .frame(width: 44, height: 44)
                .background(.regularMaterial, in: Circle())
        }
    }

    private func toggleSidebar() {
        withAnimation(.easeInOut(duration: 0.2)) {
            if horizontalSizeClass == .compact {
                preferredCompactColumn = preferredCompactColumn == .sidebar ? .detail : .sidebar
            } else {
                columnVisibility = columnVisibility == .detailOnly ? .all : .detailOnly
            }
        }
    }

    private func sidebarLink(_ page: CampusPage) -> some View {
        NavigationLink(value: page) {
            Label(page.title, systemImage: page.icon)
                .padding(.vertical, 3)
        }
    }

    @ViewBuilder
    private func page(_ page: CampusPage) -> some View {
        if let url = page.webURL {
            WebSheet(title: page.title, urlString: url, showsCloseButton: !usesWorkspace, showsSidebarToggle: true, onClose: { sidebarSelection = .info })
                .id(page)
        } else {
            switch page {
            case .home: HomeView()
            case .schedule:
                NavigationStack {
                    ScheduleView()
                        .campusSidebarToolbar()
                }
            case .timetable: TimetableView(visibleWeek: $timetableWeek)
            case .info:
                InfoView()
                    .environment(\.campusNavigation, { sidebarSelection = $0 })
            default:
                NavigationStack {
                    servicePage(page)
                        .campusSidebarToolbar()
                        .toolbar {
                            if !usesWorkspace {
                                ToolbarItem(placement: .topBarLeading) {
                                    Button { sidebarSelection = .info } label: {
                                        Label("校园", systemImage: "chevron.left")
                                    }
                                }
                            }
                        }
                }
            }
        }
    }

    @ViewBuilder
    private func servicePage(_ page: CampusPage) -> some View {
        switch page {
        case .exam: ExamView()
        case .grade: GradeView()
        case .plan: PlanView()
        case .electricity: ElectricityView()
        case .calendar: SchoolCalendarView()
        case .xgyj: XgYjView()
        case .library: LibraryView()
        case .notices: CampusNoticesView()
        case .freeClassroom: FreeClassroomView()
        case .settings: SettingsContent()
        default: InfoView()
        }
    }

    private var tabs: some View {
        TabView(selection: tabSelection) {
            HomeView(openExamRequest: $standaloneExamRequest)
                .environment(\.campusNavigation, { sidebarSelection = $0 })
                .tabItem { Label("首页", systemImage: "house") }
                .tag(Tab.home)
            TimetableScheduleHubView(visibleWeek: $timetableWeek)
                .tabItem { Label("课程表", systemImage: "calendar") }
                .tag(Tab.timetable)
            if app.isStandaloneMode {
                NavigationStack {
                    SettingsContent()
                }
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(Tab.settings)
            } else {
                page(sidebarSelection == .home || sidebarSelection == .timetable ? .info : sidebarSelection ?? .info)
                    .tabItem { Label("校园", systemImage: "building.columns") }
                    .tag(Tab.info)
            }
        }
        .environment(\.activeMainTabIndex, selection.index)
        .environment(\.previousMainTabIndex, previousTabIndex)
    }

    private func handlePendingRefresh() async {
        guard !app.isDemoMode, app.canUseCAS else { return }
        guard RefreshRequest.pendingElectricityRefresh() else { return }
        RefreshRequest.clearElectricityRefresh()
        await app.refreshElectricity()
        app.publishWidgetSnapshot()
    }
}

#Preview {
    MainTabView()
        .environmentObject(AppState())
}
