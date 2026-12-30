import SwiftUI
import UIKit

/// 考试安排。整合教务「我的考试」（本科生）与用户自建自定义考试/线上考试。
struct ExamView: View {
    @EnvironmentObject var app: AppState
    @AppStorage("showDiagnostics") private var showDiagnostics = false
    @AppStorage(ScheduleDisplaySettings.includeOnlineExamInNextExamKey) private var includeOnlineExamInNextExam = false

    /// 空表示跟当前学期走；选了历史学期就钉住那一个
    @State private var semesterID = ""
    @Environment(\.notificationReviewPending) private var reviewPending
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()
    @State private var showNotificationSetup = false
    @State private var showsCompleted = false
    @State private var showsAddExam = false
    @State private var showingChaoxingSync = false
    @State private var editingCustomExam: ScheduleItem?

    private var supportsOfficialExams: Bool {
        app.isUndergraduateMode
    }

    private var effectiveSemesterID: String {
        semesterID.isEmpty ? app.currentSemesterID : semesterID
    }

    private var selectedSemester: Semester? {
        app.semesters.first { $0.id == effectiveSemesterID }
    }

    private var selectedYear: String? { selectedSemester?.schoolYear }
    private var selectedTerm: String? { selectedSemester?.termName }

    private var years: [String] {
        Array(Set(app.semesters.compactMap { $0.schoolYear })).sorted(by: >)
    }

    private var terms: [String] {
        let names = Set(app.semesters
            .filter { $0.schoolYear == selectedYear }
            .compactMap { $0.termName })
        let ordered = ["1学期", "2学期"].filter { names.contains($0) }
        return ordered + names.subtracting(ordered).sorted()
    }

    private var includesCustomExams: Bool {
        !supportsOfficialExams || app.currentSemesterID.isEmpty || effectiveSemesterID == app.currentSemesterID
    }

    private var allMergedItems: [ExamDisplayItem] {
        ScheduleAggregator.mergedExamItems(
            officialExams: supportsOfficialExams ? app.exams : [],
            scheduleItems: includesCustomExams ? app.scheduleItems : []
        )
    }

    private var mergedItems: [ExamDisplayItem] {
        allMergedItems.filter { includeOnlineExamInNextExam || !$0.isOnline }
    }

    private var hiddenOnlineExamCount: Int {
        guard !includeOnlineExamInNextExam else { return 0 }
        return allMergedItems.filter(\.isOnline).count
    }

    /// 尚未结束、而且认得出日期的，按日期和开考时间排在前面
    private var upcomingGroups: [(key: String, items: [ExamDisplayItem])] {
        let upcoming = mergedItems.filter { !$0.exam.dateKey.isEmpty && !$0.isEnded(at: now) }
        return Dictionary(grouping: upcoming) { $0.exam.dateKey }
            .map { (key: $0.key, items: $0.value.sorted(by: Self.examAscending)) }
            .sorted { $0.key < $1.key }
    }

    private var nextExam: ExamDisplayItem? {
        upcomingGroups.first?.items.first
    }

    private var laterGroups: [(key: String, items: [ExamDisplayItem])] {
        upcomingGroups.compactMap { group in
            let items = group.items.filter { $0.id != nextExam?.id }
            return items.isEmpty ? nil : (key: group.key, items: items)
        }
    }

    private var pendingExams: [ExamDisplayItem] {
        mergedItems.filter { $0.exam.dateKey.isEmpty && !$0.isEnded(at: now) }
    }

    private var completedExams: [ExamDisplayItem] {
        mergedItems.filter { $0.isEnded(at: now) }
            .sorted {
                if $0.exam.dateKey != $1.exam.dateKey {
                    return $0.exam.dateKey > $1.exam.dateKey
                }
                return Self.examAscending($0, $1)
            }
    }

    private static func examAscending(_ lhs: ExamDisplayItem, _ rhs: ExamDisplayItem) -> Bool {
        let lDate = lhs.startDate ?? lhs.exam.startDate() ?? .distantFuture
        let rDate = rhs.startDate ?? rhs.exam.startDate() ?? .distantFuture
        if lDate != rDate { return lDate < rDate }
        let leftStart = lhs.exam.startMinutes ?? Int.max
        let rightStart = rhs.exam.startMinutes ?? Int.max
        return leftStart == rightStart ? lhs.exam.time < rhs.exam.time : leftStart < rightStart
    }

