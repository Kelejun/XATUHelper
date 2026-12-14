import SwiftUI
import UIKit

struct TimetableView: View {

    @EnvironmentObject var app: AppState
    @Environment(\.campusNavigation) private var navigate
    @State private var showSettings = false
    @Environment(\.notificationReviewPending) private var reviewPending
    @Environment(\.courseReminderSuppressed) private var courseReminderSuppressed
    @State private var showNotificationSetup = false
    @State private var selection: TimetableSelection?
    @State private var dualSelection: DualSlotSelection?
    @State private var groupSelection: GroupGridRun?
    @State private var showAddCourse = false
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

    private enum PeerSelectorNextAction {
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
                        ContentUnavailableView(
                            "这一周都没有课",
                            systemImage: "calendar",
                            description: Text("\(first.name)和\(second.name)在本周暂无课程安排")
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
                                ContentUnavailableView {
                                    Label("还没有课程", systemImage: "calendar.badge.plus")
                                } description: {
                                    Text("从教务系统一键导入，或点击右上角 + 手动添加课程")
                                } actions: {
                                    Button("从教务系统导入") {
                                        showUniversalImport = true
                                    }
                                    .buttonStyle(.borderedProminent)

                                    Button("手动添加课程") {
                                        showAddCourse = true
                                    }
                                    .buttonStyle(.bordered)
                                }
                            } else {
                                ContentUnavailableView(
                                    single.isSelf ? "这一周没有课" : "\(single.name)这一周没有课",
                                    systemImage: "calendar",
                                    description: Text(
                                        single.isSelf
                                            ? "翻到别的周看看，或者在设置里校正周次"
                                            : (manualPeer != nil ? "点右上角 + 为\(single.name)添加课程，或翻到别的周看看" : "翻到别的周看看")
                                    )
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

            GeometryReader { visible in
                GeometryReader { full in
                    pager(width: full.size.width, height: full.size.height, visibleHeight: visible.size.height)
                }
                .ignoresSafeArea(.container, edges: navigate == nil ? .bottom : [])
            }
        }
        // iPad 没有底部标签栏，让课表视口延伸到手势区底边，避免残留白条。
        .ignoresSafeArea(.container, edges: UIDevice.current.userInterfaceIdiom == .pad ? .bottom : [])
        .onAppear {
            if visibleWeek == nil { visibleWeek = week }
        }
        .navigationTitle(showsNavigationTitle ? app.semesterName : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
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
                if isViewingOnlySelf && app.canEditTimetable {
                    Button {
                        showAddCourse = true
                    } label: {
                        Label("添加课程", systemImage: "plus")
                    }
                } else if let manualPeer = soleSelectedManualPeer {
                    Button {
                        addingManualCoursePeer = ManualPeerTarget(id: manualPeer.id)
                    } label: {
                        Label("添加课程", systemImage: "plus")
                    }
                }
                if !app.isStandaloneMode, app.isParticipantSelected(TimetableMemberID.selfID) {
                    Button {
                        Task {
                            await app.refresh()
                            jump(to: week, animated: false)
                        }
                    } label: {
                        if app.isLoading {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(app.isLoading)
                }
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
                participants: participants(for: week),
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
            let active = participants(for: week)
            let periodCount = max(active.flatMap(\.blocks).map(\.endPeriod).max() ?? 0, max(app.unitCount, 8))
            let slots = MultiTimetablePlanner.commonFreeSlots(
                participants: active,
                dayCount: hideWeekend ? 5 : 7,
                periodCount: periodCount
            )
            CommonFreeSlotsSheet(
                week: week,
                semesterName: app.semesterName,
                participants: active,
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
                    jump(to: week, animated: false)
                }
            }
            Button("稍后", role: .cancel) {
                crossSemesterSavedPeer = nil
            }
        } message: { peer in
            Text("「\(peer.nickname)」的课表属于 \(peer.semesterName)，已自动归档到该学期。")
        }
        .task {
            // 平时靠启动流程按有效期补；这里只在数据过期时兜一次
            if app.isStale(.timetable) {
                await app.refresh()
            }
        }
        .task(id: reviewPending) {
            guard !reviewPending, !courseReminderSuppressed else { return }
            if !app.isDemoMode && (!NotificationSettings.hasPrompted || !UserDefaults.standard.bool(forKey: CourseActivityController.promptedKey)) {
                showNotificationSetup = true
            }
        }
    }

    private var weekBar: some View {
        HStack(spacing: 2) {
            Button {
                jump(to: week - 1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 34, height: 36)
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
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
                .frame(minWidth: 70)
            }

            Button {
                jump(to: week + 1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 34, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(week >= Self.weekRange.upperBound)
            .accessibilityLabel("下一周")

            Spacer(minLength: 6)

            HStack(spacing: 10) {
                if isViewingCurrentStudent, week != app.currentWeek {
                    Button(app.peerTimetables.isEmpty ? "回到本周" : "本周") { jump(to: app.currentWeek) }
                        .font(.footnote)
                        .fixedSize(horizontal: true, vertical: false)
                } else if !isViewingCurrentStudent && (!app.currentSemesterID.isEmpty || (!app.isStandaloneMode && !app.isGraduateMode && app.kind != .student)) {
                    Button(app.peerTimetables.isEmpty ? "回到现在" : "现在") {
                        Task {
                            await app.returnToCurrentStudentTimetable()
                            jump(to: app.currentWeek, animated: false)
                        }
                    }
                    .font(.footnote)
                    .fixedSize(horizontal: true, vertical: false)
                }

                HStack(spacing: 6) {
                    if app.selectedParticipantIDs.count >= 3 {
                        Button {
                            showCommonFree = true
                        } label: {
                            Image(systemName: "calendar.badge.checkmark")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color(red: 0.12, green: 0.56, blue: 0.34))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(Color.green.opacity(0.14), in: Capsule())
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
                                .background(Color(.tertiarySystemFill), in: Capsule())
                        } else {
                            HStack(spacing: 5) {
                                HStack(spacing: -3) {
                                    ForEach(Array(peerButtonColorIndices.enumerated()), id: \.offset) { _, colorIndex in
                                        Circle()
                                            .fill(PeerPalette.color(for: colorIndex))
                                            .frame(width: 8, height: 8)
                                            .overlay(
                                                Circle().stroke(Color(.systemBackground), lineWidth: 1)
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
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(Color(.tertiarySystemFill), in: Capsule())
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
        .padding(.vertical, 6)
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
        NavigationStack {
            List {
                ForEach(selection.blocks) { selected in
                    let block: CourseBlock = {
                        if let peerID = selection.manualPeerID,
                           let peer = app.peerTimetables.first(where: { $0.id == peerID }),
                           let latest = peer.allCourseBlocks.first(where: { $0.occurrenceIDs == selected.occurrenceIDs }) {
                            return latest
                        }
                        if selection.readOnly { return selected }
                        return app.occurrences.courseBlocks().first {
                            $0.occurrenceIDs == selected.occurrenceIDs && $0.weeks.contains(selection.week)
                        } ?? selected
                    }()
                    Section(block.name) {
                        if let owner = selection.ownerName {
                            LabeledContent("成员", value: owner)
                        }
                        LabeledContent("时间", value: "周\(block.weekdayLabel) \(block.periodText)")
                        LabeledContent("周次", value: block.weeksText)
                        LabeledContent("教室", value: block.room.isEmpty ? "—" : block.room)
                        LabeledContent("教师", value: block.teacher.isEmpty ? "—" : block.teacher)
                        if !selection.readOnly, !block.courseKey.hasPrefix("local-"), !block.courseKey.isEmpty {
                            LabeledContent("课程号", value: block.courseKey)
                        }
                        if !selection.readOnly {
                            Button {
                                addingDDLForCourse = block.name
                            } label: {
                                Label("为此课程添加作业 / DDL", systemImage: "checklist")
                            }
                        }
                        if !selection.readOnly, app.canEditTimetable {
                            Button("修改课程") { editMode = .move(block) }
                            Button(block.courseKey.hasPrefix("local-") ? "删除课程" : "从我的课表移除",
                                   role: .destructive) { editMode = .remove(block) }
                        } else if let peerID = selection.manualPeerID {
                            Button("编辑课程") { editingManualBlock = block }
                            Button("删除课程", role: .destructive) {
                                app.removeManualPeerCourse(peerID: peerID, occurrenceIDs: block.occurrenceIDs)
                                dismiss()
                            }
                        }
                    }
                }
            }
            .navigationTitle(selection.blocks.count > 1 ? "课程冲突" : "课程详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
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
    }
}

/// 窄屏底栏「课表 / 日程」二级分段切换容器。
struct TimetableScheduleHubView: View {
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
    @State private var segment: Segment = .timetable

    var body: some View {
        NavigationStack {
            Group {
                if segment == .timetable {
                    TimetableView(
                        visibleWeek: $visibleWeek,
                        embedsNavigationStack: false,
                        showsNavigationTitle: false
                    )
                } else {
                    ScheduleView(initialMode: .day, embeddedInTimetableTab: true)
                }
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("视图切换", selection: $segment) {
                        ForEach(Segment.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 156)
                }
            }
        }
    }
}
