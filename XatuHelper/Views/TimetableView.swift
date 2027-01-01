import SwiftUI
import UIKit

struct TimetableView: View {

    @EnvironmentObject var app: AppState
    @Environment(\.campusNavigation) private var navigate
    @Environment(\.colorScheme) private var colorScheme
    @State private var showSettings = false
    @Environment(\.notificationReviewPending) private var reviewPending
    @Environment(\.courseReminderSuppressed) private var courseReminderSuppressed
    @State private var showNotificationSetup = false
    @State private var selection: TimetableSelection?
    @State private var dualSelection: DualSlotSelection?
    @State private var groupSelection: GroupGridRun?
    @State private var showAddCourse = false
    @State private var showSupplementAIImport = false
    @State private var showsAddScheduleItem = false
    @State private var addingScheduleKind: ScheduleItemKind = .homework
    @State private var showTimetableEdits = false
    @State private var showSemesterManager = false
    @State private var showUniversalImport = false
    @State private var showPeerSelector = false
    @State private var showShareQR = false
    @State private var showScanner = false
    @State private var scannerUpdatingPeer: PeerTimetable?
    @State private var showManualPeerCreate = false
    @State private var managingManualPeer: ManualPeerTarget?
    @State private var addingManualCoursePeer: ManualPeerTarget?
    @State private var showCommonFree = false
    @State private var pendingImport: DecodedPeerPayload?
    @State private var queuedImportAfterScanner: DecodedPeerPayload?
    @State private var queuedManagePeerIDAfterCreate: String?
    @State private var queuedActionAfterSelector: PeerSelectorNextAction?
    @State private var queuedScannerPeerAfterManage: PeerTimetable?
    @State private var crossSemesterSavedPeer: PeerTimetable?

    fileprivate enum PeerSelectorNextAction {
        case openShare
        case openScanner(PeerTimetable?)
        case openManualCreate
        case openManualManage(String)
        case openCommonFree
    }
    @AppStorage("hideWeekend") private var hideWeekend = false
    @AppStorage(TimetableDisplaySettings.hideRemoteCoursesKey) private var hideRemoteCourses = true
    /// 周次由主导航持有，折叠／展开重建布局时继续停留在所选周。
    @Binding var visibleWeek: Int?
    var embedsNavigationStack: Bool = true
    var showsNavigationTitle: Bool = true
    var showsToolbar: Bool = true
    var isActiveInHub: Bool = true

    private var isViewingOnlySelf: Bool {
        app.selectedParticipantIDs.count == 1 && app.selectedParticipantIDs.first == TimetableMemberID.selfID
    }

    private var isViewingCurrentStudent: Bool {
        app.isCurrentSemester && (app.isStandaloneMode || app.isGraduateMode || app.kind == .student)
    }

    private var soleSelectedManualPeer: PeerTimetable? {
        guard app.selectedParticipantIDs.count == 1,
              let onlyID = app.selectedParticipantIDs.first,
              onlyID != TimetableMemberID.selfID,
              let peer = app.peerTimetables.first(where: { $0.id == onlyID }),
              peer.isManualPeer else { return nil }
        return peer
    }

    private func participants(for target: Int) -> [TimetableParticipant] {
        var result: [TimetableParticipant] = []
        for id in app.selectedParticipantIDs {
            if id == TimetableMemberID.selfID {
                result.append(TimetableParticipant(
                    id: TimetableMemberID.selfID,
                    name: "我",
                    badge: "我",
                    colorIndex: PeerPalette.selfColorIndex,
                    isSelf: true,
                    mode: .full,
                    blocks: blocks(for: target)
                ))
            } else if let peer = app.peerTimetables.first(where: { $0.id == id }) {
                result.append(TimetableParticipant(
                    id: peer.id,
                    name: peer.nickname,
                    badge: peer.badgeText,
                    colorIndex: peer.colorIndex,
                    isSelf: false,
                    mode: peer.mode,
                    blocks: peer.blocks(in: target)
                ))
            }
        }
        if result.isEmpty {
            return [TimetableParticipant(
                id: TimetableMemberID.selfID,
                name: "我",
                badge: "我",
                colorIndex: PeerPalette.selfColorIndex,
                isSelf: true,
                mode: .full,
                blocks: blocks(for: target)
            )]
        }
        return result
    }

    private var peerButtonTitle: String {
        let active = participants(for: week)
        switch active.count {
        case 0, 1:
            return active.first?.name ?? "我"
        case 2:
            return "\(active[0].badge)·\(active[1].badge)"
        default:
            return "\(active.count)人"
        }
    }

    private var peerButtonColorIndices: [Int] {
        Array(participants(for: week).prefix(3).map(\.colorIndex))
    }

    /// 0 表示"跟着今天走"。非当前学期没有"本周"，落到这学期第一门有课的周。
    private var week: Int {
        if let visibleWeek { return visibleWeek }
        return app.isCurrentSemester ? app.currentWeek : firstWeekWithCourses
    }

    /// 当前学期数据里最早出现课程的周
    private var firstWeekWithCourses: Int {
        let weeks = app.occurrences
            .filter { TimetableDisplaySettings.shouldDisplay($0, hideRemoteCourses: hideRemoteCourses) }
            .flatMap { $0.weeks }
        return weeks.min() ?? 1
    }

    private static let weekRange = TimetableDates.weeks

