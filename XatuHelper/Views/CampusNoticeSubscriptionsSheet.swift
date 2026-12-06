import SwiftUI

struct CampusNoticeSubscriptionsSheet: View {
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
                                            .foregroundStyle(service.isSubscribed(source.id) ? Color.accentColor : Color.secondary.opacity(0.5))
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
            .searchable(text: $searchText, prompt: "搜索学院或部门")
            .navigationTitle("订阅管理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Text("已选 \(service.subscribedSourceIDs.count) 个")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
