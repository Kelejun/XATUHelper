import SwiftUI

struct CampusNoticesView: View {
    @ObservedObject private var service = CampusNoticeService.shared
    @State private var selectedFilter: Filter = .all
    @State private var searchText = ""
    @State private var showsSubscriptions = false
    @State private var initialSubscriptionsSnapshot: Set<String> = []

    private enum Filter: Hashable {
        case all
        case unread
        case source(String)
    }

    private var filteredItems: [CampusNoticeItem] {
        service.items.filter { item in
            switch selectedFilter {
            case .all:
                break
            case .unread:
                if service.isRead(item.id) { return false }
            case .source(let id):
                if item.sourceID != id { return false }
            }

            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !q.isEmpty {
                return item.title.localizedCaseInsensitiveContains(q)
                    || item.sourceName.localizedCaseInsensitiveContains(q)
                    || item.sourceShortName.localizedCaseInsensitiveContains(q)
            }
            return true
        }
    }

    private var activeSourceID: String? {
        if case .source(let id) = selectedFilter { return id }
        return nil
    }

    private var unreadCount: Int {
        service.items.reduce(0) { $0 + (service.isRead($1.id) ? 0 : 1) }
    }

    var body: some View {
        Group {
            if service.subscribedSourceIDs.isEmpty {
                ContentUnavailableView {
                    Label("还没有订阅通知源", systemImage: "newspaper")
                } description: {
                    Text("选择你关注的学院或校级部门，通知会按时间聚合在这里。")
                } actions: {
                    Button("选择订阅") {
                        openSubscriptions()
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                VStack(spacing: 0) {
                    searchBar
                    filterStrip

                    List {
                        if !service.failures.isEmpty {
                            failureBannerSection
                        }

                        if !filteredItems.isEmpty {
                            Section {
                                ForEach(filteredItems) { item in
                                    NavigationLink {
                                        CampusNoticeDetailView(item: item)
                                    } label: {
                                        noticeRow(item)
                                    }
                                }
                            }

                            if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                               selectedFilter != .unread,
                               service.canLoadMore(forSourceID: activeSourceID) {
                                loadMoreSection
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .contentMargins(.top, 8, for: .scrollContent)
                    .refreshable {
                        await service.refresh()
                    }
                    .overlay {
                        if filteredItems.isEmpty && !service.isRefreshing {
                            ContentUnavailableView {
                                Label(searchText.isEmpty ? "暂无通知" : "没有匹配的通知", systemImage: "tray")
                            } description: {
                                Text(searchText.isEmpty ? "下拉刷新试试，或调整筛选条件。" : "换个关键词试试。")
                            } actions: {
                                if selectedFilter != .all {
                                    Button("查看全部") {
                                        selectedFilter = .all
                                    }
                                } else {
                                    Button("刷新") {
                                        Task { await service.refresh() }
                                    }
                                }
                            }
                        }
                    }
                }
                .background(Color(.systemGroupedBackground))
            }
        }
        .navigationTitle("通知公告")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    openSubscriptions()
                } label: {
                    Label("订阅", systemImage: "slider.horizontal.3")
                }
            }
        }
        .sheet(isPresented: $showsSubscriptions, onDismiss: {
            service.completeSubscriptionOnboarding()
            if service.subscribedSourceIDs != initialSubscriptionsSnapshot {
                if case .source(let id) = selectedFilter, !service.isSubscribed(id) {
                    selectedFilter = .all
                }
                Task { await service.refresh() }
            }
        }) {
            CampusNoticeSubscriptionsSheet(isOnboarding: service.needsSubscriptionOnboarding)
        }
        .task {
            if service.needsSubscriptionOnboarding {
                openSubscriptions()
            } else {
                await service.refreshIfNeeded()
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.subheadline)
            TextField("搜索标题或发布单位", text: $searchText)
                .textFieldStyle(.plain)
                .submitLabel(.search)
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
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(Color(.systemGroupedBackground))
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: "全部", isSelected: selectedFilter == .all) {
                    selectedFilter = .all
                }
                filterChip(
                    title: unreadCount > 0 ? "未读 \(unreadCount)" : "未读",
                    isSelected: selectedFilter == .unread
                ) {
                    selectedFilter = .unread
                }
                ForEach(service.subscribedSources) { source in
                    filterChip(
                        title: source.shortName,
                        isSelected: selectedFilter == .source(source.id)
                    ) {
                        selectedFilter = .source(source.id)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(.systemGroupedBackground))
    }

    private var failureBannerSection: some View {
        Section {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "wifi.exclamationmark")
                    .foregroundStyle(.orange)
                    .font(.subheadline)
                    .padding(.top, 2)
                Text("部分源本次未获取到最新内容：" + service.failures.map { "\($0.sourceName)(\($0.message))" }.joined(separator: "、"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
        }
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? Color.accentColor : Color(.secondarySystemGroupedBackground))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var loadMoreSection: some View {
        Section {
            Button {
                Task { await service.loadMore(forSourceID: activeSourceID) }
            } label: {
                HStack(spacing: 8) {
                    Spacer()
                    if service.isLoadingMore {
                        ProgressView()
                        Text("正在加载更早通知…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("加载更早通知")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)
            .disabled(service.isLoadingMore || service.isRefreshing)
            .onAppear {
                guard !service.isRefreshing && !service.isLoadingMore else { return }
                Task { await service.loadMore(forSourceID: activeSourceID) }
            }
        }
    }

    private func noticeRow(_ item: CampusNoticeItem) -> some View {
        let isRead = service.isRead(item.id)
        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.title)
                    .font(.subheadline.weight(isRead ? .regular : .medium))
                    .foregroundStyle(isRead ? .secondary : .primary)
                    .lineLimit(3)

                HStack(spacing: 8) {
                    Text(item.sourceShortName)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.12))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Capsule())

                    Text(item.publishedDate)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()

                    Spacer()
                }
            }

            if isRead {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("已读")
            }
        }
        .padding(.vertical, 3)
    }

    private func openSubscriptions() {
        initialSubscriptionsSnapshot = service.subscribedSourceIDs
        showsSubscriptions = true
    }
}
