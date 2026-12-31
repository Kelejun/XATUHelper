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
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            XAmbientTopGlow(height: 180)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 账号 Hero 卡
                    accountCard

                    // 公告卡
                    announcementCard

                    // 通用卡
                    generalCard

                    // App 信息卡
                    appInfoCard

                    // 诊断卡
                    if !app.isStandaloneMode {
                        DiagnosticsSettingsSections()
                    }
                }
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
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
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(SettingsAnnouncementBlocker())
    }

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            if app.isStandaloneMode {
                HStack(spacing: 14) {
                    XIconBadge(systemName: "calendar", tint: .accentColor, size: 46)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("通用课表模式")
                            .font(.title3.weight(.semibold))
                        Text(standaloneAccountSubtitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider().opacity(0.65)
                Button {
                    app.leaveStandaloneMode()
                    dismiss()
                } label: {
                    Text("切换到西安工大登录")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.bordered)
            } else {
                HStack(spacing: 14) {
                    XIconBadge(systemName: "person.fill", tint: .accentColor, size: 46)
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
                Divider().opacity(0.65)
                if app.isGraduateMode {
                    Button {
                        app.requestGraduateCASBind()
                    } label: {
                        settingsRow(
                            "统一身份认证",
                            systemImage: "person.badge.shield.checkmark.fill",
                            tint: .blue,
                            trailing: app.isGraduateCASBound ? "已绑定" : "未绑定",
                            trailingColor: app.isGraduateCASBound ? .green : .secondary
                        )
                    }
                    .buttonStyle(.plain)
                    Divider().opacity(0.65)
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
        }
        .padding(20)
        .xCard(tint: .accentColor, tintStrength: 0.09, cornerRadius: XRadius.card)
    }

    private var announcementCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            XCardHeader(
                systemName: "megaphone.fill",
                tint: .orange,
                title: "公告",
                showsChevron: false
            )

            VStack(spacing: 0) {
                if let latest = announcements.latest {
                    Button { selectedAnnouncement = latest } label: {
                        HStack(spacing: 12) {
                            XIconBadge(systemName: "megaphone.fill", tint: .orange, size: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("最新公告")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(latest.announcement.title)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    settingsRow(
                        "最新公告",
                        systemImage: "megaphone.fill",
                        tint: .orange,
                        trailing: "暂无公告",
                        showsChevron: false
                    )
                }

                Divider()
                    .opacity(0.65)
                    .padding(.vertical, 10)

                NavigationLink {
                    AnnouncementHistoryView()
                } label: {
                    settingsRow(
                        "历史公告",
                        systemImage: "archivebox.fill",
                        tint: .secondary,
                        trailing: "\(announcements.history.count)"
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .xCard(cornerRadius: XRadius.card)
    }

    private var generalCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            XCardHeader(
                systemName: "slider.horizontal.3",
                tint: .accentColor,
                title: "通用",
                showsChevron: false
            )

            VStack(spacing: 0) {
                if !app.isDemoMode {
                    if !app.isStandaloneMode {
                        NavigationLink {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 14) {
                                    ElectricityRefreshSettingsSection(asCard: true)
                                    VStack(alignment: .leading, spacing: 12) {
                                        XCardHeader(systemName: "graduationcap.fill", tint: .blue, title: "教务信息", showsChevron: false)
                                        Toggle("降低教务信息更新频率", isOn: $reducedAcademicRefresh)
                                    }
                                    .padding(18)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .xCard(tint: .blue, tintStrength: 0.06, cornerRadius: XRadius.card)
                                }
                                .padding(.horizontal, 20)
                                .padding(.top, 12)
                                .padding(.bottom, 24)
                                .frame(maxWidth: 720)
                                .frame(maxWidth: .infinity)
                            }
                            .background {
                                ZStack(alignment: .top) {
                                    Color(.systemGroupedBackground).ignoresSafeArea()
                                    XAmbientTopGlow(color: .orange, secondaryColor: .blue, height: 180)
                                }
                            }
                            .navigationTitle("信息更新")
                            .navigationBarTitleDisplayMode(.inline)
                        } label: {
                            settingsRow("信息更新", systemImage: "arrow.clockwise.circle.fill", tint: .blue)
                        }
                        .buttonStyle(.plain)
                        Divider().opacity(0.65).padding(.vertical, 10)
                    }

                    NavigationLink {
                        ReminderSettingsContent()
                    } label: {
                        settingsRow("提醒", systemImage: "bell.badge.fill", tint: .red)
                    }
                    .buttonStyle(.plain)
                    Divider().opacity(0.65).padding(.vertical, 10)

                    NavigationLink {
                        CourseActivitySettingsContent()
                    } label: {
                        settingsRow("实时活动与灵动岛", systemImage: "platter.filled.top.and.arrow.up.iphone", tint: .indigo)
                    }
                    .buttonStyle(.plain)
                    Divider().opacity(0.65).padding(.vertical, 10)

                    NavigationLink {
                        SiriShortcutsSettingsView()
                    } label: {
                        settingsRow("Siri 与快捷指令", systemImage: "square.stack.3d.up.fill", tint: .purple)
                    }
                    .buttonStyle(.plain)
                    Divider().opacity(0.65).padding(.vertical, 10)
                }

                NavigationLink {
                    HomeCardSettingsView()
                } label: {
                    settingsRow("首页卡片", systemImage: "square.grid.2x2.fill", tint: .blue)
                }
                .buttonStyle(.plain)
                Divider().opacity(0.65).padding(.vertical, 10)

                NavigationLink {
                    TimetableSettingsContent()
                } label: {
                    settingsRow("课程表", systemImage: "calendar", tint: .blue)
                }
                .buttonStyle(.plain)
                Divider().opacity(0.65).padding(.vertical, 10)

                NavigationLink {
                    ScheduleSettingsContent()
                } label: {
                    settingsRow("日程与待办", systemImage: "calendar.day.timeline.left", tint: .teal)
                }
                .buttonStyle(.plain)

                if !app.isDemoMode {
                    Divider().opacity(0.65).padding(.vertical, 10)

                    NavigationLink {
                        ChaoxingSyncView()
                    } label: {
                        settingsRow(
                            "学习通同步",
                            systemImage: "arrow.triangle.2.circlepath.icloud.fill",
                            tint: .teal,
                            trailing: chaoxingStatusSummary,
                            trailingColor: app.chaoxingAuthExpired ? .orange : (app.isChaoxingConnected ? .teal : .secondary)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .xCard(cornerRadius: XRadius.card)
    }

    private var appInfoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 12) {
                XCardHeader(
                    systemName: "app.badge.fill",
                    tint: .blue,
                    title: "App",
                    showsChevron: false
                )

                VStack(spacing: 0) {
                    Button {
                        versionTapCount += 1
                        if versionTapCount >= 5 {
                            withAnimation {
                                showCheckinLocation.toggle()
                            }
                            versionTapCount = 0
                        }
                    } label: {
                        settingsRow(
                            "版本",
                            systemImage: "info.circle.fill",
                            tint: .blue,
                            trailing: Self.versionText,
                            showsChevron: false
                        )
                    }
                    .buttonStyle(.plain)

                    Divider().opacity(0.65).padding(.vertical, 10)

                    Button {
                        showsWhatsNew = true
                    } label: {
                        settingsRow("更新日志", systemImage: "sparkles", tint: .blue)
                    }
                    .buttonStyle(.plain)

                    Divider().opacity(0.65).padding(.vertical, 10)

                    NavigationLink {
                        PrivacyPolicyView()
                    } label: {
                        settingsRow("隐私政策", systemImage: "hand.raised.fill", tint: .blue)
                    }
                    .buttonStyle(.plain)

                    Divider().opacity(0.65).padding(.vertical, 10)

                    NavigationLink {
                        OpenSourceLicensesView()
                    } label: {
                        settingsRow("开源许可与致谢", systemImage: "doc.text.fill", tint: .secondary)
                    }
                    .buttonStyle(.plain)

                    Divider().opacity(0.65).padding(.vertical, 10)

                    NavigationLink {
                        SupportView()
                    } label: {
                        settingsRow("赞助支持", systemImage: "heart.fill", tint: .pink)
                    }
                    .buttonStyle(.plain)

                    Divider().opacity(0.65).padding(.vertical, 10)

                    Link(destination: URL(string: "https://qm.qq.com/q/k1mGynJlrW")!) {
                        settingsRow(
                            "加入QQ交流群",
                            systemImage: "bubble.left.and.bubble.right.fill",
                            tint: .cyan,
                            trailing: "934935585",
                            showsChevron: false
                        )
                    }

                    Divider().opacity(0.65).padding(.vertical, 10)

                    Link(destination: URL(string: "https://github.com/Kelejun/XATUHelper")!) {
                        settingsRow(
                            "GitHub 仓库",
                            systemImage: "chevron.left.forwardslash.chevron.right",
                            tint: .primary,
                            trailing: "Kelejun/XATUHelper",
                            showsChevron: false
                        )
                    }

                    Divider().opacity(0.65).padding(.vertical, 10)

                    settingsRow(
                        "备案号",
                        systemImage: "checkmark.shield.fill",
                        tint: .green,
                        trailing: "粤ICP备2026181989号-1A",
                        showsChevron: false
                    )
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .xCard(cornerRadius: XRadius.card)

            if !BuildInfo.builtAt.isEmpty {
                Text("构建于 \(BuildInfo.builtAt)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
            }
        }
    }

    private func settingsRow(
        _ title: String,
        systemImage: String,
        tint: Color,
        trailing: String? = nil,
        trailingColor: Color = .secondary,
        showsChevron: Bool = true
    ) -> some View {
        HStack(spacing: 12) {
            XIconBadge(systemName: systemImage, tint: tint, size: 30)
            Text(title)
                .font(.body)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            if let trailing {
                Text(trailing)
                    .font(.subheadline)
                    .foregroundStyle(trailingColor)
                    .lineLimit(1)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .contentShape(Rectangle())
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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    XCardHeader(systemName: "eye.fill", tint: .teal, title: "显示", showsChevron: false)
                    Toggle("考试安排显示线上考试", isOn: $includeOnlineExamInNextExam)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .xCard(tint: .teal, tintStrength: 0.06, cornerRadius: XRadius.card)

                if !app.isDemoMode {
                    ScheduleCalendarSyncSettingsSection(asCard: true)
                    ReminderSyncSettingsSection(asCard: true)
                    NavigationLink {
                        ReminderSettingsContent()
                    } label: {
                        HStack(spacing: 12) {
                            XIconBadge(systemName: "bell.badge.fill", tint: .red, size: 30)
                            Text("提醒")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .xCard(cornerRadius: XRadius.card)
                    }
                    .buttonStyle(XCardPressStyle())
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground).ignoresSafeArea()
                XAmbientTopGlow(color: .teal, secondaryColor: .blue, height: 180)
            }
        }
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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ClassNotificationSection(asCard: true)
                ExamNotificationSection(asCard: true)
                DDLNotificationSection(asCard: true)
                ScheduleEventNotificationSection(asCard: true)
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground).ignoresSafeArea()
                XAmbientTopGlow(color: .orange, secondaryColor: .pink, height: 180)
            }
        }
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
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 12) {
                    XCardHeader(
                        systemName: "stethoscope",
                        tint: .orange,
                        title: "诊断",
                        showsChevron: false
                    )

                    Toggle(isOn: $showDiagnostics) {
                        HStack(spacing: 12) {
                            XIconBadge(systemName: "stethoscope", tint: .orange, size: 30)
                            Text("显示诊断数据")
                                .font(.body)
                        }
                    }

                    if showDiagnostics {
                        Divider().opacity(0.65)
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
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
                .xCard(cornerRadius: XRadius.card)

                Text("如果出现解析问题，可导出诊断文件给开发者处理")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
            }

            if showCheckinLocation && !app.isGraduateMode {
                NavigationLink {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            CheckinLocationSettingsSection(asCard: true)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                        .padding(.bottom, 24)
                        .frame(maxWidth: 720)
                        .frame(maxWidth: .infinity)
                    }
                    .background {
                        ZStack(alignment: .top) {
                            Color(.systemGroupedBackground).ignoresSafeArea()
                            XAmbientTopGlow(color: .pink, secondaryColor: .blue, height: 180)
                        }
                    }
                    .navigationTitle("签到位置")
                    .navigationBarTitleDisplayMode(.inline)
                } label: {
                    HStack(spacing: 12) {
                        XIconBadge(systemName: "location.fill", tint: .blue, size: 30)
                        Text("签到位置设置")
                            .font(.body)
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .xCard(cornerRadius: XRadius.card)
                }
                .buttonStyle(XCardPressStyle())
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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    XCardHeader(systemName: "eye.fill", tint: .blue, title: "显示", showsChevron: false)
                    Toggle("隐藏周末", isOn: $hideWeekend)
                    if !app.isStandaloneMode {
                        Toggle("隐藏线上等课程", isOn: $hideRemoteCourses)
                    }
                    if let fetchedAt = app.fetchedAt {
                        HStack {
                            Text("上次更新")
                            Spacer()
                            Text(fetchedAt.formatted(date: .abbreviated, time: .shortened))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .xCard(tint: .blue, tintStrength: 0.06, cornerRadius: XRadius.card)

                if app.isStandaloneMode {
                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(systemName: "clock.fill", tint: .indigo, title: "作息与学期", showsChevron: false)
                        NavigationLink {
                            PeriodScheduleEditorView()
                        } label: {
                            HStack {
                                Text("作息时间")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("\(app.periodSchedule.periodCount) 节")
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().opacity(0.6)
                        NavigationLink {
                            StandaloneSemesterManagerView()
                        } label: {
                            HStack {
                                Text("学期管理")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text(app.semesterName)
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(tint: .indigo, tintStrength: 0.06, cornerRadius: XRadius.card)
                }

                if !app.isDemoMode {
                    CalendarSyncSettingsSection(asCard: true)
                    NavigationLink {
                        ReminderSettingsContent()
                    } label: {
                        HStack(spacing: 12) {
                            XIconBadge(systemName: "bell.badge.fill", tint: .red, size: 30)
                            Text("提醒")
                                .font(.body)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 14)
                        .xCard(cornerRadius: XRadius.card)
                    }
                    .buttonStyle(XCardPressStyle())
                }

                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(systemName: "calendar.badge.exclamationmark", tint: .cyan, title: "周次校正", showsChevron: false)
                        HStack {
                            Text("现在实际是第几周")
                            Spacer()
                            Picker("现在实际是第几周", selection: $draftWeek) {
                                ForEach(Self.weekRange, id: \.self) { value in
                                    Text("第 \(value) 周").tag(value)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }
                        Button("按这个周次校正") {
                            app.calibrate(currentWeek: draftWeek)
                            dismiss()
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(tint: .cyan, tintStrength: 0.06, cornerRadius: XRadius.card)
                    Text(app.isStandaloneMode ? "如果当前周次与实际不符，在这里改一次就行。" : "学校校历如果和默认的不一样，在这里改一次就行。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground).ignoresSafeArea()
                XAmbientTopGlow(color: .blue, secondaryColor: .cyan, height: 180)
            }
        }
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
