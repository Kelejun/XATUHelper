import SwiftUI

struct XgYjActivityDetailView: View {
    let activityID: String
    let initialTitle: String

    @ObservedObject private var service = XgYjService.shared
    @State private var detail: XgYjActivityDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var actionInFlight = false
    @State private var actionFeedback: String?
    @State private var showsCancelPrompt = false
    @State private var cancelReason = ""
    @State private var showsWebFallback = false

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .purple, secondaryColor: Color.purple.opacity(0.45), height: 220)

            Group {
                if isLoading && detail == nil {
                    ScrollView {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("正在加载活动详情…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                        .padding(.horizontal, 20)
                        .xCard()
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity)
                    }
                } else if let errorMessage, detail == nil {
                    ScrollView {
                        VStack(spacing: 12) {
                            XIconBadge(systemName: "exclamationmark.triangle.fill", tint: .orange, size: 52)
                            Text("加载失败")
                                .font(.headline)
                            Text(errorMessage)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            HStack(spacing: 10) {
                                Button("重试") {
                                    Task { await load() }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.purple)
                                Button("在网页中打开") {
                                    showsWebFallback = true
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .padding(.horizontal, 20)
                        .xCard(tint: .orange, tintStrength: 0.08)
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                        .frame(maxWidth: 760)
                        .frame(maxWidth: .infinity)
                    }
                } else if let detail {
                    detailList(detail)
                }
            }
        }
        .navigationTitle(detail?.name ?? initialTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showsWebFallback = true
                } label: {
                    Image(systemName: "safari")
                }
                .accessibilityLabel("在网页中打开")
            }
        }
        .task(id: activityID) {
            await load()
        }
        .sheet(isPresented: $showsWebFallback) {
            WebSheet(
                title: detail?.name ?? initialTitle,
                urlString: detail?.webRoute ?? "https://win.9xueqi.com/#/ActivityShow/\(activityID)",
                localStorageSeed: service.localStorageSeed()
            )
        }
        .alert("提示", isPresented: Binding(
            get: { actionFeedback != nil },
            set: { if !$0 { actionFeedback = nil } }
        )) {
            Button("好", role: .cancel) { actionFeedback = nil }
        } message: {
            Text(actionFeedback ?? "")
        }
        .alert("取消报名", isPresented: $showsCancelPrompt) {
            if detail?.applyStatus == 2 {
                TextField("请填写取消原因", text: $cancelReason)
            }
            Button("确认取消", role: .destructive) {
                Task { await performCancel() }
            }
            Button("再想想", role: .cancel) {}
        } message: {
            Text(detail?.applyStatus == 2 ? "当前活动需要审核或说明原因，确认取消报名吗？" : "确认取消本次活动报名吗？")
        }
    }

    private func detailList(_ d: XgYjActivityDetail) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    if let logoURL = URL(string: d.logo), logoURL.scheme?.hasPrefix("http") == true {
                        AsyncImage(url: logoURL) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: .infinity, maxHeight: 180)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
                            default:
                                EmptyView()
                            }
                        }
                    }

                    Text(d.name)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)

                    HStack(spacing: 8) {
                        if !d.classifyName.isEmpty {
                            badge(d.classifyName, color: .purple)
                        }
                        if !d.hoursText.isEmpty {
                            let unit = service.userInfo?.effectiveHourUnit ?? "学时"
                            badge("\(d.hoursText) \(unit)", color: .orange)
                        }
                        if d.applyStatus != nil {
                            badge("已报名", color: .green)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(20)
                .xCard(tint: .purple, tintStrength: 0.12)

                let rows = activityInfoRows(d)
                if !rows.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(systemName: "info.circle.fill", tint: .purple, title: "活动信息", showsChevron: false)

                        VStack(spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                                infoRow(row.label, value: row.value)
                                    .padding(.vertical, 9)

                                if index < rows.count - 1 {
                                    Divider()
                                }
                            }
                        }
                    }
                    .padding(20)
                    .xCard()
                }

                if !d.plainIntroduce.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(systemName: "doc.text.fill", tint: .secondary, title: "活动简介", showsChevron: false)

                        Text(d.plainIntroduce)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(20)
                    .xCard()
                }

                VStack(spacing: 10) {
                    actionControls(d)
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable {
            await load()
        }
    }

    private func activityInfoRows(_ d: XgYjActivityDetail) -> [(label: String, value: String)] {
        var rows: [(String, String)] = []
        if !d.startTime.isEmpty || !d.endTime.isEmpty {
            rows.append(("活动时间", formatRange(start: d.startTime, end: d.endTime)))
        }
        if !d.enrollStartTime.isEmpty || !d.enrollEndTime.isEmpty {
            rows.append(("报名时间", formatRange(start: d.enrollStartTime, end: d.enrollEndTime)))
        }
        if !d.address.isEmpty {
            rows.append(("活动地点", d.address))
        }
        if let limit = d.limitCount, limit > 0 {
            let countText = d.enrollCount.map { "\($0) / \(limit)" } ?? "限 \(limit) 人"
            rows.append(("人数名额", countText))
        }
        if !d.organizerRaw.isEmpty {
            rows.append(("主办单位", d.organizerRaw))
        }
        if !d.manager.isEmpty {
            rows.append(("负责人", d.manager))
        }
        if !d.contact.isEmpty {
            rows.append(("联系方式", d.contact))
        }
        return rows
    }

    @ViewBuilder
    private func actionControls(_ d: XgYjActivityDetail) -> some View {
        if d.applyStatus != nil {
            Button {
                showsWebFallback = true
            } label: {
                Label("在网页中查看 / 签到", systemImage: "safari")
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(.purple)

            Button(role: .destructive) {
                cancelReason = ""
                showsCancelPrompt = true
            } label: {
                if actionInFlight {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Text("取消报名")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .tint(.red)
            .disabled(actionInFlight)
        } else if d.enrollMaterial == 1 {
            Button {
                showsWebFallback = true
            } label: {
                Label("需提交材料，前往网页报名", systemImage: "doc.badge.plus")
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(.purple)
        } else {
            Button {
                Task { await performEnroll() }
            } label: {
                if actionInFlight {
                    ProgressView()
                        .tint(.white)
                        .frame(maxWidth: .infinity)
                } else {
                    Text("立即报名")
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(.purple)
            .disabled(actionInFlight)
        }
    }

    private func infoRow(_ label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color.opacity(0.12), in: Capsule())
    }

    private func formatRange(start: String, end: String) -> String {
        if !start.isEmpty && !end.isEmpty {
            return "\(start) 至 \(end)"
        }
        return start.isEmpty ? end : start
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            detail = try await service.fetchActivityDetail(id: activityID)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func performEnroll() async {
        actionInFlight = true
        defer { actionInFlight = false }
        do {
            try await service.enrollActivity(id: activityID)
            actionFeedback = "报名成功"
            await load()
        } catch {
            actionFeedback = error.localizedDescription
        }
    }

    private func performCancel() async {
        actionInFlight = true
        defer { actionInFlight = false }
        do {
            try await service.cancelActivity(id: activityID, applyInfo: cancelReason)
            actionFeedback = "已取消报名"
            await load()
        } catch {
            actionFeedback = error.localizedDescription
        }
    }
}
