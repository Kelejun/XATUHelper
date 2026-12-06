import SwiftUI
import WebKit

struct XgYjView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case home = "首页"
        case score = "二课成绩"
        case activities = "活动"
        case mine = "我的"
        case waitSign = "待签到"

        var id: String { rawValue }
    }

    @ObservedObject private var service = XgYjService.shared
    @State private var selectedTab: Tab = .home
    @State private var searchText = ""

    @State private var summary: XgYjAchievementSummary?
    @State private var transcript: [XgYjTranscriptItem] = []
    @State private var activities: [XgYjActivityItem] = []
    @State private var myActivities: [XgYjActivityItem] = []
    @State private var waitSigns: [XgYjSignItem] = []

    @State private var isLoading = false
    @State private var errorText: String?
    @State private var webRoute: WebDestination?

    private struct WebDestination: Identifiable {
        let id = UUID()
        let title: String
        let url: String
    }

    var body: some View {
        Group {
            if !service.isConfigured {
                XgYjLoginView {
                    Task { await refreshCurrentTab(force: true) }
                }
            } else {
                contentBody
            }
        }
        .navigationTitle("西工印迹")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if service.isConfigured {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        webRoute = WebDestination(title: "西工印迹", url: XgYjConstants.homeURL)
                    } label: {
                        Text("原网页")
                            .font(.subheadline)
                    }

                    Menu {
                        Button {
                            Task { await refreshCurrentTab(force: true) }
                        } label: {
                            Label("刷新当前页", systemImage: "arrow.clockwise")
                        }
                        Button {
                            webRoute = WebDestination(title: "待签到", url: "https://win.9xueqi.com/#/waitSign")
                        } label: {
                            Label("网页签到页", systemImage: "qrcode.viewfinder")
                        }
                        Divider()
                        Button(role: .destructive) {
                            logoutXgYj()
                        } label: {
                            Label("退出西工印迹账号", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .sheet(item: $webRoute) { dest in
            WebSheet(
                title: dest.title,
                urlString: dest.url,
                localStorageSeed: service.localStorageSeed()
            )
        }
    }

    private var contentBody: some View {
        VStack(spacing: 0) {
            Picker("栏目", selection: $selectedTab) {
                ForEach(Tab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(.systemGroupedBackground))

            tabContent
        }
        .task(id: selectedTab) {
            await refreshCurrentTab(force: false)
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .home:
            homeList
        case .score:
            scoreList
        case .activities:
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                    TextField("搜索二课活动", text: $searchText)
                        .textFieldStyle(.plain)
                        .submitLabel(.search)
                        .onSubmit {
                            Task { await loadActivities() }
                        }
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .font(.subheadline)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .background(Color(.systemGroupedBackground))

                activityList
            }
            .onChange(of: searchText) { _, newValue in
                if newValue.isEmpty {
                    Task { await loadActivities() }
                }
            }
        case .mine:
            myActivityList
        case .waitSign:
            waitSignList
        }
    }

    private struct QuickModule: Identifiable {
        let id = UUID()
        let title: String
        let icon: String
        let color: Color
        let tab: Tab?
        let route: String?
    }

    private var quickModules: [QuickModule] {
        [
            QuickModule(title: "二课成绩", icon: "chart.bar.fill", color: .teal, tab: .score, route: nil),
            QuickModule(title: "活动广场", icon: "sparkles", color: .blue, tab: .activities, route: nil),
            QuickModule(title: "我的活动", icon: "person.text.rectangle", color: .indigo, tab: .mine, route: nil),
            QuickModule(title: "待签到", icon: "checkmark.seal.fill", color: .orange, tab: .waitSign, route: nil),
            QuickModule(title: "奖项申报", icon: "rosette", color: .pink, tab: nil, route: "https://win.9xueqi.com/#/service/declare"),
            QuickModule(title: "学生组织", icon: "person.3.fill", color: .purple, tab: nil, route: "https://win.9xueqi.com/#/service/organize"),
            QuickModule(title: "打卡", icon: "calendar.badge.checkmark", color: .green, tab: nil, route: "https://win.9xueqi.com/#/service/clock"),
            QuickModule(title: "问卷调查", icon: "list.clipboard.fill", color: .cyan, tab: nil, route: "https://win.9xueqi.com/#/questionList"),
            QuickModule(title: "学分置换", icon: "arrow.triangle.2.circlepath", color: .mint, tab: nil, route: "https://win.9xueqi.com/#/hourunitDisplaces"),
            QuickModule(title: "诚信分", icon: "shield.checkered", color: .brown, tab: nil, route: "https://win.9xueqi.com/#/honestValue"),
            QuickModule(title: "共建活动", icon: "building.2.fill", color: .blue, tab: nil, route: "https://win.9xueqi.com/#/service/community")
        ]
    }

    private var homeList: some View {
        List {
            if let errorText {
                errorBanner(errorText)
            }

            if let info = service.userInfo {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 38))
                            .foregroundStyle(.teal)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(info.name.isEmpty ? (service.account ?? "同学") : info.name)
                                .font(.headline)
                            let detail = [info.collegeName, info.majorName, info.grade].filter { !$0.isEmpty }.joined(separator: " · ")
                            if !detail.isEmpty {
                                Text(detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            if !waitSigns.isEmpty {
                Section("待签到提醒") {
                    ForEach(waitSigns.prefix(3)) { item in
                        NavigationLink {
                            XgYjActivityDetailView(
                                activityID: item.activityId.isEmpty ? item.id : item.activityId,
                                initialTitle: item.name
                            )
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name)
                                        .font(.subheadline.weight(.medium))
                                        .lineLimit(1)
                                    if !item.startTime.isEmpty {
                                        Text(item.startTime)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Text(item.signStatusText)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.orange)
                            }
                        }
                    }
                }
            }

            Section("常用功能") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 14) {
                    ForEach(quickModules) { module in
                        Button {
                            if let tab = module.tab {
                                selectedTab = tab
                            } else if let route = module.route {
                                webRoute = WebDestination(title: module.title, url: route)
                            }
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: module.icon)
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(module.color)
                                    .frame(width: 40, height: 40)
                                    .background(module.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                                Text(module.title)
                                    .font(.caption2)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                if activities.isEmpty {
                    if isLoading {
                        loadingRow("正在加载近期活动…")
                    } else {
                        Text("暂无近期活动")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(activities.prefix(5)) { item in
                        NavigationLink {
                            XgYjActivityDetailView(activityID: item.id, initialTitle: item.name)
                        } label: {
                            activityRow(item)
                        }
                    }
                    Button {
                        selectedTab = .activities
                    } label: {
                        HStack {
                            Text("查看全部活动")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            } header: {
                Text("近期活动")
            }
        }
        .refreshable {
            await loadHome()
        }
    }

    private var scoreList: some View {
        List {
            if let errorText {
                errorBanner(errorText)
            }

            if let info = service.userInfo {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 36))
                            .foregroundStyle(.teal)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(info.name.isEmpty ? (service.account ?? "同学") : info.name)
                                .font(.headline)
                            let detail = [info.collegeName, info.majorName, info.grade].filter { !$0.isEmpty }.joined(separator: " · ")
                            if !detail.isEmpty {
                                Text(detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Section {
                Label {
                    Text("毕业必修要求的是教务系统的「第二课堂（创新创业）学分」，而非西工印迹里的学分/学时。「西工印迹」是校团委用于记录二课活动、生成第二课堂成绩单及统计综测分的平台。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.teal)
                }
                .padding(.vertical, 2)
            }

            if let summary {
                let unit = service.userInfo?.effectiveHourUnit ?? "学时"
                Section("学分概览") {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("已获总\(unit)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(summary.totalScore)
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .foregroundStyle(.teal)
                        }
                        Spacer()
                        if !summary.requiredScore.isEmpty {
                            VStack(alignment: .trailing, spacing: 4) {
                                Text("各分类累计最低")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(summary.requiredScore)
                                    .font(.title3.weight(.semibold))
                            }
                        }
                    }
                    .padding(.vertical, 4)

                    if !transcript.isEmpty {
                        ForEach(transcript) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(item.classifyName)
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    if !item.statusText.isEmpty {
                                        Text(item.statusText)
                                            .font(.caption)
                                            .foregroundStyle(item.isQualified ? .green : .secondary)
                                    }
                                    Text(item.targetText.isEmpty ? item.earnedText : "\(item.earnedText) / \(item.targetText)")
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                if item.target > 0 {
                                    ProgressView(value: min(1.0, max(0.0, item.earned / item.target)))
                                        .tint(item.isQualified ? .green : .teal)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    } else {
                        ForEach(summary.modules) { module in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(module.name)
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text(module.targetText.isEmpty ? module.earnedText : "\(module.earnedText) / \(module.targetText)")
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                if module.target > 0 {
                                    ProgressView(value: min(1.0, max(0.0, module.earned / module.target)))
                                        .tint(module.earned >= module.target ? .green : .teal)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            } else if isLoading {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在加载二课成绩…").foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Button {
                    webRoute = WebDestination(title: "二课成绩单", url: "https://win.9xueqi.com/#/scoreReport")
                } label: {
                    HStack {
                        Label("在网页中查看完整成绩单", systemImage: "safari")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .refreshable {
            await loadScores()
        }
    }

    private var activityList: some View {
        List {
            if let errorText {
                errorBanner(errorText)
            }
            if activities.isEmpty {
                if isLoading {
                    loadingRow("正在加载活动列表…")
                } else {
                    ContentUnavailableView("暂无活动", systemImage: "calendar.badge.exclamationmark")
                }
            } else {
                ForEach(activities) { item in
                    NavigationLink {
                        XgYjActivityDetailView(activityID: item.id, initialTitle: item.name)
                    } label: {
                        activityRow(item)
                    }
                }
            }
        }
        .refreshable {
            await loadActivities()
        }
    }

    private var myActivityList: some View {
        List {
            if let errorText {
                errorBanner(errorText)
            }
            if myActivities.isEmpty {
                if isLoading {
                    loadingRow("正在加载我的活动…")
                } else {
                    ContentUnavailableView("还没有报名活动", systemImage: "tray")
                }
            } else {
                ForEach(myActivities) { item in
                    NavigationLink {
                        XgYjActivityDetailView(activityID: item.id, initialTitle: item.name)
                    } label: {
                        activityRow(item)
                    }
                }
            }
        }
        .refreshable {
            await loadMyActivities()
        }
    }

    private var waitSignList: some View {
        List {
            if let errorText {
                errorBanner(errorText)
            }
            if waitSigns.isEmpty {
                if isLoading {
                    loadingRow("正在检查待签到活动…")
                } else {
                    ContentUnavailableView("暂无待签到活动", systemImage: "checkmark.seal")
                }
            } else {
                ForEach(waitSigns) { item in
                    NavigationLink {
                        XgYjActivityDetailView(
                            activityID: item.activityId.isEmpty ? item.id : item.activityId,
                            initialTitle: item.name
                        )
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(item.name)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(2)
                                Spacer()
                                Text(item.signStatusText)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.orange)
                            }
                            if !item.startTime.isEmpty {
                                Text(item.startTime)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if !item.address.isEmpty {
                                Text(item.address)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .refreshable {
            await loadWaitSign()
        }
    }

    private func activityRow(_ item: XgYjActivityItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 8) {
                Text(item.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                Spacer(minLength: 4)
                if !item.statusLabel.isEmpty {
                    Text(item.statusLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(item.statusCode == 4 ? .green : .secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            (item.statusCode == 4 ? Color.green : Color.secondary).opacity(0.12),
                            in: Capsule()
                        )
                }
            }

            HStack(spacing: 10) {
                if !item.classifyName.isEmpty {
                    Text(item.classifyName)
                }
                if !item.hoursText.isEmpty {
                    Text("\(item.hoursText) \(service.userInfo?.effectiveHourUnit ?? "学时")")
                        .foregroundStyle(.teal)
                }
                if !item.organizerName.isEmpty {
                    Text(item.organizerName)
                        .lineLimit(1)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if !item.startTime.isEmpty || !item.address.isEmpty {
                let info = [item.startTime, item.address].filter { !$0.isEmpty }.joined(separator: " · ")
                Text(info)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    private func errorBanner(_ message: String) -> some View {
        Section {
            HStack {
                Label(message, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(.red)
                Spacer()
                Button("重试") {
                    Task { await refreshCurrentTab(force: true) }
                }
                .font(.footnote)
            }
        }
    }

    private func loadingRow(_ text: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text).foregroundStyle(.secondary)
        }
    }

    private func refreshCurrentTab(force: Bool) async {
        switch selectedTab {
        case .home:
            if force || activities.isEmpty {
                await loadHome()
            }
        case .score:
            if force || (summary == nil && transcript.isEmpty) {
                await loadScores()
            }
        case .activities:
            if force || activities.isEmpty {
                await loadActivities()
            }
        case .mine:
            if force || myActivities.isEmpty {
                await loadMyActivities()
            }
        case .waitSign:
            if force || waitSigns.isEmpty {
                await loadWaitSign()
            }
        }
    }

    private func loadHome() async {
        isLoading = true
        errorText = nil
        do {
            async let activitiesTask = service.fetchActivities(search: "")
            async let waitSignTask = service.fetchWaitSign()
            let (acts, signs) = try await (activitiesTask, waitSignTask)
            activities = acts.list
            waitSigns = signs.list
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func loadScores() async {
        isLoading = true
        errorText = nil
        do {
            async let summaryTask = service.fetchAchievement()
            async let transcriptTask = service.fetchTranscript()
            let (s, t) = try await (summaryTask, transcriptTask)
            summary = s
            transcript = t.list
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func loadActivities() async {
        isLoading = true
        errorText = nil
        do {
            activities = try await service.fetchActivities(search: searchText).list
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMyActivities() async {
        isLoading = true
        errorText = nil
        do {
            myActivities = try await service.fetchMyActivities().list
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func loadWaitSign() async {
        isLoading = true
        errorText = nil
        do {
            waitSigns = try await service.fetchWaitSign().list
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func logoutXgYj() {
        service.clearSession()
        summary = nil
        transcript = []
        activities = []
        myActivities = []
        waitSigns = []
        errorText = nil
        let store = WKWebsiteDataStore.default()
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            let targets = records.filter { $0.displayName.contains("9xueqi.com") }
            guard !targets.isEmpty else { return }
            store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: targets) {}
        }
    }
}

private struct XgYjLoginView: View {
    let onSuccess: () -> Void

    @State private var account = Preferences.studentID ?? ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var errorText: String?
    @State private var showsWebFallback = false

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("登录西工印迹（第二课堂）")
                        .font(.headline)
                    Text("西工印迹采用与统一身份验证不同的账号密码，请重新登录")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section("账号信息") {
                TextField("学号 / 账号", text: $account)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("第二课堂密码", text: $password)
            }

            if let errorText {
                Section {
                    Label(errorText, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button {
                    Task { await submit() }
                } label: {
                    if isSubmitting {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("登录").frame(maxWidth: .infinity)
                    }
                }
                .disabled(isSubmitting || account.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
            }

            Section {
                Button("直接打开网页版西工印迹") {
                    showsWebFallback = true
                }
                .foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showsWebFallback) {
            WebSheet(
                title: "西工印迹",
                urlString: "https://win.9xueqi.com/#/login",
                localStorageSeed: [
                    "schoolId": XgYjConstants.schoolId,
                    "schoolName": XgYjConstants.schoolName,
                    "schoologo": XgYjConstants.schoolLogo,
                    "appWebsiteNavTitle": "第二课堂",
                    "systemName": ""
                ]
            )
        }
    }

    private func submit() async {
        isSubmitting = true
        errorText = nil
        defer { isSubmitting = false }
        do {
            _ = try await XgYjService.shared.login(account: account, password: password)
            onSuccess()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
