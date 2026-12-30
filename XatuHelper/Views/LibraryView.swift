import SwiftUI

struct LibraryView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case home = "首页"
        case search = "检索"
        case loans = "借阅"
        case history = "历史"

        var id: String { rawValue }
    }

    @ObservedObject private var service = LibraryService.shared
    @State private var selectedTab: Tab = .home

    // 检索状态
    @State private var searchText = ""
    @State private var searchField: LibrarySearchField = .all
    @State private var searchResults: [LibrarySearchItem] = []
    @State private var searchTotal = 0
    @State private var searchPage = 1
    @State private var isSearching = false
    @State private var hasSearched = false

    // 借阅 & 历史状态
    @State private var loans: [LibraryLoanItem] = []
    @State private var loansTotal = 0
    @State private var historyItems: [LibraryHistoryItem] = []
    @State private var historyTotal = 0
    @State private var historyPage = 1

    // 通用状态
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var actionAlert: String?
    @State private var webRoute: WebDestination?

    private struct WebDestination: Identifiable {
        let id = UUID()
        let title: String
        let url: String
    }

    private struct QuickAction: Identifiable {
        let id = UUID()
        let title: String
        let icon: String
        let tint: Color
        let targetTab: Tab?
        let hashPath: String?
    }

    private var quickActions: [QuickAction] {
        [
            QuickAction(title: "馆藏检索", icon: "magnifyingglass", tint: .blue, targetTab: .search, hashPath: nil),
            QuickAction(title: "当前借阅", icon: "book.closed.fill", tint: .indigo, targetTab: .loans, hashPath: nil),
            QuickAction(title: "借阅历史", icon: "clock.arrow.circlepath", tint: .teal, targetTab: .history, hashPath: nil),
            QuickAction(title: "电子借书证", icon: "qrcode", tint: .orange, targetTab: nil, hashPath: "/reader/eCard"),
            QuickAction(title: "新书速递", icon: "sparkles", tint: .pink, targetTab: nil, hashPath: "/newBook"),
            QuickAction(title: "推荐书单", icon: "text.book.closed.fill", tint: .purple, targetTab: nil, hashPath: "/booklist"),
            QuickAction(title: "图书荐购", icon: "plus.bubble.fill", tint: .green, targetTab: nil, hashPath: "/suggestPurchase"),
            QuickAction(title: "违章/滞纳金", icon: "exclamationmark.circle.fill", tint: .red, targetTab: nil, hashPath: "/reader/violation")
        ]
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .indigo, secondaryColor: .blue, height: 220)

            VStack(spacing: 0) {
                Picker("图书馆视图", selection: $selectedTab) {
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

                if let errorText {
                    errorBanner(errorText)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity)
                }

                Group {
                    switch selectedTab {
                    case .home:
                        homeTab
                    case .search:
                        searchTab
                    case .loans:
                        loansTab
                    case .history:
                        historyTab
                    }
                }
            }
        }
        .navigationTitle("图书馆")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    openWeb(title: "图书馆", hashPath: "/index")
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
                        openWeb(title: "电子借书证", hashPath: "/reader/eCard")
                    } label: {
                        Label("电子借书证", systemImage: "qrcode")
                    }
                    Button {
                        openWeb(title: "证件信息", hashPath: "/reader/certificateInfo")
                    } label: {
                        Label("证件信息", systemImage: "person.text.rectangle")
                    }
                    Button {
                        openWeb(title: "读者挂失", hashPath: "/reader/reportLoss")
                    } label: {
                        Label("读者挂失", systemImage: "exclamationmark.shield")
                    }
                    Divider()
                    Button {
                        Task {
                            errorText = nil
                            try? await service.ensureSession(forceRefresh: true)
                            await refreshCurrentTab(force: true)
                        }
                    } label: {
                        Label("重新同步 CAS 会话", systemImage: "arrow.triangle.2.circlepath")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(item: $webRoute) { dest in
            WebSheet(title: dest.title, urlString: dest.url)
        }
        .alert("提示", isPresented: Binding(
            get: { actionAlert != nil },
            set: { if !$0 { actionAlert = nil } }
        )) {
            Button("好", role: .cancel) { actionAlert = nil }
        } message: {
            Text(actionAlert ?? "")
        }
        .task {
            await refreshCurrentTab(force: false)
        }
        .onChange(of: selectedTab) { _, _ in
            Task { await refreshCurrentTab(force: false) }
        }
    }

    // MARK: - 首页

    private var homeTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                readerProfileCard
                statsRow
                quickActionsGrid
                recentLoansPreview
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable {
            await refreshHome(force: true)
        }
    }

    private var readerProfileCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                XIconBadge(systemName: "books.vertical.fill", tint: .indigo, size: 46)

                VStack(alignment: .leading, spacing: 3) {
                    Text(service.userInfo?.displayName.isEmpty == false ? service.userInfo!.displayName : (Preferences.studentID ?? "西安工大读者"))
                        .font(.headline)
                        .foregroundStyle(.primary)
                    let sub = [service.userInfo?.userId, service.userInfo?.userGroupDesc]
                        .compactMap { $0 }
                        .filter { !$0.isEmpty }
                        .joined(separator: " · ")
                    if !sub.isEmpty {
                        Text(sub)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if let dept = service.userInfo?.dept, !dept.isEmpty {
                        Text(dept)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                if isLoading && selectedTab == .home {
                    ProgressView()
                }
            }

            if let quota = service.loanQuotaText, !quota.isEmpty {
                Divider()

                HStack(spacing: 10) {
                    profileMetaPill(icon: "book.pages", text: "额度 \(quota)", tint: .indigo)
                    if let credit = service.userInfo?.credit, !credit.isEmpty {
                        profileMetaPill(icon: "star.fill", text: "积分 \(credit)", tint: .orange)
                    }
                    if let status = service.userInfo?.idStatusDesc, !status.isEmpty {
                        profileMetaPill(icon: "checkmark.seal.fill", text: status, tint: .green)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(20)
        .xCard(tint: .indigo, tintStrength: 0.12)
    }

    private func profileMetaPill(icon: String, text: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
            Text(text)
                .font(.caption.weight(.medium))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(tint.opacity(0.12), in: Capsule())
    }

    private var statsRow: some View {
        HStack(spacing: 10) {
            statBadge(title: "当前借阅", value: service.stats?.loanCount ?? loans.count, color: .blue) {
                selectedTab = .loans
            }
            statBadge(title: "即将到期", value: service.stats?.expireCount ?? 0, color: .orange) {
                openWeb(title: "即将到期", hashPath: "/reader/expiring")
            }
            statBadge(title: "违章记录", value: service.stats?.unprocessedCount ?? 0, color: .red) {
                openWeb(title: "滞纳金与违章", hashPath: "/reader/violation")
            }
            statBadge(title: "预约", value: service.stats?.requestCount ?? 0, color: .purple) {
                openWeb(title: "我的预约", hashPath: "/reader/request")
            }
        }
    }

    private func statBadge(title: String, value: Int, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text("\(value)")
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(value > 0 ? color : .primary)
                Text(title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 6)
            .xCard(tint: value > 0 ? color : nil, tintStrength: 0.10, cornerRadius: XRadius.callout)
        }
        .buttonStyle(XCardPressStyle())
    }

    private var quickActionsGrid: some View {
        VStack(alignment: .leading, spacing: 14) {
            XCardHeader(systemName: "square.grid.2x2.fill", tint: .indigo, title: "常用功能", showsChevron: false)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 14) {
                ForEach(quickActions) { item in
                    Button {
                        if let tab = item.targetTab {
                            selectedTab = tab
                        } else if let path = item.hashPath {
                            openWeb(title: item.title, hashPath: path)
                        }
                    } label: {
                        VStack(spacing: 7) {
                            XIconBadge(systemName: item.icon, tint: item.tint, size: 38)
                            Text(item.title)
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
    }

    @ViewBuilder
    private var recentLoansPreview: some View {
        if !loans.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    selectedTab = .loans
                } label: {
                    XCardHeader(systemName: "book.closed.fill", tint: .blue, title: "在借图书", trailing: "全部", showsChevron: true)
                }
                .buttonStyle(.plain)

                VStack(spacing: 0) {
                    let previewItems = Array(loans.prefix(3))
                    ForEach(Array(previewItems.enumerated()), id: \.element.id) { index, loan in
                        NavigationLink {
                            LibraryBookDetailView(bibId: loan.bibId, initialTitle: loan.title)
                        } label: {
                            HStack(spacing: 12) {
                                XIconBadge(systemName: "book.fill", tint: .blue, size: 30)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(loan.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text("应还：\(loan.dueDate)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }

                                Spacer(minLength: 8)

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if index < previewItems.count - 1 {
                            Divider()
                                .padding(.leading, 42)
                        }
                    }
                }
            }
            .padding(20)
            .xCard(tint: .blue, tintStrength: 0.06)
        }
    }

    // MARK: - 馆藏检索

    private var searchTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(LibrarySearchField.allCases) { field in
                        Button {
                            searchField = field
                        } label: {
                            if field == searchField {
                                Label(field.title, systemImage: "checkmark")
                            } else {
                                Text(field.title)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(searchField.title)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.indigo)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.indigo.opacity(0.10), in: RoundedRectangle(cornerRadius: XRadius.badge, style: .continuous))
                    .fixedSize(horizontal: true, vertical: false)
                }

                TextField("输入书名、作者或关键词", text: $searchText)
                    .textFieldStyle(.plain)
                    .submitLabel(.search)
                    .onSubmit {
                        Task { await performSearch(reset: true) }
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

                Button("搜索") {
                    Task { await performSearch(reset: true) }
                }
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(.indigo)
                .disabled(searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSearching)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .xCard(cornerRadius: XRadius.callout)
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)

            ScrollView {
                LazyVStack(spacing: 12) {
                    if isSearching && searchResults.isEmpty {
                        loadingCard("正在检索馆藏…")
                    } else if !hasSearched {
                        emptyCard(
                            icon: "magnifyingglass",
                            tint: .indigo,
                            title: "检索馆藏书目",
                            message: "支持按关键词、题名、责任者、主题或 ISBN 检索馆藏与可借复本"
                        )
                    } else if searchResults.isEmpty {
                        emptyCard(
                            icon: "book.closed.fill",
                            tint: .blue,
                            title: "未找到相关书目",
                            message: "换个关键词或检索字段试试"
                        )
                    } else {
                        HStack {
                            Text("共找到 \(searchTotal) 条结果")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        .padding(.horizontal, 4)

                        ForEach(searchResults) { book in
                            NavigationLink {
                                LibraryBookDetailView(bibId: book.bibId, initialTitle: book.title)
                            } label: {
                                bookRow(book)
                            }
                            .buttonStyle(XCardPressStyle())
                        }

                        if searchResults.count < searchTotal {
                            Button {
                                Task { await performSearch(reset: false) }
                            } label: {
                                HStack(spacing: 8) {
                                    if isSearching {
                                        ProgressView()
                                    } else {
                                        Text("加载更多（已显示 \(searchResults.count) / \(searchTotal)）")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.indigo)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .xCard(cornerRadius: XRadius.callout)
                            }
                            .buttonStyle(XCardPressStyle())
                            .disabled(isSearching)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 2)
                .padding(.bottom, 24)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func bookRow(_ book: LibrarySearchItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(book.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 3)
            }

            let meta = [book.author, book.publisher, book.pubYear]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
            if !meta.isEmpty {
                Text(meta)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 8) {
                if !book.callNo.isEmpty {
                    Text(book.callNo)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                }
                Spacer()
                Text("可借 \(book.circCount)/\(book.itemCount)")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .foregroundStyle(book.circCount > 0 ? .green : .secondary)
                    .background((book.circCount > 0 ? Color.green : Color.gray).opacity(0.14), in: Capsule())
            }
        }
        .padding(16)
        .xCard(cornerRadius: XRadius.callout)
    }

    // MARK: - 当前借阅

    private var loansTab: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if isLoading && loans.isEmpty {
                    loadingCard("正在加载当前借阅…")
                } else if loans.isEmpty {
                    emptyCard(
                        icon: "books.vertical.fill",
                        tint: .indigo,
                        title: "当前没有在借图书",
                        message: "去「检索」找一本好书借阅吧"
                    )
                } else {
                    HStack(spacing: 12) {
                        XIconBadge(systemName: "book.closed.fill", tint: .indigo, size: 42)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("共 \(loansTotal) 本在借")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text("借阅额度：\(service.loanQuotaText ?? "\(loansTotal)")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }

                        Spacer(minLength: 8)

                        Button("全部续借") {
                            Task { await renewAll() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .tint(.indigo)
                        .disabled(isLoading)
                    }
                    .padding(20)
                    .xCard(tint: .indigo, tintStrength: 0.10)

                    ForEach(loans) { loan in
                        VStack(alignment: .leading, spacing: 10) {
                            NavigationLink {
                                LibraryBookDetailView(bibId: loan.bibId, initialTitle: loan.title)
                            } label: {
                                HStack(alignment: .top, spacing: 8) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(loan.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)

                                        if !loan.author.isEmpty {
                                            Text(loan.author)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }

                                    Spacer(minLength: 8)

                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                        .padding(.top, 3)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Divider()

                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("借阅：\(loan.loanDate) · 应还：\(loan.dueDate)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                    Text("条码：\(loan.barCode) · 已续借 \(loan.renewTimes) 次")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                        .monospacedDigit()
                                }

                                Spacer(minLength: 8)

                                if loan.canRenewTimes > 0 {
                                    Button("续借") {
                                        Task { await renewSingle(loan) }
                                    }
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                    .tint(.indigo)
                                    .disabled(isLoading)
                                } else {
                                    Text("不可续借")
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.tertiary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color(.tertiarySystemFill), in: Capsule())
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                            }
                        }
                        .padding(20)
                        .xCard()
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
            await loadLoans()
        }
    }

    // MARK: - 借阅历史

    private var historyTab: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if isLoading && historyItems.isEmpty {
                    loadingCard("正在加载借阅历史…")
                } else if historyItems.isEmpty {
                    emptyCard(
                        icon: "clock.arrow.circlepath",
                        tint: .teal,
                        title: "暂无借阅历史",
                        message: "借还过的图书会记录在这里"
                    )
                } else {
                    HStack {
                        Text("累计借阅 \(historyTotal) 本")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 4)

                    ForEach(historyItems) { item in
                        NavigationLink {
                            LibraryBookDetailView(bibId: item.bibId, initialTitle: item.title)
                        } label: {
                            HStack(alignment: .center, spacing: 12) {
                                XIconBadge(systemName: "clock.fill", tint: .teal, size: 32)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)

                                    if !item.location.isEmpty {
                                        Text("馆藏地：\(item.location)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    Text("借阅：\(item.loanDate) · 归还：\(item.returnDate)")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                        .monospacedDigit()
                                }

                                Spacer(minLength: 8)

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(16)
                            .xCard(cornerRadius: XRadius.callout)
                        }
                        .buttonStyle(XCardPressStyle())
                    }

                    if historyItems.count < historyTotal {
                        Button {
                            Task { await loadHistory(reset: false) }
                        } label: {
                            HStack(spacing: 8) {
                                if isLoading {
                                    ProgressView()
                                } else {
                                    Text("加载更多（\(historyItems.count) / \(historyTotal)）")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.indigo)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .xCard(cornerRadius: XRadius.callout)
                        }
                        .buttonStyle(XCardPressStyle())
                        .disabled(isLoading)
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
            await loadHistory(reset: true)
        }
    }

    // MARK: - 通用提示卡片

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.subheadline)
            Text(message)
                .font(.caption)
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer(minLength: 6)
            Button("网页版") {
                openWeb(title: "图书馆", hashPath: "/index")
            }
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(.orange)
        }
        .padding(14)
        .xCard(tint: .orange, tintStrength: 0.14, cornerRadius: XRadius.callout)
    }

    private func loadingCard(_ text: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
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

    // MARK: - 数据加载与操作

    private func refreshCurrentTab(force: Bool) async {
        switch selectedTab {
        case .home:
            if force || service.stats == nil {
                await refreshHome(force: force)
            }
        case .search:
            break
        case .loans:
            if force || loans.isEmpty {
                await loadLoans()
            }
        case .history:
            if force || historyItems.isEmpty {
                await loadHistory(reset: true)
            }
        }
    }

    private func refreshHome(force: Bool) async {
        isLoading = true
        errorText = nil
        do {
            try await service.ensureSession(forceRefresh: force)
            async let infoTask = service.fetchUserInfo()
            async let statsTask = service.fetchUserStats()
            async let quotaTask = service.fetchLoanQuota()
            async let loansTask = service.fetchLoans(page: 1, pageSize: 5)
            _ = try await (infoTask, statsTask, quotaTask)
            let loanData = try await loansTask
            self.loans = loanData.items
            self.loansTotal = loanData.total
        } catch {
            self.errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func performSearch(reset: Bool) async {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        if reset {
            searchPage = 1
        } else {
            searchPage += 1
        }
        isSearching = true
        errorText = nil
        hasSearched = true
        do {
            let res = try await service.searchBooks(keyword: keyword, field: searchField, page: searchPage, pageSize: 20)
            if reset {
                searchResults = res.dataList
            } else {
                searchResults.append(contentsOf: res.dataList)
            }
            searchTotal = res.total
        } catch {
            if !reset { searchPage = max(1, searchPage - 1) }
            errorText = error.localizedDescription
        }
        isSearching = false
    }

    private func loadLoans() async {
        isLoading = true
        errorText = nil
        do {
            async let quotaTask = service.fetchLoanQuota()
            async let listTask = service.fetchLoans(page: 1, pageSize: 50)
            _ = try? await quotaTask
            let res = try await listTask
            loans = res.items
            loansTotal = res.total
        } catch {
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func loadHistory(reset: Bool) async {
        if reset {
            historyPage = 1
        } else {
            historyPage += 1
        }
        isLoading = true
        errorText = nil
        do {
            let res = try await service.fetchLoanHistory(page: historyPage, pageSize: 20)
            if reset {
                historyItems = res.items
            } else {
                historyItems.append(contentsOf: res.items)
            }
            historyTotal = res.total
        } catch {
            if !reset { historyPage = max(1, historyPage - 1) }
            errorText = error.localizedDescription
        }
        isLoading = false
    }

    private func renewSingle(_ loan: LibraryLoanItem) async {
        isLoading = true
        do {
            let result = try await service.renewBook(loanId: loan.loanId)
            if let idx = loans.firstIndex(where: { $0.id == loan.id }) {
                let updated = loans[idx]
                loans[idx] = LibraryLoanItem(
                    loanId: updated.loanId,
                    bibId: updated.bibId,
                    title: updated.title,
                    author: updated.author,
                    barCode: updated.barCode,
                    location: updated.location,
                    loanDate: updated.loanDate,
                    dueDate: result.dueDate.isEmpty ? updated.dueDate : result.dueDate,
                    renewTimes: updated.renewTimes + 1,
                    canRenewTimes: max(0, updated.canRenewTimes - 1)
                )
            }
            _ = try? await service.fetchLoanQuota()
            actionAlert = "《\(loan.title)》续借成功"
        } catch {
            actionAlert = error.localizedDescription
        }
        isLoading = false
    }

    private func renewAll() async {
        isLoading = true
        do {
            let result = try await service.renewAllBooks()
            await loadLoans()
            actionAlert = "续借完成：成功 \(result.successCount) 本，失败 \(result.failureCount) 本"
        } catch {
            actionAlert = error.localizedDescription
        }
        isLoading = false
    }

    private func openWeb(title: String, hashPath: String) {
        Task {
            try? await service.ensureSession()
            webRoute = WebDestination(title: title, url: LibraryConstants.webURL(hashPath: hashPath))
        }
    }
}

private extension LibraryLoanItem {
    init(
        loanId: String,
        bibId: String,
        title: String,
        author: String,
        barCode: String,
        location: String,
        loanDate: String,
        dueDate: String,
        renewTimes: Int,
        canRenewTimes: Int
    ) {
        let json: [String: Any] = [
            "loanId": loanId,
            "bibId": bibId,
            "title": title,
            "author": author,
            "barCode": barCode,
            "location": location,
            "loanDate": loanDate,
            "dueDate": dueDate,
            "renewTimes": renewTimes,
            "canRenewTimes": canRenewTimes
        ]
        let data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data("{}".utf8)
        let decoded = try? JSONDecoder().decode(LibraryLoanItem.self, from: data)
        self = decoded!
    }
}