    private var showsStandaloneEmptyState: Bool {
        mergedItems.isEmpty && !(supportsOfficialExams && showDiagnostics)
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            XAmbientTopGlow(
                color: CampusFeatureColors.exam,
                secondaryColor: CampusFeatureColors.exam.opacity(0.45),
                height: 220
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if supportsOfficialExams, let error = app.examsError {
                        Label(error, systemImage: "exclamationmark.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 14)
                            .xCard(tint: .orange, tintStrength: 0.06, cornerRadius: XRadius.card)
                    } else if supportsOfficialExams, let notice = app.examsNotice {
                        Label(notice, systemImage: "exclamationmark.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 14)
                            .xCard(tint: .orange, tintStrength: 0.06, cornerRadius: XRadius.card)
                    }

                    if !supportsOfficialExams, let bannerMessage = chaoxingBannerMessage {
                        chaoxingBannerButton(bannerMessage)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 14)
                            .xCard(tint: .orange, tintStrength: 0.06, cornerRadius: XRadius.card)
                    }

                    if mergedItems.isEmpty {
                        if supportsOfficialExams && app.examsLoading {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("正在查考试安排…")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 24)
                            .xCard(cornerRadius: XRadius.card)
                        } else if !supportsOfficialExams && app.chaoxingSyncing {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text(app.chaoxingSyncProgress ?? "正在同步学习通…")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 24)
                            .xCard(cornerRadius: XRadius.card)
                        } else if !supportsOfficialExams || app.examsError == nil {
                            examEmptyStateView
                        }

                        if supportsOfficialExams {
                            debugSection
                        }
                    } else {
                        if let item = nextExam {
                            nextExamRow(item)
                        }

                        if !laterGroups.isEmpty {
                            let count = laterGroups.reduce(0) { $0 + $1.items.count }
                            VStack(alignment: .leading, spacing: 14) {
                                XCardHeader(
                                    systemName: "calendar",
                                    tint: CampusFeatureColors.exam,
                                    title: "后续考试",
                                    trailing: "\(count) 场",
                                    showsChevron: false
                                )

                                VStack(alignment: .leading, spacing: 0) {
                                    ForEach(Array(laterGroups.enumerated()), id: \.element.key) { idx, group in
                                        if idx > 0 {
                                            Divider()
                                                .opacity(0.65)
                                                .padding(.vertical, 10)
                                        }
                                        dateGroup(group.key, items: group.items)
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 18)
                            .xCard(cornerRadius: XRadius.card)
                        }

                        if !pendingExams.isEmpty {
                            VStack(alignment: .leading, spacing: 14) {
                                XCardHeader(
                                    systemName: "clock",
                                    tint: .orange,
                                    title: "时间待定",
                                    trailing: "\(pendingExams.count) 场",
                                    showsChevron: false
                                )

                                VStack(alignment: .leading, spacing: 0) {
                                    ForEach(Array(pendingExams.enumerated()), id: \.element.id) { idx, item in
                                        if idx > 0 {
                                            Divider()
                                                .opacity(0.65)
                                                .padding(.vertical, 10)
                                        }
                                        examInteractiveRow(item, pending: true)
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 18)
                            .xCard(cornerRadius: XRadius.card)
                        }

                        if !completedExams.isEmpty {
                            VStack(alignment: .leading, spacing: 0) {
                                Button {
                                    withAnimation(.snappy(duration: 0.25)) {
                                        showsCompleted.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                        Text("已结束")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text("\(completedExams.count) 场")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.tertiary)
                                            .rotationEffect(.degrees(showsCompleted ? 90 : 0))
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if showsCompleted {
                                    VStack(alignment: .leading, spacing: 0) {
                                        ForEach(Array(completedExams.enumerated()), id: \.element.id) { idx, item in
                                            Divider()
                                                .opacity(0.65)
                                                .padding(.vertical, 10)
                                            VStack(alignment: .leading, spacing: 5) {
                                                if !item.exam.dateKey.isEmpty {
                                                    Text(dateText(item.exam.dateKey, format: "M月d日 EEEE"))
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                }
                                                examInteractiveRow(item)
                                            }
                                        }
                                    }
                                    .padding(.top, 6)
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 18)
                            .xCard(cornerRadius: XRadius.card)
                        }
                    }
                }
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .refreshable {
                if supportsOfficialExams {
                    await app.refreshExams(semesterID: effectiveSemesterID)
                } else if !app.isDemoMode && app.isChaoxingConnected {
                    await app.syncChaoxing(force: true)
                }
            }
        }
        .navigationTitle("考试安排")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if supportsOfficialExams {
                ToolbarItem(placement: .topBarLeading) {
                    semesterMenu
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !supportsOfficialExams && !app.isDemoMode {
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
                    showsAddExam = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("添加自定义考试")

                if supportsOfficialExams {
                    Button {
                        Task { await app.refreshExams(semesterID: effectiveSemesterID) }
                    } label: {
                        if app.examsLoading { ProgressView() }
                        else { Image(systemName: "arrow.clockwise") }
                    }
                    .accessibilityLabel("刷新考试安排")
                    .disabled(app.examsLoading)
                }
            }
        }
        .task {
            if supportsOfficialExams {
                if !app.hasExamContext(effectiveSemesterID) || app.isStale(.exams) {
                    await app.refreshExams(semesterID: effectiveSemesterID)
                }
            } else if !app.isDemoMode && app.isChaoxingConnected {
                await app.syncChaoxing(force: false)
            }
        }
        .task(id: reviewPending) {
            guard supportsOfficialExams, !reviewPending else { return }
            if !app.isDemoMode && (!NotificationSettings.hasPromptedExam || !UserDefaults.standard.bool(forKey: CourseActivityController.examPromptedKey)) {
                showNotificationSetup = true
            }
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now = $0 }
        .onAppear { now = Date() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = Date() }
        }
        .sheet(isPresented: $showNotificationSetup) {
            ExamNotificationSetupSheet()
        }
        .sheet(isPresented: $showingChaoxingSync) {
            ChaoxingSyncSheet()
        }
        .sheet(isPresented: $showsAddExam) {
            ScheduleItemEditorSheet(
                initialKind: .customExam,
                allowedKinds: [.customExam, .onlineExam]
            )
            .presentationDetents([.large])
        }
        .sheet(item: $editingCustomExam) { item in
            ScheduleItemEditorSheet(
                editingItem: item,
                allowedKinds: [.customExam, .onlineExam]
            )
        }
    }

    private var chaoxingToolbarIconName: String {
        if app.chaoxingAuthExpired { return "exclamationmark.icloud" }
        if app.isChaoxingConnected { return "checkmark.icloud" }
        return "arrow.triangle.2.circlepath.icloud"
    }

    private var chaoxingToolbarIconTint: Color {
        if app.chaoxingAuthExpired { return .orange }
        if app.isChaoxingConnected { return .teal }
        return .primary
    }

    private var chaoxingBannerMessage: String? {
        if app.chaoxingAuthExpired {
            return "学习通登录态已失效，点击重新登录后继续同步线上考试与待办"
        }
        if let err = app.chaoxingError, !err.isEmpty {
            return "学习通同步失败：\(err)"
        }
        return nil
    }

    private func chaoxingBannerButton(_ bannerMessage: String) -> some View {
        Button {
            showingChaoxingSync = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: app.chaoxingAuthExpired ? "exclamationmark.triangle.fill" : "info.circle.fill")
                    .foregroundStyle(app.chaoxingAuthExpired ? .orange : .secondary)
                Text(bannerMessage)
                    .font(.footnote)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Spacer()
                Text("查看")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tint)
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var examEmptyStateView: some View {
        VStack(spacing: 12) {
            if hiddenOnlineExamCount > 0 {
                XIconBadge(systemName: "laptopcomputer", tint: CampusFeatureColors.exam, size: 52)
                Text("有 \(hiddenOnlineExamCount) 场线上考试未在此显示")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text("当前未开启「考试安排显示线上考试」，仅在日程与待办中展示。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    Button {
                        includeOnlineExamInNextExam = true
                        app.publishWidgetSnapshot()
                        Task {
                            await app.rescheduleNotifications()
                            await app.syncCalendarIfNeeded()
                        }
                    } label: {
                        emptyActionLabel("显示线上考试", systemImage: "eye")
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        showsAddExam = true
                    } label: {
                        emptyActionLabel("添加考试", systemImage: "plus")
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.top, 4)
            } else {
                XIconBadge(systemName: "calendar.badge.clock", tint: CampusFeatureColors.exam, size: 52)
                Text("还没有考试安排")
                    .font(.title3.weight(.semibold))
                Text(supportsOfficialExams
                     ? "学校排考后会出现在这里，也可点击右上角 + 添加四六级或线上考试"
                     : "可点击右上角 + 手动添加考试，或同步学习通自动获取线上考试")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    Button {
                        showsAddExam = true
                    } label: {
                        emptyActionLabel("添加考试", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)

                    if !supportsOfficialExams && !app.isDemoMode && !app.isChaoxingConnected {
                        Button {
                            showingChaoxingSync = true
                        } label: {
                            emptyActionLabel("同步学习通线上考试", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 28)
        .xCard(cornerRadius: XRadius.card)
    }

    private func emptyActionLabel(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
            Text(title)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var semesterMenu: some View {
        Menu {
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
        } label: {
            Image(systemName: "line.3.horizontal")
        }
        .accessibilityLabel("切换学期")
        .disabled(app.semesters.isEmpty || app.examsLoading)
    }

    private func sectionHeading(_ title: String, count: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text("\(count) 场").monospacedDigit()
        }
        .textCase(nil)
    }

    @ViewBuilder
    private func nextExamRow(_ item: ExamDisplayItem) -> some View {
        if let custom = item.scheduleItem {
            nextExamCard(item)
                .contentShape(RoundedRectangle(cornerRadius: XRadius.card, style: .continuous))
                .onTapGesture { editingCustomExam = custom }
                .contextMenu {
                    Button("删除", role: .destructive) {
                        app.deleteScheduleItem(id: custom.id)
                    }
                }
        } else {
            nextExamCard(item)
        }
    }

    private func nextExamCard(_ item: ExamDisplayItem) -> some View {
        let exam = item.exam
        let tint = CampusFeatureColors.exam

        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("下一场考试")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        if item.isCustom {
                            customExamTag(isOnline: item.isOnline)
                        }
                    }
                    Text(courseTitle(exam))
                        .font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if let custom = item.scheduleItem, custom.kind == .onlineExam {
                    DeadlineCheckButton(
                        isCompleted: custom.isCompleted,
                        tint: tint,
                        uncheckedTint: .secondary,
                        size: 24,
                        hitTarget: 48
                    ) {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            app.toggleScheduleItemCompleted(id: custom.id)
                        }
                    }
                } else {
                    XIconBadge(systemName: "calendar.badge.clock", tint: tint, size: 46)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(remainingText(for: item))
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .monospacedDigit()
                Text([dateText(exam.dateKey, format: "M月d日 EEEE"), exam.timeWithoutDate]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if !subtitle(for: exam).isEmpty {
                    Text(subtitle(for: exam)).font(.caption).foregroundStyle(.secondary)
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 24) {
                    locationField(item.isOnline ? "平台" : "考场", value: exam.room.isEmpty ? "待公布" : exam.room)
                    if !item.isOnline {
                        Spacer(minLength: 12)
                        locationField("座位号", value: exam.seat.isEmpty ? "待公布" : exam.seat, alignment: .trailing)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    locationField(item.isOnline ? "平台" : "考场", value: exam.room.isEmpty ? "待公布" : exam.room)
                    if !item.isOnline {
                        locationField("座位号", value: exam.seat.isEmpty ? "待公布" : exam.seat)
                    }
                }
            }
            if !exam.note.isEmpty {
                Text(exam.note).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .xCard(tint: tint, tintStrength: 0.11, cornerRadius: XRadius.card)
    }

    private func locationField(_ title: String, value: String, alignment: HorizontalAlignment = .leading) -> some View {
        VStack(alignment: alignment, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.medium))
                .monospacedDigit().fixedSize(horizontal: false, vertical: true)
        }
    }

    private func dateGroup(_ key: String, items: [ExamDisplayItem]) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(dateText(key, format: "M.dd")).font(.headline).monospacedDigit()
                Text(dateText(key, format: "EEE")).font(.caption).foregroundStyle(.secondary)
            }
            .frame(minWidth: 48, alignment: .leading)
            .accessibilityElement(children: .combine)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider() }
                    examInteractiveRow(item, countdown: index == 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func examInteractiveRow(_ item: ExamDisplayItem, pending: Bool = false, countdown: Bool = false) -> some View {
        if let custom = item.scheduleItem {
            HStack(alignment: .center, spacing: 10) {
                examDetails(item, pending: pending, countdown: countdown)
                    .contentShape(Rectangle())
                    .onTapGesture { editingCustomExam = custom }

                if custom.kind == .onlineExam {
                    DeadlineCheckButton(
                        isCompleted: custom.isCompleted,
                        tint: CampusFeatureColors.exam,
                        uncheckedTint: .secondary,
                        size: 20,
                        hitTarget: 28
                    ) {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            app.toggleScheduleItemCompleted(id: custom.id)
                        }
                    }
                }
            }
            .contextMenu {
                Button("删除", role: .destructive) {
                    app.deleteScheduleItem(id: custom.id)
                }
            }
        } else {
            examDetails(item, pending: pending, countdown: countdown)
        }
    }

    private func customExamTag(isOnline: Bool) -> some View {
        let tint: Color = isOnline ? .teal : CampusFeatureColors.exam
        return Text(isOnline ? "线上" : "自定义")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.14), in: Capsule())
    }

    private func courseTitle(_ exam: ExamRecord) -> String {
        exam.course.isEmpty ? (exam.name.isEmpty ? "考试" : exam.name) : exam.course
    }

    private func dateText(_ key: String, format: String) -> String {
        guard let date = Self.parser.date(from: key) else { return key }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    /// 空列表时给一点现场信息，方便判断是"真没考试"还是"没解析出来"
    @ViewBuilder
    private var debugSection: some View {
        let raw = EamsService.lastExamRaw
        let shell = EamsService.lastExamShellRaw
        let batchSummary = EamsService.lastExamBatchSummary
        if showDiagnostics {
            VStack(alignment: .leading, spacing: 10) {
                XCardHeader(
                    systemName: "wrench.and.screwdriver",
                    tint: .secondary,
                    title: "诊断",
                    showsChevron: false
                )

                Text("外壳 \(shell.count) 字符 · 考试表 \(raw.count) 字符")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                DiagnosticExportButton(filenamePrefix: "XATune-exam-diagnostics") {
                    """
                    ===== 考试诊断摘要 =====
                    版本: \(SettingsContent.versionText)
                    提交: \(BuildInfo.commit) (\(BuildInfo.builtAt))
                    学期: \(effectiveSemesterID.isEmpty ? "(空)" : effectiveSemesterID)
                    界面错误: \(app.examsError ?? "无")
                    界面提示: \(app.examsNotice ?? "无")
                    教务最后错误: \(EamsService.lastError.isEmpty ? "无" : EamsService.lastError)
                    CAS 最后错误: \(CASService.lastError.isEmpty ? "无" : CASService.lastError)
                    当前校园 Cookie: \(CASService.cookieSummary)

                    ===== 教务请求时间线 =====
                    \(EamsService.recentEventsSummary)

                    ===== 考试批次追踪 =====
                    \(batchSummary.isEmpty ? "(空)" : batchSummary)

                    ===== 外壳 stdExamTable.action =====
                    \(shell.isEmpty ? "(空)" : shell)

                    ===== 考试表 stdExamTable!examTable.action =====
                    \(raw.isEmpty ? "(空)" : raw)
                    """
                }

                if !raw.isEmpty {
                    Text(summary(of: raw))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                Text("可导出诊断文件给开发者排查页面解析问题。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .xCard(cornerRadius: XRadius.card)
        }
    }

    private func summary(of raw: String) -> String {
        var parts: [String] = []
        if raw.contains("pwdEncryptSalt") || raw.contains("authserver") { parts.append("像是登录页") }
        if raw.contains("gridtable") { parts.append("有 gridtable") }
        if raw.contains("<table") { parts.append("有表格") }
        if raw.contains("没有") && raw.contains("考试") { parts.append("页面里写了没有考试") }
        return parts.isEmpty ? "没看出明显特征" : parts.joined(separator: "、")
    }

    private func examDetails(_ item: ExamDisplayItem, pending: Bool = false, countdown: Bool = false) -> some View {
        let exam = item.exam
        return VStack(alignment: .leading, spacing: 7) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(courseTitle(exam))
                        .font(.body.weight(.medium))
                        .strikethrough(item.isCompleted)
                    if item.isCustom {
                        customExamTag(isOnline: item.isOnline)
                    }
                    Spacer(minLength: 0)
                    if countdown {
                        Text(remainingText(for: item)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(courseTitle(exam))
                            .font(.body.weight(.medium))
                            .strikethrough(item.isCompleted)
                        if item.isCustom {
                            customExamTag(isOnline: item.isOnline)
                        }
                    }
                    if countdown {
                        Text(remainingText(for: item)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            if !subtitle(for: exam).isEmpty {
                Text(subtitle(for: exam)).font(.caption).foregroundStyle(.secondary)
            }
            if !exam.timeWithoutDate.isEmpty {
                Text(exam.timeWithoutDate).font(.subheadline).monospacedDigit()
            } else if pending {
                Text("考试时间待公布").font(.caption).foregroundStyle(.secondary)
            }
            if item.isCustom {
                if !exam.room.isEmpty || !exam.seat.isEmpty {
                    HStack(spacing: 12) {
                        if !exam.room.isEmpty { Text(exam.room) }
                        if !exam.seat.isEmpty { Text("座位 \(exam.seat)") }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(exam.room.isEmpty ? "考场待公布" : exam.room)
                        Spacer(minLength: 0)
                        Text(exam.seat.isEmpty ? "座位待公布" : "座位 \(exam.seat)")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(exam.room.isEmpty ? "考场待公布" : exam.room)
                        Text(exam.seat.isEmpty ? "座位待公布" : "座位 \(exam.seat)")
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            if !exam.note.isEmpty {
                Text(exam.note).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// 课程序号在前、考试名称在后
    private func subtitle(for exam: ExamRecord) -> String {
        [exam.code, exam.name]
            .filter { !$0.isEmpty && $0 != exam.course && $0 != "自定义" && $0 != "线上考试" }
            .joined(separator: " · ")
    }

    /// 课程名右边的「还有几天」
    private func remainingText(for item: ExamDisplayItem) -> String {
        guard !item.isEnded(at: now),
              let days = item.daysUntil(from: now) else {
            return ""
        }
        if days == 1 { return "明天" }
        if days > 1 { return "\(days)天后" }
        if days == 0 { return "今天" }
        return ""
    }

    // MARK: - 学期菜单

    private func isYearOn(_ year: String) -> Binding<Bool> {
        Binding(
            get: { selectedYear == year },
            set: { on in
                guard on, year != selectedYear else { return }
                selectYear(year)
            }
        )
    }

    private func isTermOn(_ term: String) -> Binding<Bool> {
        Binding(
            get: { selectedTerm == term },
            set: { on in
                guard on, term != selectedTerm else { return }
                selectTerm(term)
            }
        )
    }

    private func selectYear(_ year: String) {
        let candidates = app.semesters.filter { $0.schoolYear == year }
        guard !candidates.isEmpty else { return }
        let target = candidates.first { $0.termName == selectedTerm }
            ?? candidates.min { $0.id < $1.id }
        guard let target else { return }
        select(target.id)
    }

    private func selectTerm(_ term: String) {
        let target = app.semesters.first { $0.schoolYear == selectedYear && $0.termName == term }
            ?? app.semesters.first { $0.termName == term }
        guard let target else { return }
        select(target.id)
    }

    private func select(_ id: String) {
        guard id != effectiveSemesterID else { return }
        semesterID = id
        showsCompleted = false
        app.exams = []
        app.examsNotice = nil
        Task { await app.refreshExams(semesterID: id) }
    }

    private static let parser: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}

#Preview {
    NavigationStack {
        ExamView()
            .environmentObject(AppState())
    }
}
