import SwiftUI

struct CampusNoticeSubscriptionsSheet: View {
    var isOnboarding = false
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var service = CampusNoticeService.shared
    @State private var searchText = ""

    private func filteredSources(for category: CampusNoticeCategory) -> [CampusNoticeSource] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return service.sources.filter { source in
            guard source.category == category else { return false }
            if q.isEmpty { return true }
            return source.name.localizedCaseInsensitiveContains(q)
                || source.shortName.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()

                XAmbientTopGlow(color: .indigo, secondaryColor: Color.indigo.opacity(0.45), height: 160)

                List {
                    ForEach(CampusNoticeCategory.allCases) { category in
                        let group = filteredSources(for: category)
                        if !group.isEmpty {
                            Section(category.title) {
                                ForEach(group) { source in
                                    Button {
                                        service.toggleSubscription(source.id)
                                    } label: {
                                        HStack(spacing: 12) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(source.name)
                                                    .font(.subheadline)
                                                    .foregroundStyle(.primary)
                                            }
                                            Spacer()
                                            Image(systemName: service.isSubscribed(source.id) ? "checkmark.circle.fill" : "circle")
                                                .font(.title3)
                                                .foregroundStyle(service.isSubscribed(source.id) ? Color.indigo : Color.secondary.opacity(0.45))
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
            .searchable(text: $searchText, prompt: "搜索学院或部门")
            .navigationTitle(isOnboarding ? "选择订阅通知源" : "订阅管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        service.completeSubscriptionOnboarding()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onDisappear {
                service.completeSubscriptionOnboarding()
            }
        }
    }
}
