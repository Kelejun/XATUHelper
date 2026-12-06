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
        Group {
            if isLoading && detail == nil {
                ProgressView("正在加载活动详情…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, detail == nil {
                ContentUnavailableView {
                    Label("加载失败", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("重试") {
                        Task { await load() }
                    }
                    Button("在网页中打开") {
                        showsWebFallback = true
                    }
                }
            } else if let detail {
                detailList(detail)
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
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    if let logoURL = URL(string: d.logo), logoURL.scheme?.hasPrefix("http") == true {
                        AsyncImage(url: logoURL) { phase in
                            switch phase {
                            case .success(let image):
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: .infinity, maxHeight: 180)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            default:
                                EmptyView()
                            }
                        }
                    }

                    Text(d.name)
                        .font(.title3.weight(.semibold))

                    HStack(spacing: 8) {
                        if !d.classifyName.isEmpty {
                            badge(d.classifyName, color: .teal)
                        }
                        if !d.hoursText.isEmpty {
                            let unit = service.userInfo?.effectiveHourUnit ?? "学时"
                            badge("\(d.hoursText) \(unit)", color: .orange)
                        }
                        if d.applyStatus != nil {
                            badge("已报名", color: .green)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Section("活动信息") {
                if !d.startTime.isEmpty || !d.endTime.isEmpty {
                    infoRow("活动时间", value: formatRange(start: d.startTime, end: d.endTime))
                }
                if !d.enrollStartTime.isEmpty || !d.enrollEndTime.isEmpty {
                    infoRow("报名时间", value: formatRange(start: d.enrollStartTime, end: d.enrollEndTime))
                }
                if !d.address.isEmpty {
                    infoRow("活动地点", value: d.address)
                }
                if let limit = d.limitCount, limit > 0 {
                    let countText = d.enrollCount.map { "\($0) / \(limit)" } ?? "限 \(limit) 人"
                    infoRow("人数名额", value: countText)
                }
                if !d.organizerRaw.isEmpty {
                    infoRow("主办单位", value: d.organizerRaw)
                }
                if !d.manager.isEmpty {
                    infoRow("负责人", value: d.manager)
                }
                if !d.contact.isEmpty {
                    infoRow("联系方式", value: d.contact)
                }
            }

            if !d.plainIntroduce.isEmpty {
                Section("活动简介") {
                    Text(d.plainIntroduce)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }

            Section {
                actionControls(d)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }
        }
        .refreshable {
            await load()
        }
    }

    @ViewBuilder
    private func actionControls(_ d: XgYjActivityDetail) -> some View {
        if d.applyStatus != nil {
            Button {
                showsWebFallback = true
            } label: {
                Label("在网页中查看 / 签到", systemImage: "safari")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button(role: .destructive) {
                cancelReason = ""
                showsCancelPrompt = true
            } label: {
                if actionInFlight {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Text("取消报名").frame(maxWidth: .infinity)
                }
            }
            .disabled(actionInFlight)
        } else if d.enrollMaterial == 1 {
            Button {
                showsWebFallback = true
            } label: {
                Label("需提交材料，前往网页报名", systemImage: "doc.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        } else {
            Button {
                Task { await performEnroll() }
            } label: {
                if actionInFlight {
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    Text("立即报名").frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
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
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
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