    private func blocks(for target: Int) -> [CourseBlock] {
        app.occurrences(in: target)
            .filter { TimetableDisplaySettings.shouldDisplay($0, hideRemoteCourses: hideRemoteCourses) }
            .courseBlocks()
    }

    /// 表头上显示日期用。只有当前学期知道第一周的周一，往届学期不显示日期。
    private func mondayDate(for target: Int) -> Date? {
        guard app.isCurrentSemester else { return nil }
        return Calendar.current.date(byAdding: .day, value: (target - 1) * 7, to: app.semesterStartMonday)
    }

    // MARK: - 学年 / 学期拆成两个一级菜单

    private var selectedSemester: Semester? {
        app.semesters.first { $0.id == app.selectedSemesterID }
    }

    private var selectedYear: String { selectedSemester?.schoolYear ?? "" }
    private var selectedTerm: String { selectedSemester?.termName ?? "" }

    private var years: [String] {
        Array(Set(app.semesters.compactMap { $0.schoolYear })).sorted(by: >)
    }

    /// 只列当前学年真实存在的学期
    private var terms: [String] {
        let names = Set(app.semesters
            .filter { $0.schoolYear == selectedYear }
            .compactMap { $0.termName })
        let ordered = ["1学期", "2学期"].filter { names.contains($0) }
        return ordered + names.subtracting(ordered).sorted()
    }

    private func selectYear(_ year: String) {
        let candidates = app.semesters.filter { $0.schoolYear == year }
        guard !candidates.isEmpty else { return }
        let target = candidates.first { $0.termName == selectedTerm }
            ?? candidates.min { $0.id < $1.id }
        guard let target, target.id != app.selectedSemesterID else { return }
        Task {
            await app.selectSemester(target.id)
            jump(to: week, animated: false)
        }
    }

    private func selectTerm(_ term: String) {
        let target = app.semesters.first { $0.schoolYear == selectedYear && $0.termName == term }
            ?? app.semesters.first { $0.termName == term }
        guard let target, target.id != app.selectedSemesterID else { return }
        Task {
            await app.selectSemester(target.id)
            jump(to: week, animated: false)
        }
    }

    private func isYearOn(_ year: String) -> Binding<Bool> {
        Binding(
            get: { year == selectedYear },
            set: { on in if on { selectYear(year) } }
        )
    }

    private func isTermOn(_ term: String) -> Binding<Bool> {
        Binding(
            get: { term == selectedTerm },
            set: { on in if on { selectTerm(term) } }
        )
    }

    private func isKindOn(_ kind: TableKind) -> Binding<Bool> {
        Binding(
            get: { kind == app.kind },
            set: { on in
                guard on, kind != app.kind else { return }
                Task {
                    await app.selectKind(kind)
                    jump(to: week, animated: false)
                }
            }
        )
    }

    // MARK: - 周视图翻页

    /// 系统的分页滚动：手势、惯性、边缘回弹都交给 ScrollView 自己管
    private func pager(width: CGFloat, height: CGFloat, visibleHeight: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach(Self.weekRange, id: \.self) { target in
                    weekPage(target, width: width, visibleHeight: visibleHeight)
                        .frame(width: width, height: height)
                        .id(target)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $visibleWeek, anchor: .leading)
        .scrollIndicators(.hidden)
        // Duo 的系统侧栏会改变安全区；将分页视口限制在测量宽度内。
        .frame(width: width, height: height)
        .clipped()
        .id(width)
    }

    /// 点箭头、选周次时滚过去；不传动画就走系统的定位
    private func jump(to target: Int, animated: Bool = true) {
        let clamped = min(max(target, Self.weekRange.lowerBound), Self.weekRange.upperBound)
        if animated {
            withAnimation(.easeInOut(duration: 0.25)) { visibleWeek = clamped }
        } else {
            visibleWeek = clamped
        }
    }

