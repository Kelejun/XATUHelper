import SwiftUI

struct LibraryBookDetailView: View {
    let bibId: String
    var initialTitle: String = "书目详情"

    @State private var detail: LibraryBookDetail?
    @State private var holdings: [LibraryHoldingItem] = []
    @State private var isLoading = true
    @State private var errorText: String?
    @State private var showWebSheet = false

    private var availableCount: Int {
        holdings.filter(\.isAvailable).count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if isLoading && detail == nil {
                    ProgressView("正在加载书目信息…")
                        .frame(maxWidth: .infinity, minHeight: 220)
                } else if let errorText, detail == nil {
                    ContentUnavailableView {
                        Label("加载失败", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(errorText)
                    } actions: {
                        Button("重试") {
                            Task { await loadData() }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 240)
                } else if let detail {
                    headerCard(detail)
                    holdingsSection
                    detailEntriesSection(detail)
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(detail?.title ?? initialTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("网页版") {
                    Task {
                        try? await LibraryService.shared.ensureSession()
                        showWebSheet = true
                    }
                }
                .font(.subheadline)
            }
        }
        .sheet(isPresented: $showWebSheet) {
            WebSheet(
                title: detail?.title ?? initialTitle,
                urlString: LibraryConstants.webURL(hashPath: "/searchDetailLocal/\(bibId)")
            )
        }
        .task {
            await loadData()
        }
    }

    private func headerCard(_ detail: LibraryBookDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(detail.title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)

            if !detail.author.isEmpty {
                Label(detail.author, systemImage: "person")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                if !detail.publisher.isEmpty {
                    let pub = detail.pubYear.isEmpty ? detail.publisher : "\(detail.publisher) · \(detail.pubYear)"
                    Label(pub, systemImage: "building.2")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            HStack(spacing: 16) {
                if !detail.callNo.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("索书号")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(detail.callNo)
                            .font(.subheadline.monospaced().weight(.medium))
                    }
                }
                if !detail.isbn.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ISBN")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(detail.isbn)
                            .font(.caption.monospaced())
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("馆藏复本")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("可借 \(availableCount) / \(holdings.count)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(availableCount > 0 ? .green : .secondary)
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var holdingsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("馆藏分布（\(holdings.count)）")
                .font(.headline)

            if holdings.isEmpty {
                Text("暂无馆藏复本信息")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 20)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                VStack(spacing: 10) {
                    ForEach(holdings) { item in
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.locationName.isEmpty ? item.library : item.locationName)
                                    .font(.subheadline.weight(.medium))
                                HStack(spacing: 10) {
                                    if !item.callNo.isEmpty {
                                        Text("索书号：\(item.callNo)")
                                    }
                                    if !item.barCode.isEmpty {
                                        Text("条码：\(item.barCode)")
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)

                                if !item.vol.isEmpty {
                                    Text("卷期：\(item.vol)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(item.status.isEmpty ? (item.isAvailable ? "可借" : "不可借") : item.status)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .foregroundStyle(item.isAvailable ? .green : .secondary)
                                .background(
                                    (item.isAvailable ? Color.green : Color.gray).opacity(0.14),
                                    in: Capsule()
                                )
                        }
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func detailEntriesSection(_ detail: LibraryBookDetail) -> some View {
        if !detail.detailEntries.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("编目详情")
                    .font(.headline)

                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(detail.detailEntries.enumerated()), id: \.offset) { _, entry in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.key)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(entry.value)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                        }
                        if entry.key != detail.detailEntries.last?.key {
                            Divider()
                        }
                    }
                }
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
    }

    private func loadData() async {
        isLoading = true
        errorText = nil
        do {
            async let detailTask = LibraryService.shared.fetchBookDetail(bibId: bibId)
            async let holdingsTask = LibraryService.shared.fetchBookHoldings(bibId: bibId)
            let (d, h) = try await (detailTask, holdingsTask)
            self.detail = d
            self.holdings = h
        } catch {
            self.errorText = error.localizedDescription
        }
        isLoading = false
    }
}
