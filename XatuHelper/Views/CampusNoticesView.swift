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
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .blue, secondaryColor: .indigo, height: 220)

            if service.subscribedSourceIDs.isEmpty {
                ScrollView {
                    VStack(spacing: 14) {
                        XIconBadge(systemName: "newspaper.fill", tint: .blue, size: 52)
                        Text("还没有订阅通知源")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("选择你关注的学院或校级部门，通知会按时间聚合在这里。")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("选择订阅") {
                            openSubscriptions()
                        }
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                    .padding(.horizontal, 20)
                    .xCard(tint: .blue, tintStrength: 0.10)
                    .padding(.horizontal, 20)
                    .padding(.top, 40)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 0) {
                    searchBar
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity)
                    filterStrip

                    ScrollView {
                        LazyVStack(spacing: 12) {
                            if !service.failures.isEmpty {
                                failureBannerSection
                            }

                            if filteredItems.isEmpty && !service.isRefreshing {
                                VStack(spacing: 12) {
                                    XIconBadge(systemName: "tray.fill", tint: .blue, size: 52)
                                    Text(searchText.isEmpty ? "暂无通知" : "没有匹配的通知")
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text(searchText.isEmpty ? "下拉刷新试试，或调整筛选条件。" : "换个关键词试试。")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                    if selectedFilter != .all {
                                        Button("查看全部") {
                                            selectedFilter = .all
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .padding(.top, 4)
                                    } else {
                                        Button("刷新") {
                                            Task { await service.refresh() }
                                        }
                                        .buttonStyle(.bordered)
                                        .padding(.top, 4)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 36)
                                .padding(.horizontal, 20)
                                .xCard(tint: .blue, tintStrength: 0.06)
                            } else {
                                ForEach(filteredItems) { item in
                                    NavigationLink {
                                        CampusNoticeDetailView(item: item)
                                    } label: {
                                        noticeRow(item)
                                    }
                                    .buttonStyle(XCardPressStyle())
                                }

                                if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                   selectedFilter != .unread,
                                   service.canLoadMore(forSourceID: activeSourceID) {
                                    loadMoreSection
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
                        await service.refresh()
                    }
                }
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
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .xCard(cornerRadius: XRadius.callout)
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 4)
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
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var failureBannerSection: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .foregroundStyle(.orange)
                .font(.subheadline)
                .padding(.top, 1)
            Text("部分源本次未获取到最新内容：" + service.failures.map { "\($0.sourceName)(\($0.message))" }.joined(separator: "、"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(14)
        .xCard(tint: .orange, tintStrength: 0.14, cornerRadius: XRadius.callout)
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    isSelected ? Color.blue : Color(.secondarySystemGroupedBackground),
                    in: Capsule()
                )
                .overlay {
                    if !isSelected {
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                    }
                }
                .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private var loadMoreSection: some View {
        Button {
            Task { await service.loadMore(forSourceID: activeSourceID) }
        } label: {
            HStack(spacing: 8) {
                if service.isLoadingMore {
                    ProgressView()
                    Text("正在加载更早通知…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("加载更早通知")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.blue)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .xCard(cornerRadius: XRadius.callout)
        }
        .buttonStyle(XCardPressStyle())
        .disabled(service.isLoadingMore || service.isRefreshing)
        .onAppear {
            guard !service.isRefreshing && !service.isLoadingMore else { return }
            Task { await service.loadMore(forSourceID: activeSourceID) }
        }
    }

    private func noticeRow(_ item: CampusNoticeItem) -> some View {
        let isRead = service.isRead(item.id)
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 7) {
                    if !isRead {
                        Circle()
                            .fill(Color.blue)
                            .frame(width: 6, height: 6)
                            .padding(.top, 6)
                    }
                    Text(item.title)
                        .font(.subheadline.weight(isRead ? .regular : .semibold))
                        .foregroundStyle(isRead ? .secondary : .primary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }

                HStack(spacing: 8) {
                    Text(item.sourceShortName)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.blue.opacity(isRead ? 0.08 : 0.12), in: Capsule())
                        .foregroundStyle(isRead ? Color.secondary : Color.blue)

                    Text(item.publishedDate)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()

                    Spacer(minLength: 0)
                }
            }

            if isRead {
                Image(systemName: "checkmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("已读")
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .xCard(tint: isRead ? nil : .blue, tintStrength: 0.05, cornerRadius: XRadius.callout)
    }

    private func openSubscriptions() {
        initialSubscriptionsSnapshot = service.subscribedSourceIDs
        showsSubscriptions = true
    }
}
