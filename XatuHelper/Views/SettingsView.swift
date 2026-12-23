import SwiftUI
import UIKit

struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SettingsContent()
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel("关闭")
                    }
                }
        }
        .modifier(SettingsAnnouncementBlocker())
    }
}

struct SettingsContent: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @AppStorage(CheckinLocationSettings.revealedKey) private var showCheckinLocation = false
    @AppStorage(AcademicRefreshSettings.reducedKey) private var reducedAcademicRefresh = false
    @State private var versionTapCount = 0
    @State private var showsWhatsNew = false
    @EnvironmentObject private var announcements: AnnouncementCenter
    @State private var selectedAnnouncement: ReceivedAnnouncement?

    static var versionText: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        let commit = BuildInfo.commit.isEmpty || BuildInfo.commit == "dev" ? build : BuildInfo.commit
        return "\(short)（\(commit)）"
    }

    var body: some View {
        Form {
            Section("账号") {
                if app.isStandaloneMode {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 16) {
                            Image(systemName: "calendar.circle.fill")
                                .font(.largeTitle)
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("通用课表模式")
                                    .font(.title3.weight(.semibold))
                                Text(standaloneAccountSubtitle)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Divider()
                        Button {
                            app.leaveStandaloneMode()
                            dismiss()
                        } label: {
                            Text("切换到西安工大登录")
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.vertical, 8)
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(spacing: 16) {
                            Image(systemName: "person.crop.circle.fill")
                                .font(.largeTitle)
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(accountName)
                                    .font(.title3.weight(.semibold))
                                Text("学号：\(app.studentID.isEmpty ? "—" : app.studentID)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Divider()
                        if app.isGraduateMode {
                            Button {
                                app.requestGraduateCASBind()
                            } label: {
                                LabeledContent {
                                    Text(app.isGraduateCASBound ? "已绑定" : "未绑定")
                                        .foregroundStyle(app.isGraduateCASBound ? .green : .secondary)
                                } label: {
                                    settingsLabel("统一身份认证", systemImage: "person.badge.shield.checkmark.fill", tint: .blue)
                                }
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                        Button(role: .destructive) {
                            app.logout()
                            dismiss()
                        } label: {
                            Text("退出登录")
                                .frame(maxWidth: .infinity, minHeight: 32)
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                    }
                    .padding(.vertical, 8)
                }
            }

            AnnouncementSettingsSection { selectedAnnouncement = $0 }

            Section("通用") {
                if !app.isDemoMode {
                    if !app.isStandaloneMode {
                        NavigationLink {
                            Form {
                                ElectricityRefreshSettingsSection()
                                Section("教务信息") {
                                    Toggle("降低教务信息更新频率", isOn: $reducedAcademicRefresh)
                                }
                            }
                            .formStyle(.grouped)
                            .navigationTitle("信息更新")
                            .navigationBarTitleDisplayMode(.inline)
                        } label: {
                            settingsLabel("信息更新", systemImage: "arrow.clockwise.circle.fill", tint: .blue)
                        }
                    }
                    NavigationLink {
                        ReminderSettingsContent()
                    } label: {
                        settingsLabel("提醒", systemImage: "bell.badge.fill", tint: .red)
                    }
                    NavigationLink {
                        Form { CourseActivitySettingsSection() }
                            .formStyle(.grouped)
                            .navigationTitle("实时活动与灵动岛")
                            .withReminderPreviewData()
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        settingsLabel("实时活动与灵动岛", systemImage: "platter.filled.top.and.arrow.up.iphone", tint: .indigo)
                    }
                    NavigationLink {
                        SiriShortcutsSettingsView()
                    } label: {
                        settingsLabel("Siri 与快捷指令", systemImage: "square.stack.3d.up.fill", tint: .purple)
                    }
                }
                NavigationLink {
                    TimetableSettingsContent()
                } label: {
                    settingsLabel("课程表", systemImage: "calendar", tint: .blue)
                }
                NavigationLink {
                    ScheduleSettingsContent()
                } label: {
                    settingsLabel("日程与待办", systemImage: "calendar.day.timeline.left", tint: .teal)
                }
                if !app.isDemoMode {
                    NavigationLink {
                        ChaoxingSyncView()
                    } label: {
                        LabeledContent {
                            Text(chaoxingStatusSummary)
                                .foregroundStyle(app.chaoxingAuthExpired ? .orange : (app.isChaoxingConnected ? .teal : .secondary))
                        } label: {
                            settingsLabel("学习通同步", systemImage: "arrow.triangle.2.circlepath.icloud.fill", tint: .teal)
                        }
                    }
                }
            }

            Section {
                Button {
                    versionTapCount += 1
                    if versionTapCount >= 5 {
                        withAnimation {
                            showCheckinLocation.toggle()
                        }
                        versionTapCount = 0
                    }
                } label: {
                    LabeledContent {
                        Text(Self.versionText)
                    } label: {
                        settingsLabel("版本", systemImage: "info.circle.fill", tint: .blue)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Button {
                    showsWhatsNew = true
                } label: {
                    LabeledContent {
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    } label: {
                        settingsLabel("更新日志", systemImage: "sparkles", tint: .blue)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                PrivacyPolicyLink(showsIcon: true)
                OpenSourceLicensesLink(showsIcon: true)
                NavigationLink {
                    SupportView()
                } label: {
                    settingsLabel("赞助支持", systemImage: "heart.fill", tint: .pink)
                }
                Link(destination: URL(string: "https://qm.qq.com/q/k1mGynJlrW")!) {
                    LabeledContent {
                        Text("934935585")
                            .foregroundStyle(.secondary)
                    } label: {
                        settingsLabel("加入QQ交流群", systemImage: "bubble.left.and.bubble.right.fill", tint: .cyan)
                    }
                }
                Link(destination: URL(string: "https://github.com/Kelejun/XATUHelper")!) {
                    LabeledContent {
                        Text("Kelejun/XATUHelper")
                    } label: {
                        settingsLabel("GitHub 仓库", systemImage: "chevron.left.forwardslash.chevron.right", tint: .primary)
                    }
                }
                LabeledContent {
                    Text("粤ICP备2026181989号-1A")
                } label: {
                    settingsLabel("备案号", systemImage: "checkmark.shield.fill", tint: .green)
                }
            } header: {
                Text("App")
            } footer: {
                if !BuildInfo.builtAt.isEmpty {
                    Text("构建于 \(BuildInfo.builtAt)")
                }
            }

            if !app.isStandaloneMode {
                DiagnosticsSettingsSections()
            }
        }
        .sheet(item: $selectedAnnouncement) { record in
            AnnouncementDetailView(announcement: record.announcement, receivedAt: record.receivedAt) {
                announcements.acknowledge(record)
                selectedAnnouncement = nil
            }
        }
        .sheet(isPresented: $showsWhatsNew) {
            WhatsNewSheet(onContinue: {})
        }
        .task {
            if !app.isStandaloneMode,
               !app.isGraduateMode,
               app.plan.studentName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               app.isLoggedIn, !app.isDemoMode, AcademicRefreshSettings.reduced {
                await app.refreshPlan()
            }
        }
        .formStyle(.grouped)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(SettingsAnnouncementBlocker())
    }

    private var standaloneAccountSubtitle: String {
        if let school = app.standaloneSchoolName, !school.isEmpty {
            return "\(school) · 纯本地存储"
        }
        return "纯本地存储，未登录校园账号"
    }

    private var accountName: String {
        if app.isGraduateMode {
            return "研究生账号"
        }
        let name = app.plan.studentName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "未获取姓名" : name
    }

    private var chaoxingStatusSummary: String {
        if app.chaoxingAuthExpired { return "已失效" }
        if app.isChaoxingConnected { return "已连接" }
        return "未连接"
    }

    private func settingsLabel(_ title: String, systemImage: String, tint: Color) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
        }
    }
}

struct ScheduleSettingsContent: View {
    @EnvironmentObject private var app: AppState
    @AppStorage(ScheduleDisplaySettings.includeOnlineExamInNextExamKey) private var includeOnlineExamInNextExam = false

    var body: some View {
        Form {
            Section("显示") {
                Toggle("考试安排显示线上考试", isOn: $includeOnlineExamInNextExam)
            }

            if !app.isDemoMode {
                ScheduleCalendarSyncSettingsSection()
                ReminderSyncSettingsSection()
                Section {
                    NavigationLink {
                        ReminderSettingsContent()
                    } label: {
                        Text("提醒")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("日程与待办")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: includeOnlineExamInNextExam) { _, _ in
            app.publishWidgetSnapshot()
            Task {
                await app.rescheduleNotifications()
                await app.syncCalendarIfNeeded()
            }
        }
    }
}

private struct ReminderSettingsContent: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        Form {
            ClassNotificationSection()
            ExamNotificationSection()
            DDLNotificationSection()
            ScheduleEventNotificationSection()
        }
        .formStyle(.grouped)
        .navigationTitle("提醒")
        .withReminderPreviewData()
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct DiagnosticsSettingsSections: View {
    @EnvironmentObject private var app: AppState
    @AppStorage("showDiagnostics") private var showDiagnostics = false
    @AppStorage(CheckinLocationSettings.revealedKey) private var showCheckinLocation = false

    private var runtimeHeader: String {
        let mode = app.isGraduateMode ? "研究生" : (app.isStandaloneMode ? "通用课表" : "本科生")
        let current = app.currentSemesterID.isEmpty ? "(空)" : app.currentSemesterID
        let selected = app.selectedSemesterID.isEmpty ? "(空)" : app.selectedSemesterID
        let reduced = AcademicRefreshSettings.reduced ? "是" : "否"
        let freeError = FreeClassroomService.lastError.isEmpty ? "无" : FreeClassroomService.lastError
        return """
        ===== 运行环境与错误汇总 =====
        时间: \(Date())
        版本: \(SettingsContent.versionText)
        提交: \(BuildInfo.commit) (\(BuildInfo.builtAt))
        模式: \(mode)
        当前学期 / 选中学期: \(current) / \(selected)
        节能刷新: \(reduced)
        课表错误: \(app.errorMessage ?? "无")
        考试错误: \(app.examsError ?? "无")
        成绩错误: \(app.gradesError ?? "无")
        培养计划错误: \(app.planError ?? "无")
        空闲教室最后错误: \(freeError)
        """
    }

    var body: some View {
        Group {
            Section {
                Toggle(isOn: $showDiagnostics) {
                    Label {
                        Text("显示诊断数据")
                    } icon: {
                        Image(systemName: "stethoscope")
                            .foregroundStyle(.orange)
                    }
                }
                if showDiagnostics {
                    DiagnosticExportButton {
                        if app.isGraduateMode {
                            return """
                            ===== XATune 研究生端诊断数据 =====
                            \(runtimeHeader)
                            研究生最后一次错误: \(GraduateService.lastError.isEmpty ? "无" : GraduateService.lastError)

                            \(CASService.diagnosticDump)

                            ===== 课表 kbcx_xs.aspx =====
                            \(GraduateService.lastTimetableRaw.isEmpty ? "(空)" : String(GraduateService.lastTimetableRaw.prefix(30000)))

                            ===== 成绩 xskccjcx.aspx =====
                            \(GraduateService.lastGradeRaw.isEmpty ? "(空)" : String(GraduateService.lastGradeRaw.prefix(30000)))
                            """
                        }
                        let freeHTML = FreeClassroomService.lastRawHTML.isEmpty
                            ? "(空)"
                            : String(FreeClassroomService.lastRawHTML.prefix(12000))
                        return """
                        \(runtimeHeader)

                        \(EamsService.diagnosticDump)

                        ===== 空闲教室 free.action / free!search.action =====
                        最后一次错误: \(FreeClassroomService.lastError.isEmpty ? "无" : FreeClassroomService.lastError)
                        \(freeHTML)
                        """
                    }
                }
            } header: {
                Text("诊断")
            } footer: {
                Text("如果出现解析问题，可导出诊断文件给开发者处理")
            }

            if showCheckinLocation && !app.isGraduateMode {
                CheckinLocationSettingsSection()
            }
        }
    }
}

struct TimetableSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            TimetableSettingsContent()
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel("关闭")
                    }
                }
        }
        .modifier(SettingsAnnouncementBlocker())
    }
}

struct TimetableSettingsContent: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var draftWeek = 1
    @AppStorage("hideWeekend") private var hideWeekend = false
    @AppStorage(TimetableDisplaySettings.hideRemoteCoursesKey) private var hideRemoteCourses = true

    private static let weekRange = TimetableDates.weeks

    var body: some View {
        Form {
            Section("显示") {
                Toggle("隐藏周末", isOn: $hideWeekend)
                if !app.isStandaloneMode {
                    Toggle("隐藏线上等课程", isOn: $hideRemoteCourses)
                }
                if let fetchedAt = app.fetchedAt {
                    LabeledContent(
                        "上次更新",
                        value: fetchedAt.formatted(date: .abbreviated, time: .shortened)
                    )
                }
            }

            if app.isStandaloneMode {
                Section("作息与学期") {
                    NavigationLink {
                        PeriodScheduleEditorView()
                    } label: {
                        LabeledContent("作息时间", value: "\(app.periodSchedule.periodCount) 节")
                    }
                    NavigationLink {
                        StandaloneSemesterManagerView()
                    } label: {
                        LabeledContent("学期管理", value: app.semesterName)
                    }
                }
            }

            if !app.isDemoMode {
                CalendarSyncSettingsSection()
                Section {
                    NavigationLink {
                        ReminderSettingsContent()
                    } label: {
                        Text("提醒")
                    }
                }
            }

            Section {
                Picker("现在实际是第几周", selection: $draftWeek) {
                    ForEach(Self.weekRange, id: \.self) { value in
                        Text("第 \(value) 周").tag(value)
                    }
                }
                Button("按这个周次校正") {
                    app.calibrate(currentWeek: draftWeek)
                    dismiss()
                }
            } header: {
                Text("周次校正")
            } footer: {
                Text(app.isStandaloneMode ? "如果当前周次与实际不符，在这里改一次就行。" : "学校校历如果和默认的不一样，在这里改一次就行。")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("课程表设置")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            draftWeek = app.currentWeek
        }
        .onChange(of: hideRemoteCourses) { _, hidden in
            app.publishWidgetSnapshot()
            if !hidden, app.needsRefreshForHiddenCourses {
                Task { await app.refreshHiddenCoursesIfNeeded() }
            }
        }
    }
}

// 在导航容器上保留阻止标识，进入子页面时继续延后自动公告。
private struct SettingsAnnouncementBlocker: ViewModifier {
    @EnvironmentObject private var announcements: AnnouncementCenter
    @State private var blocker = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { announcements.presentationBlockers.insert(blocker) }
            .onDisappear { announcements.presentationBlockers.remove(blocker) }
    }
}
