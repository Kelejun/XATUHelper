import SwiftUI

struct CampusNoticeDetailView: View {
    let item: CampusNoticeItem

    @ObservedObject private var service = CampusNoticeService.shared
    @Environment(\.openURL) private var openURL
    @State private var detail: CampusNoticeDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showsOriginalWeb = false

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .indigo, secondaryColor: Color.indigo.opacity(0.45), height: 200)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    headerView

                    if isLoading {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("正在解析正文…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 44)
                        .padding(.horizontal, 20)
                        .xCard()
                    } else if let errorMessage {
                        fallbackCard(message: errorMessage, showsRetry: true)
                    } else if let detail, detail.isAccessRestricted {
                        fallbackCard(
                            title: "暂时无法查看此页面",
                            message: "该通知可能需要连接校园网后才能查看；如果您当前已连接校园网，则说明该页面确实无访问权限。",
                            showsRetry: true
                        )
                    } else if let detail, detail.blocks.isEmpty {
                        fallbackCard(message: "这篇通知暂无可提取的纯文本内容，可以直接查看原文。")
                    } else if let detail {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(detail.blocks) { block in
                                blockView(block)
                            }
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .xCard()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 24)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(item.sourceShortName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let url = URL(string: item.urlString) {
                    ShareLink(item: url) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
                Button("原文") {
                    showsOriginalWeb = true
                }
            }
        }
        .sheet(isPresented: $showsOriginalWeb) {
            WebSheet(title: item.sourceShortName, urlString: item.urlString)
        }
        .onAppear {
            service.markRead(item.id)
        }
        .task(id: item.id) {
            await load()
        }
    }

    private var headerView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
                .textSelection(.enabled)

            HStack(spacing: 10) {
                Text(item.sourceName)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.indigo.opacity(0.12), in: Capsule())
                    .foregroundStyle(.indigo)

                Text(item.publishedDate)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Spacer(minLength: 0)
            }
        }
        .padding(20)
        .xCard(tint: .indigo, tintStrength: 0.10)
    }

    @ViewBuilder
    private func blockView(_ block: CampusNoticeBlock) -> some View {
        switch block {
        case .paragraph(let text):
            Text(text)
                .font(.body)
                .lineSpacing(5)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

        case .image(let urlString, _):
            if let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
                    case .failure:
                        EmptyView()
                    case .empty:
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 20)
                    @unknown default:
                        EmptyView()
                    }
                }
            }

        case .table(let rows):
            tableView(rows: rows)

        case .attachment(let title, let urlString, let ext):
            attachmentCard(title: title, urlString: urlString, ext: ext)
        }
    }

    private func tableView(rows: [[String]]) -> some View {
        let colCount = rows.map(\.count).max() ?? 1
        return ScrollView(.horizontal, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(0..<colCount, id: \.self) { colIndex in
                            let cellText = colIndex < row.count ? row[colIndex] : ""
                            Text(cellText)
                                .font(rowIndex == 0 ? .caption.weight(.semibold) : .caption)
                                .textSelection(.enabled)
                                .frame(minWidth: 84, maxWidth: 220, alignment: .leading)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .overlay(
                                    Rectangle()
                                        .stroke(Color(.separator).opacity(0.4), lineWidth: 0.5)
                                )
                        }
                    }
                    .background(rowIndex == 0 ? Color(.tertiarySystemGroupedBackground) : Color(.secondarySystemGroupedBackground))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous)
                    .stroke(Color(.separator).opacity(0.6), lineWidth: 0.5)
            )
        }
    }

    private func attachmentCard(title: String, urlString: String, ext: String?) -> some View {
        Button {
            if let url = URL(string: urlString) {
                openURL(url)
            }
        } label: {
            HStack(spacing: 12) {
                XIconBadge(systemName: attachmentIcon(for: ext), tint: .indigo, size: 36)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(ext.map { "\($0.uppercased()) 附件 · 点击打开或下载" } ?? "附件 · 点击打开或下载")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)
                Image(systemName: "arrow.down.circle")
                    .foregroundStyle(.indigo)
            }
            .padding(12)
            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
            }
        }
        .buttonStyle(XCardPressStyle())
    }

    private func attachmentIcon(for ext: String?) -> String {
        switch ext?.lowercased() {
        case "pdf": return "doc.richtext"
        case "xls", "xlsx", "csv": return "tablecells"
        case "zip", "rar", "7z": return "doc.zipper"
        default: return "paperclip"
        }
    }

    private func fallbackCard(
        title: String? = nil,
        message: String,
        showsRetry: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                if showsRetry {
                    Button {
                        Task { await load(forceRefresh: true) }
                    } label: {
                        Text("重试")
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                Button {
                    showsOriginalWeb = true
                } label: {
                    Label("查看原文", systemImage: "safari")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
            }
        }
        .padding(20)
        .xCard(tint: .indigo, tintStrength: 0.06)
    }

    private func load(forceRefresh: Bool = false) async {
        isLoading = true
        errorMessage = nil
        do {
            detail = try await service.loadDetail(for: item, forceRefresh: forceRefresh)
        } catch {
            errorMessage = "正文解析失败（\(error.localizedDescription)），可直接查看原文。"
        }
        isLoading = false
    }
}
