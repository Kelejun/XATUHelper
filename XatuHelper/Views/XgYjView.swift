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
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .teal, secondaryColor: .mint, height: 220)

            Group {
                if !service.isConfigured {
                    XgYjLoginView {
                        Task { await refreshCurrentTab(force: true) }
                    }
                } else {
                    contentBody
                }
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
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)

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
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .xCard(cornerRadius: XRadius.callout)
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)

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
        ScrollView {
            LazyVStack(spacing: 14) {
                if let errorText {
                    errorBanner(errorText)
                }

                if let info = service.userInfo {
                    userProfileCard(info)
                }

                if !waitSigns.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Button {
                            selectedTab = .waitSign
                        } label: {
                            XCardHeader(
                                systemName: "checkmark.seal.fill",
                                tint: .orange,
                                title: "待签到提醒",
                                trailing: "\(waitSigns.count) 项",
                                showsChevron: true
                            )
                        }
                        .buttonStyle(.plain)

                        VStack(spacing: 0) {
                            let preview = Array(waitSigns.prefix(3))
                            ForEach(Array(preview.enumerated()), id: \.element.id) { index, item in
                                NavigationLink {
                                    XgYjActivityDetailView(
                                        activityID: item.activityId.isEmpty ? item.id : item.activityId,
                                        initialTitle: item.name
                                    )
                                } label: {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.name)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            if !item.startTime.isEmpty {
                                                Text(item.startTime)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .monospacedDigit()
                                            }
                                        }
                                        Spacer(minLength: 8)
                                        Text(item.signStatusText)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.orange)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color.orange.opacity(0.12), in: Capsule())
                                            .fixedSize(horizontal: true, vertical: false)
                                    }
                                    .padding(.vertical, 10)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if index < preview.count - 1 {
                                    Divider()
                                }
                            }
                        }
                    }
                    .padding(20)
                    .xCard(tint: .orange, tintStrength: 0.10)
                }

                VStack(alignment: .leading, spacing: 14) {
                    XCardHeader(systemName: "square.grid.2x2.fill", tint: .teal, title: "常用功能", showsChevron: false)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 14) {
                        ForEach(quickModules) { module in
                            Button {
                                if let tab = module.tab {
                                    selectedTab = tab
                                } else if let route = module.route {
                                    webRoute = WebDestination(title: module.title, url: route)
                                }
                            } label: {
                                VStack(spacing: 7) {
                                    XIconBadge(systemName: module.icon, tint: module.color, size: 38)
                                    Text(module.title)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 2)
                            }
                            .buttonStyle(XCardPressStyle())
                        }
                    }
                }
                .padding(20)
                .xCard()

                VStack(alignment: .leading, spacing: 12) {
                    Button {
                        selectedTab = .activities
                    } label: {
                        XCardHeader(
                            systemName: "sparkles",
                            tint: .blue,
                            title: "近期活动",
                            trailing: activities.isEmpty ? nil : "全部",
                            showsChevron: !activities.isEmpty
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(activities.isEmpty)

                    if activities.isEmpty {
                        if isLoading {
                            loadingRow("正在加载近期活动…")
                                .padding(.vertical, 12)
                        } else {
                            Text("暂无近期活动")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 16)
                        }
                    } else {
                        VStack(spacing: 0) {
                            let preview = Array(activities.prefix(5))
                            ForEach(Array(preview.enumerated()), id: \.element.id) { index, item in
                                NavigationLink {
                                    XgYjActivityDetailView(activityID: item.id, initialTitle: item.name)
                                } label: {
                                    HStack(spacing: 10) {
                                        activityRow(item)
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.vertical, 10)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if index < preview.count - 1 {
                                    Divider()
                                }
                            }
                        }
                    }
                }
                .padding(20)
                .xCard()
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable {
            await loadHome()
        }
    }

    private func userProfileCard(_ info: XgYjUserInfo) -> some View {
        HStack(spacing: 14) {
            XIconBadge(systemName: "person.fill", tint: .teal, size: 46)

            VStack(alignment: .leading, spacing: 3) {
                Text(info.name.isEmpty ? (service.account ?? "同学") : info.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                let detail = [info.collegeName, info.majorName, info.grade].filter { !$0.isEmpty }.joined(separator: " · ")
                if !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(20)
        .xCard(tint: .teal, tintStrength: 0.12)
    }

    private var scoreList: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if let errorText {
                    errorBanner(errorText)
                }

                if let info = service.userInfo {
                    userProfileCard(info)
                }

                HStack(alignment: .top, spacing: 12) {
                    XIconBadge(systemName: "info", tint: .teal, size: 28)

                    Text("毕业必修要求的是教务系统的「第二课堂（创新创业）学分」，而非西工印迹里的学分/学时。「西工印迹」是校团委用于记录二课活动、生成第二课堂成绩单及统计综测分的平台。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .xCard(tint: .teal, tintStrength: 0.08, cornerRadius: XRadius.callout)

                if let summary {
                    let unit = service.userInfo?.effectiveHourUnit ?? "学时"
                    VStack(alignment: .leading, spacing: 14) {
                        XCardHeader(systemName: "chart.bar.fill", tint: .teal, title: "学分概览", showsChevron: false)

                        HStack(alignment: .bottom) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("已获总\(unit)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(summary.totalScore)
                                    .font(.system(size: 34, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.teal)
                            }
                            Spacer()
                            if !summary.requiredScore.isEmpty {
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text("各分类累计最低")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(summary.requiredScore)
                                        .font(.title3.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(.primary)
                                }
                            }
                        }

                        if !transcript.isEmpty {
                            Divider()

                            VStack(spacing: 0) {
                                ForEach(Array(transcript.enumerated()), id: \.element.id) { index, item in
                                    VStack(alignment: .leading, spacing: 7) {
                                        HStack(spacing: 8) {
                                            Text(item.classifyName)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(.primary)
                                            Spacer(minLength: 4)
                                            if !item.statusText.isEmpty {
                                                Text(item.statusText)
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(item.isQualified ? .green : .secondary)
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2)
                                                    .background(
                                                        (item.isQualified ? Color.green : Color.secondary).opacity(0.12),
                                                        in: Capsule()
                                                    )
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
                                    .padding(.vertical, 10)

                                    if index < transcript.count - 1 {
                                        Divider()
                                    }
                                }
                            }
                        } else if !summary.modules.isEmpty {
                            Divider()

                            VStack(spacing: 0) {
                                ForEach(Array(summary.modules.enumerated()), id: \.element.id) { index, module in
                                    VStack(alignment: .leading, spacing: 7) {
                                        HStack(spacing: 8) {
                                            Text(module.name)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(.primary)
                                            Spacer(minLength: 4)
                                            Text(module.targetText.isEmpty ? module.earnedText : "\(module.earnedText) / \(module.targetText)")
                                                .font(.subheadline.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                        if module.target > 0 {
                                            ProgressView(value: min(1.0, max(0.0, module.earned / module.target)))
                                                .tint(module.earned >= module.target ? .green : .teal)
                                        }
                                    }
                                    .padding(.vertical, 10)

                                    if index < summary.modules.count - 1 {
                                        Divider()
                                    }
                                }
                            }
                        }
                    }
                    .padding(20)
                    .xCard(tint: .teal, tintStrength: 0.12)
                } else if isLoading {
                    loadingCard("正在加载二课成绩…")
                }

                Button {
                    webRoute = WebDestination(title: "二课成绩单", url: "https://win.9xueqi.com/#/scoreReport")
                } label: {
                    HStack(spacing: 12) {
                        XIconBadge(systemName: "safari.fill", tint: .teal, size: 32)
                        Text("在网页中查看完整成绩单")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .xCard(cornerRadius: XRadius.callout)
                }
                .buttonStyle(XCardPressStyle())
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable {
            await loadScores()
        }
    }

    private var activityList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if let errorText {
                    errorBanner(errorText)
                }
                if activities.isEmpty {
                    if isLoading {
                        loadingCard("正在加载活动列表…")
                    } else {
                        emptyCard(
                            icon: "calendar.badge.exclamationmark",
                            tint: .teal,
                            title: "暂无活动",
                            message: "稍后再来查看，或换个关键词搜索"
                        )
                    }
                } else {
                    ForEach(activities) { item in
                        NavigationLink {
                            XgYjActivityDetailView(activityID: item.id, initialTitle: item.name)
                        } label: {
                            HStack(spacing: 10) {
                                activityRow(item)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(16)
                            .xCard(cornerRadius: XRadius.callout)
                        }
                        .buttonStyle(XCardPressStyle())
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 2)
            .padding(.bottom, 24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable {
            await loadActivities()
        }
    }

    private var myActivityList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if let errorText {
                    errorBanner(errorText)
                }
                if myActivities.isEmpty {
                    if isLoading {
                        loadingCard("正在加载我的活动…")
                    } else {
                        emptyCard(
                            icon: "tray.fill",
                            tint: .indigo,
                            title: "还没有报名活动",
                            message: "去「活动」广场浏览并报名感兴趣的二课活动"
                        )
                    }
                } else {
                    ForEach(myActivities) { item in
                        NavigationLink {
                            XgYjActivityDetailView(activityID: item.id, initialTitle: item.name)
                        } label: {
                            HStack(spacing: 10) {
                                activityRow(item)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(16)
                            .xCard(cornerRadius: XRadius.callout)
                        }
                        .buttonStyle(XCardPressStyle())
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable {
            await loadMyActivities()
        }
    }

    private var waitSignList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if let errorText {
                    errorBanner(errorText)
                }
                if waitSigns.isEmpty {
                    if isLoading {
                        loadingCard("正在检查待签到活动…")
                    } else {
                        emptyCard(
                            icon: "checkmark.seal.fill",
                            tint: .green,
                            title: "暂无待签到活动",
                            message: "当前没有需要签到的二课活动"
                        )
                    }
                } else {
                    ForEach(waitSigns) { item in
                        NavigationLink {
                            XgYjActivityDetailView(
                                activityID: item.activityId.isEmpty ? item.id : item.activityId,
                                initialTitle: item.name
                            )
                        } label: {
                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 8) {
                                        Text(item.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        Spacer(minLength: 4)
                                        Text(item.signStatusText)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.orange)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(Color.orange.opacity(0.12), in: Capsule())
                                            .fixedSize(horizontal: true, vertical: false)
                                    }

                                    if !item.startTime.isEmpty {
                                        Text(item.startTime)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                    if !item.address.isEmpty {
                                        Text(item.address)
                                            .font(.caption)
                                            .foregroundStyle(.tertiary)
                                    }
                                }

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(16)
                            .xCard(tint: .orange, tintStrength: 0.06, cornerRadius: XRadius.callout)
                        }
                        .buttonStyle(XCardPressStyle())
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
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
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if !item.statusLabel.isEmpty {
                    Text(item.statusLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(item.statusCode == 4 ? .green : .secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            (item.statusCode == 4 ? Color.green : Color.secondary).opacity(0.12),
                            in: Capsule()
                        )
                        .fixedSize(horizontal: true, vertical: false)
                }
            }

            HStack(spacing: 10) {
                if !item.classifyName.isEmpty {
                    Text(item.classifyName)
                }
                if !item.hoursText.isEmpty {
                    Text("\(item.hoursText) \(service.userInfo?.effectiveHourUnit ?? "学时")")
                        .foregroundStyle(.teal)
                        .fontWeight(.medium)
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
                .font(.subheadline)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer(minLength: 6)
            Button("重试") {
                Task { await refreshCurrentTab(force: true) }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.red)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(14)
        .xCard(tint: .red, tintStrength: 0.12, cornerRadius: XRadius.callout)
    }

    private func loadingRow(_ text: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func loadingCard(_ text: String) -> some View {
        loadingRow(text)
            .padding(.vertical, 40)
            .padding(.horizontal, 20)
            .xCard()
    }

    private func emptyCard(icon: String, tint: Color, title: String, message: String) -> some View {
        VStack(spacing: 12) {
            XIconBadge(systemName: icon, tint: tint, size: 52)
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 20)
        .xCard(tint: tint, tintStrength: 0.06)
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
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 12) {
                    XIconBadge(systemName: "leaf.fill", tint: .teal, size: 52)

                    Text("登录西工印迹（第二课堂）")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)

                    Text("西工印迹采用与统一身份验证不同的账号密码，请重新登录")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .padding(.horizontal, 20)
                .xCard(tint: .teal, tintStrength: 0.12)

                VStack(alignment: .leading, spacing: 12) {
                    XCardHeader(systemName: "person.badge.key.fill", tint: .teal, title: "账号信息", showsChevron: false)

                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            Image(systemName: "person")
                                .foregroundStyle(.secondary)
                                .frame(width: 20)
                            TextField("学号 / 账号", text: $account)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        .padding(.vertical, 10)

                        Divider()

                        HStack(spacing: 10) {
                            Image(systemName: "lock")
                                .foregroundStyle(.secondary)
                                .frame(width: 20)
                            SecureField("第二课堂密码", text: $password)
                        }
                        .padding(.vertical, 10)
                    }
                }
                .padding(20)
                .xCard()

                if let errorText {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.primary)
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .xCard(tint: .red, tintStrength: 0.12, cornerRadius: XRadius.callout)
                }

                Button {
                    Task { await submit() }
                } label: {
                    Group {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Text("登录")
                                .font(.headline)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(.teal)
                .disabled(isSubmitting || account.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)

                Button {
                    showsWebFallback = true
                } label: {
                    Label("直接打开网页版西工印迹", systemImage: "safari")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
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
