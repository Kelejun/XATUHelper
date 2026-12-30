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
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .blue, secondaryColor: Color.blue.opacity(0.45), height: 220)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if isLoading && detail == nil {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("正在加载书目信息…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                        .padding(.horizontal, 20)
                        .xCard()
                    } else if let errorText, detail == nil {
                        VStack(spacing: 12) {
                            XIconBadge(systemName: "exclamationmark.triangle.fill", tint: .orange, size: 52)
                            Text("加载失败")
                                .font(.headline)
                            Text(errorText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button("重试") {
                                Task { await loadData() }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.blue)
                            .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .padding(.horizontal, 20)
                        .xCard(tint: .orange, tintStrength: 0.08)
                    } else if let detail {
                        headerCard(detail)
                        holdingsSection
                        detailEntriesSection(detail)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 24)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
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
        VStack(alignment: .leading, spacing: 12) {
            XCardHeader(
                systemName: "book.fill",
                tint: .blue,
                title: "馆藏书目",
                trailing: "可借 \(availableCount) / \(holdings.count)",
                showsChevron: false
            )

            Text(detail.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
                .textSelection(.enabled)

            VStack(alignment: .leading, spacing: 6) {
                if !detail.author.isEmpty {
                    Label(detail.author, systemImage: "person")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if !detail.publisher.isEmpty {
                    let pub = detail.pubYear.isEmpty ? detail.publisher : "\(detail.publisher) · \(detail.pubYear)"
                    Label(pub, systemImage: "building.2")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !detail.callNo.isEmpty || !detail.isbn.isEmpty {
                Divider()

                HStack(alignment: .top, spacing: 16) {
                    if !detail.callNo.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("索书号")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(detail.callNo)
                                .font(.subheadline.monospaced().weight(.medium))
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                        }
                    }

                    if !detail.isbn.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("ISBN")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(detail.isbn)
                                .font(.caption.monospaced())
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                        }
                    }

                    Spacer(minLength: 0)
                }
            }
        }
        .padding(20)
        .xCard(tint: .blue, tintStrength: 0.12)
    }

    private var holdingsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            XCardHeader(
                systemName: "building.columns.fill",
                tint: .blue,
                title: "馆藏分布",
                trailing: "\(holdings.count) 册",
                showsChevron: false
            )

            if holdings.isEmpty {
                Text("暂无馆藏复本信息")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 20)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(holdings.enumerated()), id: \.element.id) { index, item in
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.locationName.isEmpty ? item.library : item.locationName)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)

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
                                .monospacedDigit()

                                if !item.vol.isEmpty {
                                    Text("卷期：\(item.vol)")
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }

                            Spacer(minLength: 8)

                            Text(item.status.isEmpty ? (item.isAvailable ? "可借" : "不可借") : item.status)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .foregroundStyle(item.isAvailable ? .green : .secondary)
                                .background(
                                    (item.isAvailable ? Color.green : Color.gray).opacity(0.14),
                                    in: Capsule()
                                )
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .padding(.vertical, 10)

                        if index < holdings.count - 1 {
                            Divider()
                        }
                    }
                }
            }
        }
        .padding(20)
        .xCard()
    }

    @ViewBuilder
    private func detailEntriesSection(_ detail: LibraryBookDetail) -> some View {
        if !detail.detailEntries.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                XCardHeader(
                    systemName: "doc.text.fill",
                    tint: .secondary,
                    title: "编目详情",
                    showsChevron: false
                )

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(detail.detailEntries.enumerated()), id: \.offset) { index, entry in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.key)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(entry.value)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                        }
                        .padding(.vertical, 9)

                        if index < detail.detailEntries.count - 1 {
                            Divider()
                        }
                    }
                }
            }
            .padding(20)
            .xCard()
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
