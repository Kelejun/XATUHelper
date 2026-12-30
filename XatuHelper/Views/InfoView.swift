import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 校园服务入口：手机使用「顶部 2×2 纯白信息卡 + 紧凑分组列表 + 底部网页胶囊」，iPad 使用分组服务列表。
struct InfoView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.campusNavigation) private var navigate
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private static let maxPinnedCount = 4
    private static let nonePinnedToken = "__none__"

    private var usesWorkspace: Bool {
        UIDevice.current.userInterfaceIdiom == .pad || horizontalSizeClass == .regular
    }

    enum Entry: String, Identifiable, CaseIterable {
        case exam
        case grade
        case plan
        case bill
        case netfee
        case checkin
        case leave
        case calendar
        case jwgl
        case yjsy
        case ehall
        case xgyj
        case library
        case notices
        case freeClassroom
        case settings

        var id: String { rawValue }

        var title: String {
            switch self {
            case .exam: return "考试安排"
            case .grade: return "成绩"
            case .plan: return "学业完成情况"
            case .bill: return "电费"
            case .netfee: return "校园网充值"
            case .checkin: return "签到"
            case .leave: return "请销假"
            case .calendar: return "校历"
            case .jwgl: return "教务系统"
            case .yjsy: return "研究生系统"
            case .ehall: return "一网通办"
            case .xgyj: return "西工印迹"
            case .library: return "图书馆"
            case .notices: return "通知公告"
            case .freeClassroom: return "空教室"
            case .settings: return "设置"
            }
        }

        var shortTitle: String {
            switch self {
            case .plan: return "学业进度"
            case .netfee: return "校园网"
            default: return title
            }
        }

        var searchKeywords: String {
            switch self {
            case .exam: return "考场 座位 四级 六级 考试时间"
            case .grade: return "绩点 gpa 分数 挂科 课程成绩"
            case .plan: return "学分 毕业 培养方案 必修 选修"
            case .bill: return "电 宿舍 余额 缴费 用电"
            case .netfee: return "网费 wifi 流量 套餐 上网 宽带"
            case .checkin: return "打卡 查寝 签到"
            case .leave: return "假条 审批 外出 请假 销假"
            case .calendar: return "寒假 暑假 放假 节假日 校历"
            case .jwgl: return "教务 jwgl 网页 门户 本科"
            case .yjsy: return "研究生 yjsy 网页 门户"
            case .ehall: return "办事 大厅 网页 服务大厅 ehall"
            case .xgyj: return "二课 第二课堂 活动 讲座 学分"
            case .library: return "借书 馆藏 续借 检索 图书"
            case .notices: return "公告 新闻 文件 教务处 学院"
            case .freeClassroom: return "自习 空闲 学习 教室 教二 教三"
            case .settings: return "账号 偏好 通知"
            }
        }

        var isWeb: Bool {
            switch self {
            case .ehall, .jwgl, .yjsy: return true
            default: return false
            }
        }

        var page: CampusPage? {
            switch self {
            case .exam: return .exam
            case .grade: return .grade
            case .plan: return .plan
            case .bill: return .electricity
            case .calendar: return .calendar
            case .xgyj: return .xgyj
            case .library: return .library
            case .notices: return .notices
            case .freeClassroom: return .freeClassroom
            case .settings: return .settings
            default: return nil
            }
        }

        var subtitle: String {
            switch self {
            case .exam: return "时间、考场、座位号"
            case .grade: return "每学期的课程成绩"
            case .plan: return "毕业要修多少学分"
            case .bill: return "宿舍还剩多少电费"
            case .netfee: return "续费、查套餐"
            case .checkin: return "按时点一下，别断签"
            case .leave: return "请假、销假都在这里"
            case .calendar: return "什么时候放假？"
            case .jwgl: return ""
            case .yjsy: return ""
            case .ehall: return ""
            case .xgyj: return "第二课堂、活动与学分"
            case .library: return "馆藏检索、借阅与续借"
            case .notices: return "教务处、各学院公告聚合"
            case .freeClassroom: return "实时查询空闲自习教室"
            case .settings: return ""
            }
        }

        var icon: String {
            switch self {
            case .exam: return "calendar.badge.clock"
            case .grade: return "chart.bar.fill"
            case .plan: return "list.bullet.rectangle.fill"
            case .bill: return "bolt.fill"
            case .netfee: return "wifi"
            case .checkin: return "checkmark.seal.fill"
            case .leave: return "doc.text.fill"
            case .calendar: return "calendar"
            case .jwgl: return "graduationcap.fill"
            case .yjsy: return "graduationcap.fill"
            case .ehall: return "square.grid.2x2.fill"
            case .xgyj: return "rosette"
            case .library: return "books.vertical.fill"
            case .notices: return "newspaper.fill"
            case .freeClassroom: return "door.left.hand.open"
            case .settings: return "gearshape.fill"
            }
        }

        var tint: Color {
            switch self {
            case .exam: return CampusFeatureColors.exam
            case .grade: return CampusFeatureColors.grade
            case .plan: return .green
            case .bill: return .orange
            case .netfee: return .cyan
            case .checkin: return .pink
            case .leave: return .brown
            case .calendar: return .blue
            case .jwgl: return .teal
            case .yjsy: return .teal
            case .ehall: return .indigo
            case .xgyj: return .purple
            case .library: return .blue
            case .notices: return .indigo
            case .freeClassroom: return .mint
            case .settings: return .gray
            }
        }

        /// 校园页收敛色：仅按 3 大业务分组 + 网页/设置分配克制主色，消除同屏色相杂乱
        var groupTint: Color {
            switch self {
            case .exam, .grade, .plan, .calendar:
                return Color(red: 0.16, green: 0.44, blue: 0.90)
            case .bill, .netfee, .checkin, .leave:
                return .orange
            case .library, .xgyj, .notices, .freeClassroom:
                return .teal
            case .jwgl, .yjsy, .ehall:
                return .accentColor
            case .settings:
                return .secondary
            }
        }
    }

    @AppStorage("campus_pinned_entries_v1") private var pinnedRaw: String = ""
    @State private var pinnedList: [Entry] = []
    @State private var didLoadPinned = false
    @State private var draggingEntry: Entry?
    @State private var isEditingPins = false
    @State private var searchText = ""

    @State private var pending: Entry?
    @State private var showsCheckin = false
    @State private var showsSettings = false
    @State private var showsElectricity = false
    @State private var showsLibrary = false
    @State private var webLink: WebLink?

    private struct WebLink: Identifiable {
        let id = UUID()
        let title: String
        let urlString: String
    }

    private var academicEntries: [Entry] {
        app.isGraduateMode ? [.exam, .grade, .calendar] : [.exam, .grade, .plan, .calendar]
    }

    private var lifeEntries: [Entry] {
        app.isGraduateMode ? [.bill, .netfee, .leave] : [.bill, .netfee, .checkin, .leave]
    }

    private var campusEntries: [Entry] {
        app.isGraduateMode ? [.library, .notices] : [.library, .xgyj, .notices, .freeClassroom]
    }

    private var webEntries: [Entry] {
        app.isGraduateMode ? [.ehall, .yjsy] : [.ehall, .jwgl]
    }

    private var availableEntries: [Entry] {
        academicEntries + lifeEntries + campusEntries + webEntries
    }

    private var defaultPinnedEntries: [Entry] {
        app.isGraduateMode
            ? [.bill, .exam, .grade, .library]
            : [.bill, .freeClassroom, .exam, .grade]
    }

    private var pinnedEntries: [Entry] {
        didLoadPinned ? pinnedList : computePinnedEntries()
    }

    private func computePinnedEntries() -> [Entry] {
        if pinnedRaw.isEmpty {
            return defaultPinnedEntries
        }
        if pinnedRaw == Self.nonePinnedToken {
            return []
        }
        let validSet = Set(availableEntries)
        var result: [Entry] = []
        for raw in pinnedRaw.split(separator: ",") {
            if let entry = Entry(rawValue: String(raw)),
               validSet.contains(entry),
               !result.contains(entry) {
                result.append(entry)
                if result.count >= Self.maxPinnedCount { break }
            }
        }
        return result
    }

    private func loadPinnedEntries(force: Bool = false) {
        if didLoadPinned && !force { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            pinnedList = computePinnedEntries()
            didLoadPinned = true
        }
    }

    private func persistPinnedEntries() {
        pinnedRaw = pinnedList.isEmpty
            ? Self.nonePinnedToken
            : pinnedList.map(\.rawValue).joined(separator: ",")
    }

    private func isPinned(_ entry: Entry) -> Bool {
        pinnedEntries.contains(entry)
    }

    private func togglePin(_ entry: Entry) {
        if !didLoadPinned { loadPinnedEntries() }
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()

        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
            if let index = pinnedList.firstIndex(of: entry) {
                pinnedList.remove(at: index)
            } else if pinnedList.count < Self.maxPinnedCount {
                pinnedList.append(entry)
            }
        }
        persistPinnedEntries()
    }

    private func movePinnedToFront(_ entry: Entry) {
        if !didLoadPinned { loadPinnedEntries() }
        guard let index = pinnedList.firstIndex(of: entry), index > 0 else { return }
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()

        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
            let item = pinnedList.remove(at: index)
            pinnedList.insert(item, at: 0)
        }
        persistPinnedEntries()
    }

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !trimmedQuery.isEmpty
    }

    private var filteredEntries: [Entry] {
        let query = trimmedQuery.lowercased()
        guard !query.isEmpty else { return availableEntries }
        return availableEntries.filter { entry in
            entry.title.lowercased().contains(query)
                || entry.shortTitle.lowercased().contains(query)
                || entry.subtitle.lowercased().contains(query)
                || entry.searchKeywords.lowercased().contains(query)
        }
    }

    private var pinnedColumns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: count)
    }

    private var iconGridColumns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 2 : 4
        return Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: count)
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()

                if !usesWorkspace {
                    XAmbientTopGlow(height: 160)
                }

                if usesWorkspace {
                    GeometryReader { proxy in
                        ScrollView {
                            tabletServices(width: proxy.size.width)
                        }
                        .scrollDismissesKeyboard(.interactively)
                    }
                } else {
                    ScrollView {
                        if isSearching {
                            searchResultsView
                        } else {
                            phoneServices
                        }
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .campusSidebarToolbar()
            .navigationTitle(!usesWorkspace ? "校园" : "校园服务")
            .navigationBarTitleDisplayMode(!usesWorkspace ? .large : .inline)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .automatic),
                prompt: "搜索校园服务"
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showsSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("设置")
                }
            }
            .sheet(item: $webLink) { link in
                WebSheet(title: link.title, urlString: link.urlString)
            }
            .navigationDestination(isPresented: $showsElectricity) {
                ElectricityView()
            }
            .navigationDestination(isPresented: $showsLibrary) {
                LibraryView()
            }
            .sheet(isPresented: $showsSettings) {
                SettingsSheet()
            }
            .sheet(isPresented: $showsCheckin) {
                WebSheet(
                    title: "签到",
                    urlString: "https://ehall.xatu.edu.cn/xsfw/sys/swmqdzsapp/*default/index.do#/jrqd"
                )
            }
            .alert(item: $pending) { entry in
                Alert(
                    title: Text(entry.title),
                    message: Text("这个还没做，下一版接上。"),
                    dismissButton: .default(Text("好"))
                )
            }
            .onAppear {
                loadPinnedEntries()
            }
            .onChange(of: app.isGraduateMode) { _, _ in
                loadPinnedEntries(force: true)
            }
            .onChange(of: isEditingPins) { _, editing in
                if !editing {
                    draggingEntry = nil
                }
            }
        }
    }

    // MARK: - 手机端（方案 C：顶部 2×2 纯白信息卡 + 紧凑分组列表）

    private var phoneServices: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !pinnedEntries.isEmpty || isEditingPins {
                pinnedSection
            }

            compactGroupSection(title: "教务", entries: academicEntries)
            compactGroupSection(title: "生活", entries: lifeEntries)
            compactGroupSection(title: "课外", entries: campusEntries)

            webLinksSection
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 28)
        .frame(maxWidth: 1080)
        .frame(maxWidth: .infinity)
        .animation(didLoadPinned ? .spring(response: 0.34, dampingFraction: 0.82) : nil, value: pinnedList)
        .animation(didLoadPinned ? .spring(response: 0.28, dampingFraction: 0.85) : nil, value: isEditingPins)
        .onDrop(of: [.text], isTargeted: nil) { _ in
            draggingEntry = nil
            return false
        }
    }

    private func serviceIcon(_ entry: Entry, size: CGFloat = 32) -> some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
        return Image(systemName: entry.icon)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(entry.groupTint)
            .frame(width: size, height: size)
            .background(Color(.tertiarySystemFill), in: shape)
            .accessibilityHidden(true)
    }

    private var pinnedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Text("常用")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)

                Spacer()

                Button(isEditingPins ? "完成" : "管理") {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        isEditingPins.toggle()
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.tint)
            }

            if pinnedEntries.isEmpty {
                Text("点击下方条目右侧加号添加到常用（最多 \(Self.maxPinnedCount) 项）")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 16)
                    .xCard(cornerRadius: XRadius.card)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                LazyVGrid(columns: pinnedColumns, spacing: 12) {
                    ForEach(pinnedEntries) { entry in
                        pinnedCard(entry)
                    }
                }
                .animation(didLoadPinned ? .spring(response: 0.34, dampingFraction: 0.82) : nil, value: pinnedList)
                .animation(didLoadPinned ? .spring(response: 0.28, dampingFraction: 0.85) : nil, value: isEditingPins)

                if isEditingPins {
                    Text("拖动常用卡片可排序，点击下方条目可增减（最多 \(Self.maxPinnedCount) 项）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 4)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    @ViewBuilder
    private func pinnedCard(_ entry: Entry) -> some View {
        let content = HStack(spacing: 11) {
            serviceIcon(entry, size: 34)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.shortTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                let sub = compactSubtitle(for: entry)
                if !sub.isEmpty {
                    Text(sub)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isEditingPins {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(cornerRadius: XRadius.card)
        .opacity(draggingEntry == entry ? 0.55 : 1)
        .overlay(alignment: .topTrailing) {
            if isEditingPins {
                Button {
                    togglePin(entry)
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.white, .red)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .offset(x: 7, y: -7)
                .accessibilityLabel("移出常用 \(entry.title)")
                .transition(.scale.combined(with: .opacity))
            }
        }

        if isEditingPins {
            content
                .onDrag {
                    draggingEntry = entry
                    return NSItemProvider(object: entry.rawValue as NSString)
                }
                .onDrop(
                    of: [.text],
                    delegate: PinnedEntryDropDelegate(
                        target: entry,
                        items: $pinnedList,
                        dragging: $draggingEntry,
                        onReorder: persistPinnedEntries
                    )
                )
                .transition(
                    .asymmetric(
                        insertion: .scale(scale: 0.86).combined(with: .opacity),
                        removal: .scale(scale: 0.82).combined(with: .opacity)
                    )
                )
        } else {
            entryControl(entry) {
                content
            }
            .buttonStyle(XCardPressStyle())
            .contextMenu {
                pinContextMenu(for: entry)
            }
            .transition(
                .asymmetric(
                    insertion: .scale(scale: 0.86).combined(with: .opacity),
                    removal: .scale(scale: 0.82).combined(with: .opacity)
                )
            )
        }
    }

    private func compactGroupSection(title: String, entries: [Entry]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    compactListRow(entry, showsDivider: index < entries.count - 1)
                }
            }
            .xCard(cornerRadius: XRadius.card)
        }
    }

    @ViewBuilder
    private func compactListRow(_ entry: Entry, showsDivider: Bool) -> some View {
        let pinned = isPinned(entry)
        let canAddMore = pinnedEntries.count < Self.maxPinnedCount

        let rowContent = HStack(spacing: 12) {
            serviceIcon(entry, size: 30)
                .opacity(isEditingPins && !pinned && !canAddMore ? 0.45 : 1)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(entry.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                let sub = subtitle(for: entry)
                if !sub.isEmpty {
                    Text(sub)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if isEditingPins {
                Image(systemName: pinned ? "minus.circle.fill" : "plus.circle.fill")
                    .font(.system(size: 19))
                    .foregroundStyle(pinned ? Color.red : (canAddMore ? Color.accentColor : Color(.tertiaryLabel)))
                    .transition(.scale.combined(with: .opacity))
            } else {
                Image(systemName: entry.isWeb ? "arrow.up.right" : "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            if showsDivider {
                Rectangle()
                    .fill(Color(.separator).opacity(0.38))
                    .frame(height: 0.5)
                    .padding(.leading, 58)
            }
        }
        .animation(didLoadPinned ? .spring(response: 0.28, dampingFraction: 0.82) : nil, value: pinnedList)
        .animation(didLoadPinned ? .spring(response: 0.28, dampingFraction: 0.82) : nil, value: isEditingPins)

        if isEditingPins {
            Button {
                if pinned || canAddMore {
                    togglePin(entry)
                }
            } label: {
                rowContent
            }
            .buttonStyle(.plain)
            .accessibilityLabel(pinned ? "移出常用 \(entry.title)" : "加入常用 \(entry.title)")
        } else {
            entryControl(entry) {
                rowContent
            }
            .buttonStyle(.plain)
            .contextMenu {
                pinContextMenu(for: entry)
            }
        }
    }

    private var webLinksSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("常用网站")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)

                Spacer()

                if pinnedEntries.isEmpty && !isEditingPins {
                    Button("管理常用") {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                            isEditingPins = true
                        }
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.tint)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(webEntries) { entry in
                        entryControl(entry) {
                            XGlassCapsule {
                                HStack(spacing: 7) {
                                    Image(systemName: entry.icon)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(entry.groupTint)
                                    Text(entry.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                            }
                        }
                        .buttonStyle(XCardPressStyle())
                        .contextMenu {
                            pinContextMenu(for: entry)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private var searchResultsView: some View {
        if filteredEntries.isEmpty {
            ContentUnavailableView.search(text: searchText)
                .padding(.top, 48)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
                    entryControl(entry) {
                        HStack(spacing: 12) {
                            serviceIcon(entry, size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                let sub = subtitle(for: entry)
                                if !sub.isEmpty {
                                    Text(sub)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Image(systemName: entry.isWeb ? "arrow.up.right" : "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .overlay(alignment: .bottom) {
                            if index < filteredEntries.count - 1 {
                                Rectangle()
                                    .fill(Color(.separator).opacity(0.4))
                                    .frame(height: 0.5)
                                    .padding(.leading, 60)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        pinContextMenu(for: entry)
                    }
                }
            }
            .xCard(cornerRadius: XRadius.card)
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 28)
        }
    }

    @ViewBuilder
    private func pinContextMenu(for entry: Entry) -> some View {
        if let index = pinnedEntries.firstIndex(of: entry) {
            if index > 0 {
                Button {
                    movePinnedToFront(entry)
                } label: {
                    Label("移到最前", systemImage: "arrow.up.to.line")
                }
            }
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                    isEditingPins = true
                }
            } label: {
                Label("管理常用与排序", systemImage: "arrow.up.arrow.down")
            }
            Button(role: .destructive) {
                togglePin(entry)
            } label: {
                Label("移出常用", systemImage: "star.slash")
            }
        } else if pinnedEntries.count < Self.maxPinnedCount {
            Button {
                togglePin(entry)
            } label: {
                Label("置顶到常用", systemImage: "star")
            }
        }
    }

    private struct PinnedEntryDropDelegate: DropDelegate {
        let target: Entry
        @Binding var items: [Entry]
        @Binding var dragging: Entry?
        let onReorder: () -> Void

        func dropEntered(info: DropInfo) {
            guard let dragging,
                  dragging != target,
                  let fromIndex = items.firstIndex(of: dragging),
                  let toIndex = items.firstIndex(of: target) else {
                return
            }

            let generator = UISelectionFeedbackGenerator()
            generator.selectionChanged()

            withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                items.move(
                    fromOffsets: IndexSet(integer: fromIndex),
                    toOffset: toIndex > fromIndex ? toIndex + 1 : toIndex
                )
            }
            onReorder()
        }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            DropProposal(operation: .move)
        }

        func performDrop(info: DropInfo) -> Bool {
            dragging = nil
            return true
        }
    }

    // MARK: - iPad 工作区

    private func tabletServices(width: CGFloat) -> some View {
        let twoColumns = width >= 680 && !dynamicTypeSize.isAccessibilitySize
        let list = isSearching ? filteredEntries : availableEntries
        return VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 8) {
                Text("校园服务").font(.largeTitle.bold())
                Text("教务查询、生活服务、课外拓展与常用网站")
                    .font(.subheadline).foregroundStyle(.secondary)
            }

            if isSearching && list.isEmpty {
                ContentUnavailableView.search(text: searchText)
                    .padding(.top, 24)
            } else if isSearching {
                tabletGroup("搜索结果", entries: list)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 24, alignment: .top), count: twoColumns ? 2 : 1), alignment: .leading, spacing: 28) {
                    tabletGroup("教务查询", entries: academicEntries)
                    tabletGroup("生活服务", entries: lifeEntries)
                    tabletGroup("课外拓展", entries: campusEntries)
                    tabletGroup("常用网站", entries: webEntries)
                }
            }
        }
        .padding(width >= 600 ? 28 : 20)
        .frame(maxWidth: 1180, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .top)
    }

    private func tabletGroup(_ title: String, entries: [Entry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title3.weight(.semibold))
                .padding(.leading, 2)

            VStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    entryControl(entry) {
                        serviceRow(entry, showsDivider: index < entries.count - 1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .xCard(cornerRadius: XRadius.card)
        }
    }

    // MARK: - 统一路由与辅助

    @ViewBuilder
    private func entryControl<Label: View>(_ entry: Entry, @ViewBuilder label: () -> Label) -> some View {
        if usesWorkspace, let page = entry.page, let navigate {
            Button { openWorkspacePage(page) } label: { label() }
        } else if entry == .bill {
            Button {
                performWithCASIfNeeded { showsElectricity = true }
            } label: {
                label()
            }
        } else if entry == .exam {
            NavigationLink {
                ExamView()
            } label: {
                label()
            }
        } else if entry == .grade {
            NavigationLink {
                GradeView()
            } label: {
                label()
            }
        } else if entry == .plan {
            NavigationLink {
                PlanView()
            } label: {
                label()
            }
        } else if entry == .netfee {
            Button {
                performWithCASIfNeeded {
                    webLink = WebLink(
                        title: "校园网充值",
                        urlString: "https://self.xatu.edu.cn/Self/sso/packageChange"
                    )
                }
            } label: {
                label()
            }
        } else if entry == .checkin {
            Button { showsCheckin = true } label: { label() }
        } else if entry == .leave {
            Button {
                performWithCASIfNeeded {
                    webLink = WebLink(
                        title: "请销假",
                        urlString: "https://ehall.xatu.edu.cn/xsfw/sys/swmxsqjapp/*default/index.do?wxType=1"
                    )
                }
            } label: {
                label()
            }
        } else if entry == .calendar {
            NavigationLink { SchoolCalendarView() } label: { label() }
        } else if entry == .ehall {
            Button {
                performWithCASIfNeeded {
                    webLink = WebLink(title: "一网通办", urlString: "https://ywtb.xatu.edu.cn/")
                }
            } label: {
                label()
            }
        } else if entry == .settings {
            Button { showsSettings = true } label: { label() }
        } else if entry == .jwgl {
            Button {
                webLink = WebLink(title: "教务系统", urlString: "http://jwgl2018.xatu.edu.cn/")
            } label: {
                label()
            }
        } else if entry == .yjsy {
            Button {
                webLink = WebLink(title: "研究生系统", urlString: "http://yjsy.xatu.edu.cn/pyxx/")
            } label: {
                label()
            }
        } else if entry == .xgyj {
            NavigationLink {
                XgYjView()
            } label: {
                label()
            }
        } else if entry == .library {
            Button {
                performWithCASIfNeeded { showsLibrary = true }
            } label: {
                label()
            }
        } else if entry == .notices {
            NavigationLink {
                CampusNoticesView()
            } label: {
                label()
            }
        } else if entry == .freeClassroom {
            NavigationLink {
                FreeClassroomView()
            } label: {
                label()
            }
        } else {
            Button { pending = entry } label: { label() }
        }
    }

    private func performWithCASIfNeeded(_ action: @escaping () -> Void) {
        if app.isGraduateMode && !app.isGraduateCASBound {
            app.requestGraduateCASBind(onBound: action)
        } else {
            action()
        }
    }

    private func openWorkspacePage(_ page: CampusPage) {
        let casProtected = page == .electricity || page == .netfee || page == .leave || page == .library || page == .ehall
        if casProtected && app.isGraduateMode && !app.isGraduateCASBound {
            app.requestGraduateCASBind {
                navigate?(page)
            }
        } else {
            navigate?(page)
        }
    }

    private func subtitle(for entry: Entry) -> String {
        if entry == .bill {
            if app.isGraduateMode && !app.isGraduateCASBound {
                return "绑定统一身份认证后查看"
            }
            if let balance = app.electricityBalance {
                return "剩 \(balance) \(app.electricityUnit)"
            }
        }
        return entry.subtitle
    }

    private func compactSubtitle(for entry: Entry) -> String {
        if entry == .bill {
            if app.isGraduateMode && !app.isGraduateCASBound {
                return "待绑定"
            }
            if let balance = app.electricityBalance {
                return "剩 \(balance) \(app.electricityUnit)"
            }
        }
        if entry.isWeb {
            return "外部网页"
        }
        return entry.subtitle
    }

    private func serviceRow(_ entry: Entry, showsDivider: Bool) -> some View {
        HStack(spacing: 14) {
            serviceIcon(entry, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                let subtitle = subtitle(for: entry)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
            Image(systemName: entry.isWeb ? "arrow.up.right" : "chevron.right")
                .font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) {
            if showsDivider {
                Rectangle()
                    .fill(Color(.separator).opacity(0.4))
                    .frame(height: 0.5)
                    .padding(.leading, 68)
            }
        }
    }
}

#Preview {
    InfoView()
        .environmentObject(AppState())
}