    @ViewBuilder
    private func weekPage(_ target: Int, width: CGFloat, visibleHeight: CGFloat) -> some View {
        if Self.weekRange.contains(target) {
            let active = participants(for: target)
            if active.count >= 3 {
                GroupWeekGrid(
                    participants: active,
                    unitCount: app.unitCount,
                    periodSchedule: app.periodSchedule,
                    monday: mondayDate(for: target),
                    showWeekend: !hideWeekend,
                    visibleHeight: visibleHeight,
                    onSelect: { groupSelection = $0 }
                )
                .frame(width: width)
            } else if active.count == 2 {
                let first = active[0]
                let second = active[1]
                DualWeekGrid(
                    first: first,
                    second: second,
                    unitCount: app.unitCount,
                    periodSchedule: app.periodSchedule,
                    monday: mondayDate(for: target),
                    showWeekend: !hideWeekend,
                    visibleHeight: visibleHeight,
                    onSelect: { dualSelection = $0 }
                )
                .frame(width: width)
                .overlay(alignment: .top) {
                    if first.blocks.isEmpty && second.blocks.isEmpty {
                        timetableEmptyState(
                            icon: "calendar",
                            tint: Color.accentColor,
                            title: "这一周都没有课",
                            message: "\(first.name)和\(second.name)在本周暂无课程安排"
                        )
                        .frame(height: visibleHeight)
                    }
                }
            } else {
                let single = active[0]
                let manualPeer = single.isSelf ? nil : app.peerTimetables.first(where: { $0.id == single.id && $0.isManualPeer })
                WeekGrid(
                    blocks: single.blocks,
                    unitCount: app.unitCount,
                    periodSchedule: app.periodSchedule,
                    monday: mondayDate(for: target),
                    showWeekend: !hideWeekend,
                    visibleHeight: visibleHeight,
                    onSelect: {
                        selection = TimetableSelection(
                            week: target,
                            blocks: $0,
                            readOnly: !single.isSelf,
                            ownerName: single.isSelf ? nil : single.name,
                            manualPeerID: manualPeer?.id
                        )
                    }
                )
                .frame(width: width)
                .overlay(alignment: .top) {
                    if single.blocks.isEmpty {
                        Group {
                            if single.isSelf && app.isLoading {
                                ProgressView()
                            } else if single.isSelf && app.isStandaloneMode && app.occurrences.isEmpty {
                                timetableEmptyState(
                                    icon: "calendar.badge.plus",
                                    tint: Color.accentColor,
                                    title: "还没有课程",
                                    message: "从教务系统一键导入，或点击右上角 + 手动添加课程"
                                ) {
                                    VStack(spacing: 10) {
                                        Button("从教务系统导入") {
                                            showUniversalImport = true
                                        }
                                        .buttonStyle(.borderedProminent)

                                        Button("手动添加课程") {
                                            showAddCourse = true
                                        }
                                        .buttonStyle(.bordered)
                                    }
                                }
                            } else {
                                timetableEmptyState(
                                    icon: "calendar",
                                    tint: Color.accentColor,
                                    title: single.isSelf ? "这一周没有课" : "\(single.name)这一周没有课",
                                    message: single.isSelf
                                        ? "翻到别的周看看，或者在设置里校正周次"
                                        : (manualPeer != nil ? "点右上角 + 为\(single.name)添加课程，或翻到别的周看看" : "翻到别的周看看")
                                )
                            }
                        }
                        .frame(height: visibleHeight)
                    }
                }
            }
        } else {
            Color.clear.frame(width: width)
        }
    }


    @ViewBuilder
    var body: some View {
        if embedsNavigationStack {
            NavigationStack {
                content
                    .campusSidebarToolbar()
            }
        } else {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        coreContent
            .modifier(ConditionalNavigationTitle(enabled: showsNavigationTitle, title: app.semesterName))
            .toolbar {
                if showsToolbar {
                    timetableToolbarContent
                }
            }
            .sheet(item: $selection) { selection in
                CourseDetailSheet(selection: selection)
                    .presentationDetents([.medium, .large])
            }
            .sheet(item: $dualSelection) { selection in
                DualSlotDetailSheet(selection: selection)
                    .presentationDetents([.medium, .large])
            }
            .sheet(item: $groupSelection) { run in
                GroupSlotDetailSheet(run: run)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showAddCourse) {
                TimetableEditSheet(operation: .add, week: week)
            }
            .sheet(isPresented: $showSupplementAIImport) {
                SupplementAIImportSheet {
                    jump(to: week, animated: false)
                }
            }
            .sheet(isPresented: $showsAddScheduleItem) {
                ScheduleItemEditorSheet(initialKind: addingScheduleKind)
                    .presentationDetents([.large])
            }
            .sheet(isPresented: $showTimetableEdits) {
                TimetableHistorySheet()
            }
            .sheet(isPresented: $showSettings) {
                TimetableSettingsSheet()
            }
            .sheet(isPresented: $showSemesterManager) {
                StandaloneSemesterManagerSheet()
            }
            .sheet(isPresented: $showUniversalImport) {
                UniversalImportSheet {
                    jump(to: week, animated: false)
                }
            }
            .sheet(isPresented: $showNotificationSetup) {
                NotificationSetupSheet()
            }
            .modifier(TimetablePeerSheetsModifier(
                week: week,
                hideWeekend: hideWeekend,
                participants: participants(for: week),
                showPeerSelector: $showPeerSelector,
                showManualPeerCreate: $showManualPeerCreate,
                managingManualPeer: $managingManualPeer,
                addingManualCoursePeer: $addingManualCoursePeer,
                showShareQR: $showShareQR,
                showScanner: $showScanner,
                scannerUpdatingPeer: $scannerUpdatingPeer,
                pendingImport: $pendingImport,
                queuedImportAfterScanner: $queuedImportAfterScanner,
                queuedManagePeerIDAfterCreate: $queuedManagePeerIDAfterCreate,
                queuedActionAfterSelector: $queuedActionAfterSelector,
                queuedScannerPeerAfterManage: $queuedScannerPeerAfterManage,
                crossSemesterSavedPeer: $crossSemesterSavedPeer,
                showCommonFree: $showCommonFree,
                onJumpWeek: { target, animated in jump(to: target, animated: animated) }
            ))
            .task(id: isActiveInHub) {
                guard isActiveInHub else { return }
                // 平时靠启动流程按有效期补；这里只在数据过期时兜一次
                if app.isStale(.timetable) {
                    await app.refresh()
                }
            }
            .task(id: "\(reviewPending)-\(isActiveInHub)") {
                guard isActiveInHub, !reviewPending, !courseReminderSuppressed else { return }
                if !app.isDemoMode && (!NotificationSettings.hasPrompted || !UserDefaults.standard.bool(forKey: CourseActivityController.promptedKey)) {
                    showNotificationSetup = true
                }
            }
    }

    private var coreContent: some View {
        let isDark = colorScheme == .dark
        let sheetShape = UnevenRoundedRectangle(
            topLeadingRadius: XRadius.card,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: XRadius.card,
            style: .continuous
        )

        return ZStack(alignment: .top) {
            if embedsNavigationStack {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                XAmbientTopGlow(height: XAmbientTopGlow.mainTabHeight)
            }

            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    weekBar

                    if let message = app.errorMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 6)
                    }
                }

