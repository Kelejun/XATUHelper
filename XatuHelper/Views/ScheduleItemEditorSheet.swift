import SwiftUI
import UIKit

/// 日程与待办统一弹层：已有条目默认打开详情页（按需切入编辑），新建条目直接进入编辑表单。
struct ScheduleItemEditorSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let editingItem: ScheduleItem?
    let allowedKinds: [ScheduleItemKind]
    let onSaved: (() -> Void)?

    @State private var isEditing: Bool
    @State private var selectedDetent: PresentationDetent

    @State private var kind: ScheduleItemKind
    @State private var title: String
    @State private var courseName: String
    @State private var isAllDay: Bool
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var hasDeadline: Bool
    @State private var deadline: Date
    @State private var hasOpenWindow: Bool
    @State private var hasDurationLimit: Bool
    @State private var durationMinutes: Int
    @State private var hasRemainingTasks: Bool
    @State private var remainingTaskCount: Int
    @State private var location: String
    @State private var seat: String
    @State private var note: String
    @State private var showsDeleteConfirm = false
    @State private var showingChaoxingWeb = false
    @State private var showsChaoxingLeaves = false
    @State private var showingCoursePicker = false
    @State private var resetManualDeadline = false
    @State private var isApplyingRestore = false

    @State private var initialResolvedDeadline: Date?
    private let initialOrderedKinds: [ScheduleItemKind]
    private let initialDate: Date

    init(
        editingItem: ScheduleItem? = nil,
        initialKind: ScheduleItemKind = .homework,
        initialCourseName: String = "",
        initialDate: Date = Date(),
        allowedKinds: [ScheduleItemKind] = ScheduleItemKind.allCases,
        onSaved: (() -> Void)? = nil
    ) {
        self.editingItem = editingItem
        let kinds = allowedKinds.isEmpty ? ScheduleItemKind.allCases : allowedKinds
        self.allowedKinds = kinds
        self.onSaved = onSaved
        self.initialDate = initialDate
        _isEditing = State(initialValue: editingItem == nil)
        _selectedDetent = State(initialValue: editingItem == nil ? .large : .medium)

        let calendar = ExamRecord.campusCalendar
        let baseStart = Self.defaultStartDate(for: initialDate, in: calendar)
        let baseDeadline = Self.defaultDeadline(for: initialDate, in: calendar)

        if let item = editingItem {
            let resolvedKind = kinds.contains(item.kind) ? item.kind : kinds[0]
            self.initialOrderedKinds = [resolvedKind] + kinds.filter { $0 != resolvedKind }
            _kind = State(initialValue: resolvedKind)
            _title = State(initialValue: item.title)
            _courseName = State(initialValue: item.courseName)
            _isAllDay = State(initialValue: item.isAllDay)
            let s = item.startDate ?? baseStart
            _startDate = State(initialValue: s)
            _endDate = State(initialValue: item.endDate ?? s.addingTimeInterval(item.kind == .customExam ? 7200 : 3600))
            let resolvedDDL = item.resolvedDeadline
            _initialResolvedDeadline = State(initialValue: resolvedDDL)
            _hasDeadline = State(initialValue: resolvedDDL != nil || item.source == .manual)
            _deadline = State(initialValue: resolvedDDL ?? baseDeadline)
            _hasOpenWindow = State(initialValue: item.kind == .onlineExam && item.startDate != nil)
            _hasDurationLimit = State(initialValue: (item.durationMinutes ?? 0) > 0)
            _durationMinutes = State(initialValue: max(15, item.durationMinutes ?? 90))
            _hasRemainingTasks = State(initialValue: item.remainingTaskCount != nil)
            _remainingTaskCount = State(initialValue: max(0, item.remainingTaskCount ?? 3))
            _location = State(initialValue: item.location)
            _seat = State(initialValue: item.seat)
            _note = State(initialValue: item.note)
        } else {
            let resolvedKind = kinds.contains(initialKind) ? initialKind : kinds[0]
            self.initialOrderedKinds = [resolvedKind] + kinds.filter { $0 != resolvedKind }
            _kind = State(initialValue: resolvedKind)
            _title = State(initialValue: "")
            _courseName = State(initialValue: initialCourseName)
            _isAllDay = State(initialValue: false)
            _startDate = State(initialValue: baseStart)
            _endDate = State(initialValue: baseStart.addingTimeInterval(resolvedKind == .customExam ? 7200 : 3600))
            _initialResolvedDeadline = State(initialValue: nil)
            _hasDeadline = State(initialValue: true)
            _deadline = State(initialValue: baseDeadline)
            _hasOpenWindow = State(initialValue: false)
            _hasDurationLimit = State(initialValue: false)
            _durationMinutes = State(initialValue: 90)
            _hasRemainingTasks = State(initialValue: resolvedKind == .onlineStudy)
            _remainingTaskCount = State(initialValue: 3)
            _location = State(initialValue: "")
            _seat = State(initialValue: "")
            _note = State(initialValue: "")
        }
    }

    private var currentItem: ScheduleItem? {
        guard let editingItem else { return nil }
        return app.scheduleItems.first(where: { $0.id == editingItem.id }) ?? editingItem
    }

    private var canSave: Bool {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty { return true }
        if kind == .onlineStudy && !courseName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return false
    }

    var body: some View {
        NavigationStack {
            Group {
                if let item = currentItem {
                    detailView(for: item)
                        .navigationTitle(detailTitleText(for: item))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button {
                                    dismiss()
                                } label: {
                                    Image(systemName: "xmark")
                                }
                                .accessibilityLabel("关闭")
                            }
                            ToolbarItem(placement: .primaryAction) {
                                Button {
                                    enterEditMode()
                                } label: {
                                    Image(systemName: "square.and.pencil")
                                }
                                .accessibilityLabel("编辑")
                            }
                        }
                        .navigationDestination(isPresented: $isEditing) {
                            editorForm
                                .navigationTitle("编辑\(kind.label)")
                                .navigationBarTitleDisplayMode(.inline)
                                .navigationBarBackButtonHidden(true)
                                .toolbar {
                                    ToolbarItem(placement: .cancellationAction) {
                                        Button {
                                            isEditing = false
                                        } label: {
                                            Image(systemName: "xmark")
                                        }
                                        .accessibilityLabel("取消")
                                    }
                                    ToolbarItem(placement: .confirmationAction) {
                                        Button {
                                            save()
                                        } label: {
                                            Image(systemName: "checkmark")
                                        }
                                        .disabled(!canSave)
                                        .accessibilityLabel("保存")
                                    }
                                }
                        }
                } else {
                    editorForm
                        .navigationTitle("添加\(kind.label)")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button {
                                    dismiss()
                                } label: {
                                    Image(systemName: "xmark")
                                }
                                .accessibilityLabel("取消")
                            }
                            ToolbarItem(placement: .confirmationAction) {
                                Button {
                                    save()
                                } label: {
                                    Image(systemName: "checkmark")
                                }
                                .disabled(!canSave)
                                .accessibilityLabel("保存")
                            }
                        }
                }
            }
            .sheet(isPresented: $showingChaoxingWeb) {
                let webTitle = currentItem?.title ?? title
                if let urlString = currentItem?.sourceURL ?? editingItem?.sourceURL {
                    ChaoxingWebViewSheet(title: webTitle.isEmpty ? "学习通" : webTitle, urlString: urlString)
                }
            }
            .sheet(isPresented: $showingCoursePicker) {
                ScheduleCoursePickerSheet(
                    courses: rankedSuggestedCourses,
                    selectedCourse: $courseName
                )
                .presentationDetents([.medium, .large])
            }
            .confirmationDialog(
                "确定删除这条\((currentItem?.kind ?? kind).label)吗？",
                isPresented: $showsDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("删除", role: .destructive) {
                    if let targetID = currentItem?.id ?? editingItem?.id {
                        app.deleteScheduleItem(id: targetID)
                    }
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large], selection: $selectedDetent)
        .presentationDragIndicator(.visible)
    }

    private func detailTitleText(for item: ScheduleItem) -> String {
        "\(item.displayTypeLabel)详情"
    }

    // MARK: - 详情视图（查看优先）

    @ViewBuilder
    private func detailView(for item: ScheduleItem) -> some View {
        let accent = ScheduleView.color(for: item.kind)
        let now = Date()

        List {
            // 头部摘要
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: item.kind.systemImage)
                            Text(item.displayTypeLabel)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(accent.opacity(0.12), in: Capsule())

                        if item.source == .chaoxing {
                            if let remoteStatus = item.remoteStatusText, !remoteStatus.isEmpty {
                                let statusColor: Color = remoteStatus == "待批阅" ? .indigo : .secondary
                                Text(remoteStatus)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(statusColor)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(statusColor.opacity(0.12), in: Capsule())
                            } else {
                                Text("学习通")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color(.tertiarySystemFill), in: Capsule())
                            }
                        }

                        if let status = detailStatusBadge(for: item, now: now) {
                            HStack(spacing: 3) {
                                if let icon = status.icon {
                                    Image(systemName: icon)
                                }
                                Text(status.text)
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(status.tint)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(status.tint.opacity(0.12), in: Capsule())
                        }
                    }

                    Text(item.title)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(item.isCompleted && item.kind.supportsCompletion ? .secondary : .primary)
                        .strikethrough(item.isCompleted && item.kind.supportsCompletion)
                        .textSelection(.enabled)

                    if !item.courseName.isEmpty {
                        Text(item.courseName)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                .listRowBackground(Color.clear)
            }

            // 主操作区（学习通作业链接依赖 App 原生 JSBridge，不提供内嵌打开入口）
            let isChaoxingHomework = item.externalID?.hasPrefix("work:") == true
            let hasWebAction = item.source == .chaoxing && !isChaoxingHomework && !(item.sourceURL ?? "").isEmpty
            if item.kind.supportsCompletion || hasWebAction {
                Section {
                    HStack(spacing: 10) {
                        if item.kind.supportsCompletion {
                            if item.isCompleted {
                                Button {
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                    withAnimation(.snappy(duration: 0.25)) {
                                        app.toggleScheduleItemCompleted(id: item.id)
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "checkmark.circle.fill")
                                        Text("已完成")
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(accent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                                }
                                .buttonStyle(.bordered)
                                .tint(accent)
                            } else {
                                Button {
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                    withAnimation(.snappy(duration: 0.25)) {
                                        app.toggleScheduleItemCompleted(id: item.id)
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "checkmark.circle")
                                        Text("标记已完成")
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(accent)
                            }
                        }

                        if hasWebAction {
                            Button {
                                showingChaoxingWeb = true
                            } label: {
                                Label("在学习通中打开", systemImage: "safari")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                            }
                            .buttonStyle(.bordered)
                            .tint(.accentColor)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
                }
            }

            // 核心信息卡片（有值才显示）
            Section {
                detailTimeRows(for: item)

                if let mins = item.durationMinutes, mins > 0 {
                    detailInfoRow(title: "答题限时", value: "\(mins) 分钟", icon: "timer")
                }

                if let taskLabel = item.remainingTaskLabel {
                    detailInfoRow(title: "任务进度", value: taskLabel, icon: "checklist", valueColor: .teal)
                }

                let trimmedLocation = item.location.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedLocation.isEmpty && !(item.source == .chaoxing && trimmedLocation == "学习通") {
                    detailInfoRow(
                        title: item.kind == .customExam ? "考场" : "地点",
                        value: trimmedLocation,
                        icon: "mappin.and.ellipse"
                    )
                }

                if item.kind == .customExam && !item.seat.isEmpty {
                    detailInfoRow(title: "座位号", value: item.seat, icon: "chair")
                }

                if !item.note.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "note.text")
                                .frame(width: 18, alignment: .center)
                            Text("备注")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Text(item.note)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 2)
                }
            }

            // 学习通课程章节明细
            if item.source == .chaoxing,
               let leaves = chaoxingCourseLeaves(for: item),
               !leaves.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showsChaoxingLeaves) {
                        ForEach(leaves) { leaf in
                            HStack {
                                Text(leaf.chapterNumber.isEmpty ? leaf.name : "\(leaf.chapterNumber) \(leaf.name)")
                                    .font(.caption)
                                Spacer()
                                Text("\(leaf.pendingCount) 个")
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.teal)
                            }
                        }
                    } label: {
                        HStack {
                            Label("待完成章节明细", systemImage: "list.bullet.indent")
                            Spacer()
                            Text("\(leaves.count) 节")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    .tint(.secondary)
                }
            }

            // 次要操作
            Section {
                if item.kind.isDeadlineBased && !item.isCompleted && item.resolvedDeadline != nil {
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        withAnimation(.snappy(duration: 0.22)) {
                            app.postponeScheduleItemDeadline(id: item.id, byDays: 1)
                        }
                    } label: {
                        Label("推迟 1 天", systemImage: "calendar.badge.plus")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                Button(role: .destructive) {
                    showsDeleteConfirm = true
                } label: {
                    Label("删除\(item.kind.shortLabel)", systemImage: "trash")
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .tint(.red)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.custom(14))
        .contentMargins(.top, 16, for: .scrollContent)
    }

    @ViewBuilder
    private func detailTimeRows(for item: ScheduleItem) -> some View {
        switch item.kind {
        case .event:
            if let start = item.startDate {
                if item.isAllDay {
                    let end = max(start, item.endDate ?? start)
                    let value = ExamRecord.campusCalendar.isDate(start, inSameDayAs: end)
                        ? Self.dateOnlyString(start) + "（全天）"
                        : "\(Self.dateOnlyString(start)) 至 \(Self.dateOnlyString(end))（全天）"
                    detailInfoRow(title: "时间", value: value, icon: "calendar")
                } else {
                    detailInfoRow(title: "开始时间", value: Self.dateTimeString(start), icon: "clock")
                    if let end = item.endDate, end > start {
                        detailInfoRow(title: "结束时间", value: Self.dateTimeString(end), icon: "clock.fill")
                    }
                }
            }

        case .customExam:
            if let start = item.startDate {
                detailInfoRow(title: "开考时间", value: Self.dateTimeString(start), icon: "clock")
            }
            if let end = item.endDate {
                detailInfoRow(title: "结束时间", value: Self.dateTimeString(end), icon: "clock.fill")
            }

        case .homework, .onlineExam, .onlineStudy:
            if item.kind == .onlineExam, let openDate = item.startDate {
                detailInfoRow(title: "开放时间", value: Self.dateTimeString(openDate), icon: "calendar")
            }
            if let ddl = item.resolvedDeadline {
                detailInfoRow(title: "截止时间", value: Self.dateTimeString(ddl), icon: "clock")
            } else {
                detailInfoRow(title: "截止时间", value: "未设置", icon: "clock", valueColor: .secondary)
            }
            if item.source == .chaoxing && item.manualDeadline {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已自定义截止时间")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        if let synced = item.syncedChaoxingDeadline {
                            Text("学习通同步：\(Self.dateTimeString(synced))")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.leading, 24)
                    Spacer(minLength: 8)
                    Button("恢复同步") {
                        restoreChaoxingDeadlineImmediately(for: item)
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
        }
    }

    private func detailInfoRow(
        title: String,
        value: String,
        icon: String,
        valueColor: Color = .primary
    ) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .frame(width: 18, alignment: .center)
                Text(title)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 8)

            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(valueColor)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
                .textSelection(.enabled)
        }
    }

    private func detailStatusBadge(for item: ScheduleItem, now: Date) -> (text: String, tint: Color, icon: String?)? {
        if item.kind.supportsCompletion && item.isCompleted {
            return ("已完成", .green, "checkmark.circle.fill")
        }
        guard item.kind.isDeadlineBased, let deadline = item.resolvedDeadline else { return nil }
        let diff = deadline.timeIntervalSince(now)
        if diff < 0 {
            let hours = max(1, Int(-diff / 3600))
            let text = hours >= 24 ? "已逾期 \(hours / 24) 天" : "已逾期 \(hours) 小时"
            return (text, .red, "exclamationmark.circle.fill")
        } else if diff < 3600 {
            let mins = max(1, Int(diff / 60))
            return ("还剩 \(mins) 分钟", .orange, "flame.fill")
        } else if diff < 24 * 3600 {
            let hours = max(1, Int(diff / 3600))
            return ("还剩 \(hours) 小时", .orange, nil)
        } else {
            let days = Int(diff / (24 * 3600))
            return ("还剩 \(days) 天", .secondary, nil)
        }
    }

    private func enterEditMode() {
        if let item = currentItem {
            loadFormState(from: item)
        }
        isEditing = true
        withAnimation(.easeOut(duration: 0.22)) {
            selectedDetent = .large
        }
    }

    private func loadFormState(from item: ScheduleItem) {
        let calendar = ExamRecord.campusCalendar
        let baseStart = Self.defaultStartDate(for: initialDate, in: calendar)
        let baseDeadline = Self.defaultDeadline(for: initialDate, in: calendar)

        let resolvedKind = allowedKinds.contains(item.kind) ? item.kind : allowedKinds[0]
        kind = resolvedKind
        title = item.title
        courseName = item.courseName
        isAllDay = item.isAllDay
        let s = item.startDate ?? baseStart
        startDate = s
        endDate = item.endDate ?? s.addingTimeInterval(item.kind == .customExam ? 7200 : 3600)
        let resolvedDDL = item.resolvedDeadline
        initialResolvedDeadline = resolvedDDL
        hasDeadline = resolvedDDL != nil || item.source == .manual
        deadline = resolvedDDL ?? baseDeadline
        hasOpenWindow = item.kind == .onlineExam && item.startDate != nil
        hasDurationLimit = (item.durationMinutes ?? 0) > 0
        durationMinutes = max(15, item.durationMinutes ?? 90)
        hasRemainingTasks = item.remainingTaskCount != nil
        remainingTaskCount = max(0, item.remainingTaskCount ?? 3)
        location = item.location
        seat = item.seat
        note = item.note
        resetManualDeadline = false
        isApplyingRestore = false
    }

    private func restoreChaoxingDeadlineImmediately(for item: ScheduleItem) {
        var updated = item
        updated.manualDeadline = false
        updated.deadline = item.syncedChaoxingDeadline
        app.upsertScheduleItem(updated)
        UISelectionFeedbackGenerator().selectionChanged()
        if item.kind != .onlineStudy && item.syncedChaoxingDeadline == nil && app.isChaoxingConnected {
            Task { await app.syncChaoxingTasksOnly() }
        }
    }

    // MARK: - 编辑表单

    private var editorForm: some View {
        let accent = ScheduleView.color(for: kind)

        return ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                if let item = editingItem, item.source == .chaoxing {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("学习通来源")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 32)
                        editorCard {
                            LabeledContent("数据来源", value: "学习通自动同步")
                            if let statusText = item.remoteStatusText, !statusText.isEmpty {
                                Divider()
                                LabeledContent("远端状态", value: statusText)
                            }
                            if item.externalID?.hasPrefix("work:") != true,
                               let urlString = item.sourceURL, !urlString.isEmpty {
                                Divider()
                                Button {
                                    showingChaoxingWeb = true
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "safari")
                                        Text("在学习通中查看")
                                    }
                                    .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                }

                if allowedKinds.count > 1 {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(initialOrderedKinds) { option in
                                    let selected = option == kind
                                    let optionColor = ScheduleView.color(for: option)
                                    Button {
                                        withAnimation(.snappy(duration: 0.2)) {
                                            switchKind(to: option)
                                            proxy.scrollTo(option, anchor: .leading)
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: option.systemImage)
                                            Text(option.label)
                                        }
                                        .font(.subheadline.weight(selected ? .semibold : .regular))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .foregroundStyle(selected ? .white : .primary)
                                        .background(
                                            selected ? optionColor : Color(.tertiarySystemFill),
                                            in: Capsule()
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .id(option)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 2)
                        }
                    }
                }

                editorCard {
                    HStack(spacing: 12) {
                        Image(systemName: kind.systemImage)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(accent)
                            .frame(width: 36, height: 36)
                            .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        TextField(titlePlaceholder, text: $title, axis: .vertical)
                            .font(.title3.weight(.semibold))
                            .lineLimit(1...3)
                    }

                    if kind == .homework || kind == .onlineExam || kind == .onlineStudy {
                        Divider()
                        HStack(spacing: 8) {
                            TextField("关联课程（可选）", text: $courseName)

                            if !courseName.isEmpty {
                                Button {
                                    courseName = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.tertiary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("清除关联课程")
                            }

                            if !app.suggestedCourseNames.isEmpty {
                                Button {
                                    showingCoursePicker = true
                                } label: {
                                    Image(systemName: "list.bullet")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(accent)
                                        .frame(width: 28, height: 28)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("选择课程")
                            }
                        }

                        let rankedCourses = rankedSuggestedCourses
                        if !rankedCourses.isEmpty {
                            let displayedCourses = Array(rankedCourses.prefix(6))

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(displayedCourses, id: \.self) { name in
                                        let active = courseName.trimmingCharacters(in: .whitespacesAndNewlines) == name
                                        Button {
                                            UISelectionFeedbackGenerator().selectionChanged()
                                            withAnimation(.snappy(duration: 0.18)) {
                                                courseName = active ? "" : name
                                            }
                                        } label: {
                                            Text(name)
                                                .font(.caption.weight(active ? .semibold : .regular))
                                                .lineLimit(1)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .foregroundStyle(active ? .white : .secondary)
                                                .background(
                                                    active ? accent : Color(.tertiarySystemFill),
                                                    in: Capsule()
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }

                                    if rankedCourses.count > displayedCourses.count {
                                        Button {
                                            showingCoursePicker = true
                                        } label: {
                                            Text("全部 (\(rankedCourses.count))")
                                                .font(.caption.weight(.medium))
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .foregroundStyle(accent)
                                                .background(accent.opacity(0.12), in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                }

                editorCard {
                    timeSectionContent
                }

                if let item = editingItem,
                   item.source == .chaoxing,
                   let leaves = chaoxingCourseLeaves(for: item),
                   !leaves.isEmpty {
                    editorCard {
                        DisclosureGroup(isExpanded: $showsChaoxingLeaves) {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(leaves) { leaf in
                                    HStack {
                                        Text(leaf.chapterNumber.isEmpty ? leaf.name : "\(leaf.chapterNumber) \(leaf.name)")
                                            .font(.caption)
                                        Spacer()
                                        Text("\(leaf.pendingCount) 个")
                                            .font(.caption.weight(.semibold))
                                            .monospacedDigit()
                                            .foregroundStyle(.teal)
                                    }
                                }
                            }
                            .padding(.top, 8)
                        } label: {
                            HStack {
                                Text("待完成章节明细")
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text("\(leaves.count) 节")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                        .tint(.secondary)
                    }
                }

                editorCard {
                    TextField(locationPlaceholder, text: $location)
                    if kind == .customExam {
                        Divider()
                        TextField("座位号（可选）", text: $seat)
                    }
                    Divider()
                    TextField("备注（可选）", text: $note, axis: .vertical)
                        .lineLimit(2...5)
                }

                if editingItem != nil {
                    editorCard {
                        Button(role: .destructive) {
                            showsDeleteConfirm = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "trash")
                                Text("删除\(kind.shortLabel)")
                            }
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .tint(.red)
                    }
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground))
        .scrollDismissesKeyboard(.interactively)
    }

    private func editorCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var rankedSuggestedCourses: [String] {
        ScheduleCourseMatcher.ranked(
            candidates: app.suggestedCourseNames,
            courseName: courseName,
            title: title
        )
    }

    @ViewBuilder
    private var timeSectionContent: some View {
        switch kind {
        case .event:
            Toggle("全天", isOn: $isAllDay)
            DatePicker(
                "开始",
                selection: $startDate,
                displayedComponents: isAllDay ? [.date] : [.date, .hourAndMinute]
            )
            .onChange(of: startDate) { _, next in
                if endDate < next {
                    endDate = next.addingTimeInterval(3600)
                }
            }
            if !isAllDay {
                DatePicker(
                    "结束",
                    selection: $endDate,
                    in: startDate...,
                    displayedComponents: [.date, .hourAndMinute]
                )
            }

        case .customExam:
            DatePicker("开考时间", selection: $startDate, displayedComponents: [.date, .hourAndMinute])
                .onChange(of: startDate) { _, next in
                    if endDate <= next {
                        endDate = next.addingTimeInterval(7200)
                    }
                }
            DatePicker("结束时间", selection: $endDate, in: startDate..., displayedComponents: [.date, .hourAndMinute])

        case .homework:
            Toggle("设置截止时间", isOn: $hasDeadline)
                .onChange(of: hasDeadline) { _, _ in
                    if !isApplyingRestore {
                        resetManualDeadline = false
                    }
                }
            if hasDeadline {
                DatePicker("截止时间", selection: $deadline, displayedComponents: [.date, .hourAndMinute])
                    .onChange(of: deadline) { _, next in
                        if !isApplyingRestore {
                            if let synced = editingItem?.syncedChaoxingDeadline,
                               resetManualDeadline,
                               abs(next.timeIntervalSince(synced)) < 1 {
                                return
                            }
                            resetManualDeadline = false
                        }
                    }
                quickDeadlineBar(minimumDate: nil)
            }
            restoreChaoxingDeadlineRow

        case .onlineExam:
            Toggle("填写开放时间", isOn: $hasOpenWindow)
            if hasOpenWindow {
                DatePicker("开放时间", selection: $startDate, displayedComponents: [.date, .hourAndMinute])
                    .onChange(of: startDate) { _, next in
                        if deadline < next {
                            deadline = next.addingTimeInterval(7200)
                        }
                    }
            }
            Toggle("设置截止时间", isOn: $hasDeadline)
                .onChange(of: hasDeadline) { _, _ in
                    if !isApplyingRestore {
                        resetManualDeadline = false
                    }
                }
            if hasDeadline {
                DatePicker(
                    "截止时间",
                    selection: $deadline,
                    in: hasOpenWindow ? startDate... : Date.distantPast...,
                    displayedComponents: [.date, .hourAndMinute]
                )
                .onChange(of: deadline) { _, next in
                    if !isApplyingRestore {
                        if let synced = editingItem?.syncedChaoxingDeadline,
                           resetManualDeadline,
                           abs(next.timeIntervalSince(synced)) < 1 {
                            return
                        }
                        resetManualDeadline = false
                    }
                }
                quickDeadlineBar(minimumDate: hasOpenWindow ? startDate : nil)
            }
            restoreChaoxingDeadlineRow
            Toggle("设置答题限时", isOn: $hasDurationLimit)
            if hasDurationLimit {
                Stepper("限时 \(durationMinutes) 分钟", value: $durationMinutes, in: 10...360, step: 10)
            }

        case .onlineStudy:
            Toggle("设置截止时间", isOn: $hasDeadline)
                .onChange(of: hasDeadline) { _, _ in
                    if !isApplyingRestore {
                        resetManualDeadline = false
                    }
                }
            if hasDeadline {
                DatePicker("截止时间", selection: $deadline, displayedComponents: [.date, .hourAndMinute])
                    .onChange(of: deadline) { _, next in
                        if !isApplyingRestore {
                            if let synced = editingItem?.syncedChaoxingDeadline,
                               resetManualDeadline,
                               abs(next.timeIntervalSince(synced)) < 1 {
                                return
                            }
                            resetManualDeadline = false
                        }
                    }
                quickDeadlineBar(minimumDate: nil)
            }
            restoreChaoxingDeadlineRow
            Toggle("记录剩余任务点数", isOn: $hasRemainingTasks)
            if hasRemainingTasks {
                Stepper("剩余 \(remainingTaskCount) 个任务点", value: $remainingTaskCount, in: 0...500)
            }
        }
    }

    @ViewBuilder
    private func quickDeadlineBar(minimumDate: Date?) -> some View {
        let presets = Self.deadlinePresets()
        let accent = ScheduleView.color(for: kind)
        ScheduleFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
            ForEach(presets, id: \.title) { preset in
                let isSelected = abs(deadline.timeIntervalSince(preset.date)) < 60
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    resetManualDeadline = false
                    if let minimumDate, preset.date < minimumDate {
                        deadline = minimumDate.addingTimeInterval(7200)
                    } else {
                        deadline = preset.date
                    }
                } label: {
                    Text(preset.title)
                        .font(.caption.weight(isSelected ? .semibold : .regular))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .foregroundStyle(isSelected ? .white : .secondary)
                        .background(
                            isSelected ? accent : Color(.tertiarySystemFill),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var restoreChaoxingDeadlineRow: some View {
        if let item = editingItem,
           item.source == .chaoxing,
           item.manualDeadline {
            if !resetManualDeadline {
                Button {
                    isApplyingRestore = true
                    resetManualDeadline = true
                    if let synced = item.syncedChaoxingDeadline {
                        hasDeadline = true
                        deadline = synced
                    } else {
                        hasDeadline = false
                    }
                    UISelectionFeedbackGenerator().selectionChanged()
                    Task { @MainActor in
                        await Task.yield()
                        isApplyingRestore = false
                    }
                } label: {
                    Label("恢复学习通同步时间", systemImage: "arrow.uturn.backward")
                        .font(.subheadline)
                }
            } else if item.syncedChaoxingDeadline != nil {
                Label("已恢复为学习通同步时间，点击保存生效", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.teal)
            } else if item.kind == .onlineStudy {
                Label("已恢复为学习通默认（未设截止时间），点击保存生效", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.teal)
            } else {
                Label("保存后将立即从学习通拉取同步时间", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundStyle(.teal)
            }
        }
    }

    static func deadlinePresets(now: Date = Date(), in calendar: Calendar = ExamRecord.campusCalendar) -> [(title: String, date: Date)] {
        ScheduleAggregator.deadlinePresets(now: now, in: calendar)
    }

    private var titlePlaceholder: String {
        switch kind {
        case .event: return "日程标题（如 班会 / 社团例会）"
        case .homework: return "作业或任务标题"
        case .customExam: return "考试名称（如 大学英语六级）"
        case .onlineExam: return "线上考试名称"
        case .onlineStudy: return "学习内容（如 章节任务点 / 线上课程）"
        }
    }

    private var locationPlaceholder: String {
        switch kind {
        case .event: return "地点（可选）"
        case .homework: return "提交平台（可选，如 学习通）"
        case .customExam: return "考场 / 地点（可选）"
        case .onlineExam: return "考试平台（可选，如 学习通 / 雨课堂）"
        case .onlineStudy: return "学习平台（可选，如 学习通 / 智慧树）"
        }
    }

    private func switchKind(to next: ScheduleItemKind) {
        let old = kind
        kind = next
        if old != .customExam && next == .customExam && endDate <= startDate {
            endDate = startDate.addingTimeInterval(7200)
        }
        if next == .onlineStudy && !hasRemainingTasks && editingItem == nil {
            hasRemainingTasks = true
        }
    }

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCourse = courseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmedTitle.isEmpty ? trimmedCourse : trimmedTitle
        guard !finalTitle.isEmpty else { return }

        let trimmedLocation = location.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSeat = seat.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)

        var item = currentItem ?? editingItem ?? ScheduleItem(kind: kind, title: finalTitle)
        item.kind = kind
        item.title = finalTitle
        item.courseName = (kind == .homework || kind == .onlineExam || kind == .onlineStudy) ? trimmedCourse : ""
        item.location = trimmedLocation
        item.seat = kind == .customExam ? trimmedSeat : ""
        item.note = trimmedNote

        switch kind {
        case .event:
            item.isAllDay = isAllDay
            item.startDate = startDate
            item.endDate = isAllDay ? startDate : max(startDate, endDate)
            item.deadline = nil
            item.durationMinutes = nil
            item.remainingTaskCount = nil
            item.isCompleted = false
            item.completedAt = nil

        case .customExam:
            item.isAllDay = false
            item.startDate = startDate
            item.endDate = max(startDate, endDate)
            item.deadline = nil
            item.durationMinutes = nil
            item.remainingTaskCount = nil
            item.isCompleted = false
            item.completedAt = nil

        case .homework:
            item.isAllDay = false
            item.startDate = nil
            item.endDate = nil
            applyDeadlineEdits(to: &item)
            item.durationMinutes = nil
            item.remainingTaskCount = nil

        case .onlineExam:
            item.isAllDay = false
            item.startDate = hasOpenWindow ? startDate : nil
            item.endDate = nil
            applyDeadlineEdits(to: &item)
            item.durationMinutes = hasDurationLimit ? durationMinutes : nil
            item.remainingTaskCount = nil

        case .onlineStudy:
            item.isAllDay = false
            item.startDate = nil
            item.endDate = nil
            applyDeadlineEdits(to: &item)
            item.durationMinutes = nil
            item.remainingTaskCount = hasRemainingTasks ? remainingTaskCount : nil
        }

        let needsRemoteDeadlineRefresh = resetManualDeadline
            && item.source == .chaoxing
            && item.kind != .onlineStudy
            && item.syncedChaoxingDeadline == nil

        app.upsertScheduleItem(item)
        if needsRemoteDeadlineRefresh && app.isChaoxingConnected {
            Task { await app.syncChaoxingTasksOnly() }
        }
        onSaved?()
        if editingItem != nil {
            isEditing = false
        } else {
            dismiss()
        }
    }

    private func applyDeadlineEdits(to item: inout ScheduleItem) {
        if resetManualDeadline {
            item.manualDeadline = false
            item.deadline = item.syncedChaoxingDeadline
            return
        }
        guard hasDeadline else {
            item.deadline = nil
            if initialResolvedDeadline != nil || item.syncedChaoxingDeadline != nil {
                item.manualDeadline = true
            }
            return
        }
        if let initial = initialResolvedDeadline, abs(deadline.timeIntervalSince(initial)) < 1 {
            return
        }
        item.deadline = deadline
        item.manualDeadline = true
    }

    private func chaoxingCourseLeaves(for item: ScheduleItem) -> [ChaoxingTaskPointLeaf]? {
        guard let extID = item.externalID, extID.hasPrefix("course:") else { return nil }
        let suffix = String(extID.dropFirst("course:".count))
        return app.chaoxingCourses.first(where: { $0.id == suffix })?.leaves
    }

    private static func defaultStartDate(for date: Date, in calendar: Calendar) -> Date {
        let now = Date()
        let dayStart = calendar.startOfDay(for: date)
        if calendar.isDate(date, inSameDayAs: now) {
            let comps = calendar.dateComponents([.hour], from: now)
            let nextHour = min(22, (comps.hour ?? 9) + 1)
            return calendar.date(byAdding: .hour, value: nextHour, to: dayStart) ?? date
        }
        return calendar.date(byAdding: .hour, value: 9, to: dayStart) ?? date
    }

    private static func defaultDeadline(for date: Date, in calendar: Calendar) -> Date {
        let dayStart = calendar.startOfDay(for: date)
        return calendar.date(byAdding: DateComponents(hour: 23, minute: 59), to: dayStart) ?? date
    }

    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = ExamRecord.campusCalendar
        formatter.timeZone = ExamRecord.campusCalendar.timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 EEE HH:mm"
        return formatter
    }()

    private static let dateOnlyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = ExamRecord.campusCalendar
        formatter.timeZone = ExamRecord.campusCalendar.timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 EEE"
        return formatter
    }()

    private static func dateTimeString(_ date: Date) -> String {
        dateTimeFormatter.string(from: date)
    }

    private static func dateOnlyString(_ date: Date) -> String {
        dateOnlyFormatter.string(from: date)
    }
}

private struct ScheduleCoursePickerSheet: View {
    @Environment(\.dismiss) private var dismiss

    let courses: [String]
    @Binding var selectedCourse: String
    @State private var query = ""

    private var filteredCourses: [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return courses }
        return courses.filter { $0.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationStack {
            List {
                if !selectedCourse.isEmpty {
                    Section {
                        Button("清除当前关联课程", role: .destructive) {
                            selectedCourse = ""
                            dismiss()
                        }
                    }
                }
                Section {
                    ForEach(filteredCourses, id: \.self) { course in
                        Button {
                            selectedCourse = course
                            dismiss()
                        } label: {
                            HStack {
                                Text(course)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selectedCourse == course {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索课程")
            .navigationTitle("选择关联课程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("关闭")
                }
            }
        }
    }
}