                GeometryReader { visible in
                    GeometryReader { full in
                        pager(width: full.size.width, height: full.size.height, visibleHeight: visible.size.height)
                            .background(Color(.secondarySystemGroupedBackground), in: sheetShape)
                            .clipShape(sheetShape)
                            .overlay {
                                sheetShape.strokeBorder(
                                    LinearGradient(
                                        stops: [
                                            .init(
                                                color: isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.95),
                                                location: 0
                                            ),
                                            .init(
                                                color: isDark ? Color.white.opacity(0.02) : Color.black.opacity(0.04),
                                                location: 0.25
                                            ),
                                            .init(color: .clear, location: 0.5)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.5
                                )
                                .allowsHitTesting(false)
                            }
                            .shadow(color: isDark ? .clear : .black.opacity(0.04), radius: 10, x: 0, y: -2)
                    }
                    .ignoresSafeArea(.container, edges: navigate == nil ? .bottom : [])
                }
            }
        }
        // iPad 没有底部标签栏，让课表视口延伸到手势区底边，避免残留白条。
        .ignoresSafeArea(.container, edges: UIDevice.current.userInterfaceIdiom == .pad ? .bottom : [])
        .onAppear {
            if visibleWeek == nil { visibleWeek = week }
        }
    }

    @ToolbarContentBuilder
    private var timetableToolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                if app.isStandaloneMode {
                    Menu("学期") {
                        ForEach(app.standaloneSemesters) { semester in
                            Toggle(semester.name, isOn: Binding(
                                get: { semester.id == app.selectedSemesterID },
                                set: { on in
                                    if on, semester.id != app.selectedSemesterID {
                                        Task {
                                            await app.selectSemester(semester.id)
                                            jump(to: week, animated: false)
                                        }
                                    }
                                }
                            ))
                        }
                    }
                    Button {
                        showSemesterManager = true
                    } label: {
                        Label("管理学期…", systemImage: "folder.badge.gearshape")
                    }
                    Button {
                        showUniversalImport = true
                    } label: {
                        Label("从教务系统导入", systemImage: "square.and.arrow.down")
                    }
                } else {
                    Menu("学年") {
                        ForEach(years, id: \.self) { year in
                            Toggle("\(year)学年", isOn: isYearOn(year))
                        }
                    }

                    Menu("学期") {
                        ForEach(terms, id: \.self) { term in
                            Toggle(term, isOn: isTermOn(term))
                        }
                    }

                    if !app.isGraduateMode {
                        Menu("课表") {
                            ForEach(TableKind.allCases) { kind in
                                Toggle(kind.title, isOn: isKindOn(kind))
                            }
                        }
                    }
                }

                Section {
                    Button {
                        showPeerSelector = true
                    } label: {
                        Label("多人课表", systemImage: "person.2")
                    }
                    if app.canEditTimetable {
                        Button {
                            showTimetableEdits = true
                        } label: {
                            Label(app.pendingTimetableEdits.isEmpty ? "我的课表修改" : "我的课表修改 · 待确认",
                                  systemImage: "clock.arrow.circlepath")
                        }
                    }
                    Button {
                        showSettings = true
                    } label: {
                        Label("设置", systemImage: "gearshape")
                    }
                }
            } label: {
                Image(systemName: "line.3.horizontal")
            }
        }

        ToolbarItemGroup(placement: .topBarTrailing) {
            if app.isStandaloneMode && isViewingOnlySelf {
                Button {
                    showUniversalImport = true
                } label: {
                    Label("导入课表", systemImage: "square.and.arrow.down")
                }
            }
            if !app.isStandaloneMode, app.isParticipantSelected(TimetableMemberID.selfID) {
                Button {
                    Task {
                        await app.refresh()
                        jump(to: week, animated: false)
                    }
                } label: {
                    Group {
                        if app.isLoading {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .frame(width: 22, height: 22)
                }
                .disabled(app.isLoading)
            }
            if isViewingOnlySelf && app.canEditTimetable {
                Menu {
                    CampusQuickAddMenuContent(
                        canEditTimetable: app.canEditTimetable,
                        onAddHomework: {
                            addingScheduleKind = .homework
                            showsAddScheduleItem = true
                        },
                        onAddEvent: {
                            addingScheduleKind = .event
                            showsAddScheduleItem = true
                        },
                        onAddManualCourse: {
                            showAddCourse = true
                        },
                        onAIImportCourses: {
                            showSupplementAIImport = true
                        }
                    )
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("添加")
            } else if let manualPeer = soleSelectedManualPeer {
                Button {
                    addingManualCoursePeer = ManualPeerTarget(id: manualPeer.id)
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("添加课程")
            }
        }
    }

    private var weekBar: some View {
        let isDark = colorScheme == .dark
        let capsuleStroke = Color.primary.opacity(isDark ? 0.12 : 0.06)
        let capsuleShadow = isDark ? Color.clear : Color.black.opacity(0.04)

        return HStack(spacing: 8) {
            HStack(spacing: 0) {
                Button {
                    jump(to: week - 1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .disabled(week <= Self.weekRange.lowerBound)
                .accessibilityLabel("上一周")

                Menu {
                    ForEach(Self.weekRange, id: \.self) { value in
                        Toggle("第 \(value) 周", isOn: Binding(
                            get: { value == week },
                            set: { on in
                                if on, value != week { jump(to: value) }
                            }
                        ))
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text("第 \(week) 周")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .fixedSize(horizontal: true, vertical: false)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                    .frame(minWidth: 68, minHeight: 32)
                }

                Button {
                    jump(to: week + 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .disabled(week >= Self.weekRange.upperBound)
                .accessibilityLabel("下一周")
            }
            .background(Color(.secondarySystemGroupedBackground), in: Capsule())
            .overlay {
                Capsule().strokeBorder(capsuleStroke, lineWidth: 0.5)
            }
            .shadow(color: capsuleShadow, radius: 6, x: 0, y: 2)

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                if isViewingCurrentStudent, week != app.currentWeek {
                    Button {
                        jump(to: app.currentWeek)
                    } label: {
                        Text(app.peerTimetables.isEmpty ? "回到本周" : "本周")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                } else if !isViewingCurrentStudent && (!app.currentSemesterID.isEmpty || (!app.isStandaloneMode && !app.isGraduateMode && app.kind != .student)) {
                    Button {
                        Task {
                            await app.returnToCurrentStudentTimetable()
                            jump(to: app.currentWeek, animated: false)
                        }
                    } label: {
                        Text(app.peerTimetables.isEmpty ? "回到现在" : "现在")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 6) {
                    if app.selectedParticipantIDs.count >= 3 {
                        Button {
                            showCommonFree = true
                        } label: {
                            Image(systemName: "calendar.badge.checkmark")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color(red: 0.12, green: 0.56, blue: 0.34))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(Color.green.opacity(0.14), in: Capsule())
                                .overlay {
                                    Capsule().strokeBorder(Color.green.opacity(0.2), lineWidth: 0.5)
                                }
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .accessibilityLabel("查看本周共同空课")
                    }

                    Button {
                        showPeerSelector = true
                    } label: {
                        if app.peerTimetables.isEmpty {
                            Image(systemName: "person.2")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                                .frame(width: 34, height: 32)
                                .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                                .overlay {
                                    Capsule().strokeBorder(capsuleStroke, lineWidth: 0.5)
                                }
                                .shadow(color: capsuleShadow, radius: 6, x: 0, y: 2)
                        } else {
                            HStack(spacing: 5) {
                                HStack(spacing: -3) {
                                    ForEach(Array(peerButtonColorIndices.enumerated()), id: \.offset) { _, colorIndex in
                                        Circle()
                                            .fill(PeerPalette.color(for: colorIndex))
                                            .frame(width: 8, height: 8)
                                            .overlay(
                                                Circle().stroke(Color(.secondarySystemGroupedBackground), lineWidth: 1)
                                            )
                                    }
                                }
                                Text(peerButtonTitle)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                            .overlay {
                                Capsule().strokeBorder(capsuleStroke, lineWidth: 0.5)
                            }
                            .shadow(color: capsuleShadow, radius: 6, x: 0, y: 2)
                        }
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .accessibilityLabel("多人课表")
                }
            }
            .layoutPriority(1)
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private func timetableEmptyState(
        icon: String,
        tint: Color,
        title: String,
        message: String
    ) -> some View {
        timetableEmptyState(icon: icon, tint: tint, title: title, message: message) { EmptyView() }
    }

    private func timetableEmptyState<Actions: View>(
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ManualPeerTarget: Identifiable {
    let id: String
}

struct DecodedPeerPayload: Identifiable {
    let id = UUID()
    let payload: TimetableShareCodec.Payload
    var replacingPeer: PeerTimetable? = nil
}

struct TimetableSelection: Identifiable {
    let id = UUID()
    let week: Int
    let blocks: [CourseBlock]
    var readOnly: Bool = false
    var ownerName: String? = nil
    var manualPeerID: String? = nil
}

struct CourseDetailSheet: View {
    let selection: TimetableSelection
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var editMode: TimetableEditSheet.Operation?
    @State private var editingManualBlock: CourseBlock?
    @State private var addingDDLForCourse: String?

    var body: some View {
        let heroTint = selection.blocks.first.map(CoursePalette.color(for:)) ?? Color.accentColor
        let singleEditableBlock: CourseBlock? = {
            guard selection.blocks.count == 1, let first = selection.blocks.first else { return nil }
            let resolved = resolvedBlock(first)
            if (!selection.readOnly && app.canEditTimetable) || selection.manualPeerID != nil {
                return resolved
            }
            return nil
        }()

        NavigationStack {
            ZStack(alignment: .top) {
                XAmbientTopGlow(color: heroTint, secondaryColor: heroTint.opacity(0.45), height: 190)
                    .opacity(0.75)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(selection.blocks) { selected in
                            let block = resolvedBlock(selected)
                            let tint = CoursePalette.color(for: block)

                            courseHeroCard(block: block, tint: tint)
                            courseInfoCard(block: block, tint: tint)
                            courseDeleteCard(block: block)
                        }
                    }
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle(selection.blocks.count > 1 ? "课程冲突" : "课程详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("关闭")
                }

                if let editable = singleEditableBlock {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            if selection.manualPeerID != nil {
                                editingManualBlock = editable
                            } else {
                                editMode = .move(editable)
                            }
                        } label: {
                            Image(systemName: "square.and.pencil")
                        }
                        .accessibilityLabel("修改课程")
                    }
                }
            }
            .sheet(item: $editMode) { mode in
                TimetableEditSheet(operation: mode, week: selection.week, onSaved: { dismiss() })
            }
            .sheet(item: $editingManualBlock) { block in
                if let peerID = selection.manualPeerID {
                    ManualPeerCourseEditorSheet(
                        peerID: peerID,
                        editingBlock: block,
                        defaultWeek: selection.week,
                        onFinished: { dismiss() }
                    )
                }
            }
            .sheet(isPresented: Binding(
                get: { addingDDLForCourse != nil },
                set: { if !$0 { addingDDLForCourse = nil } }
            )) {
                ScheduleItemEditorSheet(
                    initialKind: .homework,
                    initialCourseName: addingDDLForCourse ?? ""
                )
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func resolvedBlock(_ selected: CourseBlock) -> CourseBlock {
        if let peerID = selection.manualPeerID,
           let peer = app.peerTimetables.first(where: { $0.id == peerID }),
           let latest = peer.allCourseBlocks.first(where: { $0.occurrenceIDs == selected.occurrenceIDs }) {
            return latest
        }
        if selection.readOnly { return selected }
        let idSet = Set(selected.occurrenceIDs)
        return app.occurrences
            .filter { idSet.contains($0.id) }
            .courseBlocks()
            .first {
                $0.occurrenceIDs == selected.occurrenceIDs && $0.weeks.contains(selection.week)
            } ?? selected
    }

    private func courseHeroCard(block: CourseBlock, tint: Color) -> some View {
        let subtitleParts = [
            "周\(block.weekdayLabel) \(block.displayTimeText)",
            block.room.isEmpty ? nil : block.shortRoom
        ].compactMap { $0 }
        let isConflictMode = selection.blocks.count > 1
        let canEditThisBlock = (!selection.readOnly && app.canEditTimetable) || selection.manualPeerID != nil
        let showQuickEditButton = isConflictMode && canEditThisBlock
        let showQuickAddDDL = !selection.readOnly
        let courseTag = block.isRemote ? "网课" : (block.courseKey.hasPrefix("local-") ? "自定义课程" : "课程")

        return VStack(alignment: .leading, spacing: 14) {
            ScheduleFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: "book.closed.fill")
                    Text(courseTag)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(tint.opacity(0.12), in: Capsule())

                if let owner = selection.ownerName {
                    Text(owner)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                }

                if !block.weeksText.isEmpty {
                    Text(block.weeksText)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(block.name)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.caption)
                    Text(subtitleParts.joined(separator: " · "))
                        .font(.subheadline)
                        .monospacedDigit()
                }
                .foregroundStyle(.secondary)
            }

            if showQuickAddDDL || showQuickEditButton {
                HStack(spacing: 10) {
                    if showQuickAddDDL {
                        Button {
                            addingDDLForCourse = block.name
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "checklist")
                                Text("为此课程添加待办")
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(
                                Color.orange.opacity(0.14),
                                in: RoundedRectangle(cornerRadius: XRadius.callout, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: XRadius.callout, style: .continuous)
                                    .strokeBorder(Color.orange.opacity(0.32), lineWidth: 0.75)
                            }
                        }
                        .buttonStyle(XCardPressStyle())
                    }

                    if showQuickEditButton {
                        Button {
                            if selection.manualPeerID != nil {
                                editingManualBlock = block
                            } else {
                                editMode = .move(block)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "pencil")
                                Text("修改")
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .background(
                                Color(.tertiarySystemFill),
                                in: RoundedRectangle(cornerRadius: XRadius.callout, style: .continuous)
                            )
                        }
                        .buttonStyle(XCardPressStyle())
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(tint: tint, tintStrength: 0.11, cornerRadius: XRadius.card)
    }

    private func courseInfoCard(block: CourseBlock, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            XCardHeader(
                systemName: "info.circle.fill",
                tint: tint,
                title: "课程信息",
                showsChevron: false
            )

            VStack(spacing: 12) {
                if let owner = selection.ownerName {
                    courseInfoRow(title: "成员", value: owner, systemImage: "person")
                    Divider()
                }
                courseInfoRow(title: "时间", value: "周\(block.weekdayLabel) \(block.displayTimeText)", systemImage: "clock")
                Divider()
                courseInfoRow(title: "周次", value: block.weeksText, systemImage: "calendar")
                Divider()
                courseInfoRow(title: "教室", value: block.room.isEmpty ? "—" : block.room, systemImage: "mappin.and.ellipse")
                Divider()
                courseInfoRow(title: "教师", value: block.teacher.isEmpty ? "—" : block.teacher, systemImage: "person.text.rectangle")
                if !selection.readOnly, !block.courseKey.hasPrefix("local-"), !block.courseKey.isEmpty {
                    Divider()
                    courseInfoRow(title: "课程号", value: block.courseKey, systemImage: "number")
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(cornerRadius: XRadius.card)
    }

    private func courseInfoRow(title: String, value: String, systemImage: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            HStack(spacing: 6) {
                detailIcon(systemImage)
                Text(title)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 8)

            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
                .textSelection(.enabled)
        }
    }

    @ViewBuilder
    private func courseDeleteCard(block: CourseBlock) -> some View {
        if !selection.readOnly, app.canEditTimetable {
            Button(role: .destructive) {
                editMode = .remove(block)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "trash")
                    Text(block.courseKey.hasPrefix("local-") ? "删除课程" : "从我的课表移除")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .xCard(tint: .red, tintStrength: 0.04, cornerRadius: XRadius.card)
            }
            .buttonStyle(XCardPressStyle())
        } else if let peerID = selection.manualPeerID {
            Button(role: .destructive) {
                app.removeManualPeerCourse(peerID: peerID, occurrenceIDs: block.occurrenceIDs)
                dismiss()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "trash")
                    Text("删除课程")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .xCard(tint: .red, tintStrength: 0.04, cornerRadius: XRadius.card)
            }
            .buttonStyle(XCardPressStyle())
        }
    }

    private func detailIcon(_ systemName: String, tint: Color = .secondary) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 18, alignment: .center)
    }

    private func detailLabel(_ title: String, systemImage: String, tint: Color = .secondary) -> some View {
        HStack(spacing: 10) {
            detailIcon(systemImage, tint: tint)
            Text(title)
        }
    }
}

private struct ConditionalNavigationTitle: ViewModifier {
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

private struct TimetablePeerSheetsModifier: ViewModifier {
    @EnvironmentObject private var app: AppState

    let week: Int
    let hideWeekend: Bool
    let participants: [TimetableParticipant]

    @Binding var showPeerSelector: Bool
    @Binding var showManualPeerCreate: Bool
    @Binding var managingManualPeer: ManualPeerTarget?
    @Binding var addingManualCoursePeer: ManualPeerTarget?
    @Binding var showShareQR: Bool
    @Binding var showScanner: Bool
    @Binding var scannerUpdatingPeer: PeerTimetable?
    @Binding var pendingImport: DecodedPeerPayload?
    @Binding var queuedImportAfterScanner: DecodedPeerPayload?
    @Binding var queuedManagePeerIDAfterCreate: String?
    @Binding var queuedActionAfterSelector: TimetableView.PeerSelectorNextAction?
    @Binding var queuedScannerPeerAfterManage: PeerTimetable?
    @Binding var crossSemesterSavedPeer: PeerTimetable?
    @Binding var showCommonFree: Bool
    let onJumpWeek: (Int, Bool) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showPeerSelector, onDismiss: {
                guard let action = queuedActionAfterSelector else { return }
                queuedActionAfterSelector = nil
                switch action {
                case .openShare:
                    showShareQR = true
                case .openScanner(let peer):
                    scannerUpdatingPeer = peer
                    showScanner = true
                case .openManualCreate:
                    showManualPeerCreate = true
                case .openManualManage(let peerID):
                    managingManualPeer = ManualPeerTarget(id: peerID)
                case .openCommonFree:
                    showCommonFree = true
                }
            }) {
                PeerSelectorSheet(
                    week: week,
                    showWeekend: !hideWeekend,
                    participants: participants,
                    onOpenShare: { queuedActionAfterSelector = .openShare },
                    onOpenScanner: { peer in queuedActionAfterSelector = .openScanner(peer) },
                    onOpenManualCreate: { queuedActionAfterSelector = .openManualCreate },
                    onOpenManualManage: { peer in queuedActionAfterSelector = .openManualManage(peer.id) },
                    onOpenCommonFree: { queuedActionAfterSelector = .openCommonFree }
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showManualPeerCreate, onDismiss: {
                guard let peerID = queuedManagePeerIDAfterCreate else { return }
                queuedManagePeerIDAfterCreate = nil
                managingManualPeer = ManualPeerTarget(id: peerID)
            }) {
                ManualPeerCreateSheet(
                    suggestedColorIndex: app.suggestedPeerColorIndex(for: app.activeTimetableSemesterID),
                    onCreated: { created in
                        queuedManagePeerIDAfterCreate = created.id
                    }
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(item: $managingManualPeer, onDismiss: {
                guard let peer = queuedScannerPeerAfterManage else { return }
                queuedScannerPeerAfterManage = nil
                scannerUpdatingPeer = peer
                showScanner = true
            }) { target in
                ManualPeerCourseManagerSheet(
                    peerID: target.id,
                    defaultWeek: week,
                    onRequestQRUpdate: { peer in
                        queuedScannerPeerAfterManage = peer
                    }
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(item: $addingManualCoursePeer) { target in
                ManualPeerCourseEditorSheet(peerID: target.id, editingBlock: nil, defaultWeek: week)
            }
            .sheet(isPresented: $showShareQR) {
                TimetableShareSheet()
            }
            .fullScreenCover(isPresented: $showScanner, onDismiss: {
                scannerUpdatingPeer = nil
                guard let queued = queuedImportAfterScanner else { return }
                queuedImportAfterScanner = nil
                pendingImport = queued
            }) {
                TimetableQRScannerView(updatingPeerName: scannerUpdatingPeer?.nickname) { payload in
                    queuedImportAfterScanner = DecodedPeerPayload(payload: payload, replacingPeer: scannerUpdatingPeer)
                    scannerUpdatingPeer = nil
                    showScanner = false
                }
            }
            .sheet(item: $pendingImport) { decoded in
                let activeID = app.activeTimetableSemesterID
                let hasMatching = app.semesters.contains(where: { $0.id == decoded.payload.semesterID })
                let targetSemID = (!activeID.isEmpty && decoded.payload.semesterID != activeID && !hasMatching)
                    ? activeID
                    : decoded.payload.semesterID
                PeerImportConfirmSheet(
                    payload: decoded.payload,
                    activeSemesterID: activeID,
                    activeSemesterName: app.semesterName,
                    hasMatchingLocalSemester: hasMatching,
                    localWeekOneMonday: PeerTimetable.formatWeekOneMonday(app.weekOneMonday),
                    existingPeer: app.existingPeer(id: decoded.payload.memberID, semesterID: targetSemID),
                    replacingPeer: decoded.replacingPeer,
                    suggestedColorIndex: app.suggestedPeerColorIndex(for: targetSemID),
                    onSaved: { peer, isDifferentLocalSemester in
                        if isDifferentLocalSemester, app.semesters.contains(where: { $0.id == peer.semesterID }) {
                            crossSemesterSavedPeer = peer
                        }
                    }
                )
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showCommonFree) {
                let periodCount = max(participants.flatMap(\.blocks).map(\.endPeriod).max() ?? 0, max(app.unitCount, 8))
                let slots = MultiTimetablePlanner.commonFreeSlots(
                    participants: participants,
                    dayCount: hideWeekend ? 5 : 7,
                    periodCount: periodCount
                )
                CommonFreeSlotsSheet(
                    week: week,
                    semesterName: app.semesterName,
                    participants: participants,
                    slots: slots
                )
                .presentationDetents([.medium, .large])
            }
            .alert(
                "已归档到对应学期",
                isPresented: Binding(
                    get: { crossSemesterSavedPeer != nil },
                    set: { if !$0 { crossSemesterSavedPeer = nil } }
                ),
                presenting: crossSemesterSavedPeer
            ) { peer in
                Button("切换查看") {
                    let targetPeer = peer
                    crossSemesterSavedPeer = nil
                    Task {
                        await app.selectSemester(targetPeer.semesterID)
                        app.selectPeerInCurrentSemester(targetPeer.id, includeSelf: true)
                        onJumpWeek(week, false)
                    }
                }
                Button("稍后", role: .cancel) {
                    crossSemesterSavedPeer = nil
                }
            } message: { peer in
                Text("「\(peer.nickname)」的课表属于 \(peer.semesterName)，已自动归档到该学期。")
            }
    }
}

/// 窄屏底栏「课表 / 日程」二级分段切换容器。
struct TimetableScheduleHubView: View {
    static let segmentStorageKey = "timetableHubSegment"

    enum Segment: String, CaseIterable, Identifiable {
        case timetable
        case schedule

        var id: String { rawValue }

        var title: String {
            switch self {
            case .timetable: return "课表"
            case .schedule: return "日程"
            }
        }
    }

    @Binding var visibleWeek: Int?
    @Environment(\.activeMainTabIndex) private var activeMainTabIndex
    @Environment(\.previousMainTabIndex) private var previousMainTabIndex
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(TimetableScheduleHubView.segmentStorageKey) private var segment: Segment = .timetable
    @State private var hasMountedTimetable = false
    @State private var hasMountedSchedule = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                XAmbientTopGlow(height: XAmbientTopGlow.mainTabHeight)

                ZStack {
                    if hasMountedTimetable || segment == .timetable {
                        let isActive = segment == .timetable
                        TimetableView(
                            visibleWeek: $visibleWeek,
                            embedsNavigationStack: false,
                            showsNavigationTitle: false,
                            showsToolbar: isActive,
                            isActiveInHub: isActive
                        )
                        .opacity(isActive ? 1 : 0)
                        .offset(x: (!reduceMotion && !isActive) ? -28 : 0)
                        .allowsHitTesting(isActive)
                        .accessibilityHidden(!isActive)
                        .zIndex(isActive ? 1 : 0)
                    }

                    if hasMountedSchedule || segment == .schedule {
                        let isActive = segment == .schedule
                        ScheduleView(
                            initialMode: .day,
                            embeddedInTimetableTab: true,
                            showsToolbar: isActive,
                            isActiveInHub: isActive
                        )
                        .opacity(isActive ? 1 : 0)
                        .offset(x: (!reduceMotion && !isActive) ? XTabMotion.distance : 0)
                        .allowsHitTesting(isActive)
                        .accessibilityHidden(!isActive)
                        .zIndex(isActive ? 1 : 0)
                    }
                }
                .animation(reduceMotion ? nil : XTabMotion.slide, value: segment)
                .xTabHorizontalSlide(activeIndex: activeMainTabIndex, previousIndex: previousMainTabIndex, tabIndex: 1)
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    if #available(iOS 26.0, *) {
                        hubSegmentPicker
                            .controlSize(.large)
                    } else {
                        hubSegmentPicker
                    }
                }
            }
            .onAppear {
                if segment == .timetable {
                    hasMountedTimetable = true
                } else {
                    hasMountedSchedule = true
                }
            }
            .task {
                // 空闲时在后台静默预热另一页，避免首次点击分段时卡顿
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                hasMountedTimetable = true
                hasMountedSchedule = true
            }
            .onChange(of: segment) { _, next in
                if next == .timetable {
                    hasMountedTimetable = true
                } else {
                    hasMountedSchedule = true
                }
            }
        }
    }

    private var hubSegmentPicker: some View {
        Picker("视图切换", selection: $segment) {
            ForEach(Segment.allCases) { item in
                Text(item.title).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .frame(width: 120)
    }
}
