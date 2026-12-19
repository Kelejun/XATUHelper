import SwiftUI
import UIKit

/// 添加或编辑日程、作业、自定义考试、线上考试、线上学习的统一表单。
struct ScheduleItemEditorSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let editingItem: ScheduleItem?
    let allowedKinds: [ScheduleItemKind]
    let onSaved: (() -> Void)?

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

    private let initialResolvedDeadline: Date?
    private let initialOrderedKinds: [ScheduleItemKind]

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
            self.initialResolvedDeadline = resolvedDDL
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
            self.initialResolvedDeadline = nil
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
            Form {
                if let item = editingItem, item.source == .chaoxing {
                    Section("学习通来源") {
                        LabeledContent("数据来源", value: "学习通自动同步")
                        if let statusText = item.remoteStatusText, !statusText.isEmpty {
                            LabeledContent("远端状态", value: statusText)
                        }
                        if let urlString = item.sourceURL, !urlString.isEmpty {
                            Button {
                                showingChaoxingWeb = true
                            } label: {
                                Label("在学习通中查看", systemImage: "safari")
                            }
                        }
                    }
                }

                if allowedKinds.count > 1 {
                    Section {
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(initialOrderedKinds) { option in
                                        let selected = option == kind
                                        Button {
                                            withAnimation(.snappy(duration: 0.22)) {
                                                switchKind(to: option)
                                                proxy.scrollTo(option, anchor: .leading)
                                            }
                                        } label: {
                                            Label(option.label, systemImage: option.systemImage)
                                                .font(.subheadline.weight(selected ? .semibold : .regular))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .foregroundStyle(selected ? .white : .primary)
                                                .background(
                                                    selected ? Color.accentColor : Color(.tertiarySystemFill),
                                                    in: Capsule()
                                                )
                                        }
                                        .buttonStyle(.plain)
                                        .id(option)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                        .listRowBackground(Color.clear)
                    }
                }

                Section {
                    HStack(spacing: 12) {
                        Image(systemName: kind.systemImage)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 36, height: 36)
                            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        TextField(titlePlaceholder, text: $title, axis: .vertical)
                            .font(.title3.weight(.semibold))
                            .lineLimit(1...3)
                    }
                    .padding(.vertical, 4)

                    if kind == .homework || kind == .onlineExam || kind == .onlineStudy {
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
                                        .foregroundStyle(Color.accentColor)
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
                                            withAnimation(.snappy(duration: 0.2)) {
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
                                                    active ? Color.accentColor : Color(.tertiarySystemFill),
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
                                                .foregroundStyle(Color.accentColor)
                                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }

                Section {
                    timeSectionContent
                }

                if let item = editingItem,
                   item.source == .chaoxing,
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
                                Text("待完成章节明细")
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

                Section {
                    TextField(locationPlaceholder, text: $location)
                    if kind == .customExam {
                        TextField("座位号（可选）", text: $seat)
                    }
                    TextField("备注（可选）", text: $note, axis: .vertical)
                        .lineLimit(2...5)
                }

                if editingItem != nil {
                    Section {
                        Button(role: .destructive) {
                            showsDeleteConfirm = true
                        } label: {
                            Text("删除\(kind.shortLabel)")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .confirmationDialog("确定删除这条\(kind.label)吗？", isPresented: $showsDeleteConfirm, titleVisibility: .visible) {
                            Button("删除", role: .destructive) {
                                if let editingItem {
                                    app.deleteScheduleItem(id: editingItem.id)
                                }
                                dismiss()
                            }
                            Button("取消", role: .cancel) {}
                        }
                    }
                }
            }
            .navigationTitle(editingItem == nil ? "添加\(kind.label)" : "编辑\(kind.label)")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .listSectionSpacing(.custom(14))
            .tint(.accentColor)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(!canSave)
                }
            }
            .sheet(isPresented: $showingChaoxingWeb) {
                if let urlString = editingItem?.sourceURL {
                    ChaoxingWebViewSheet(title: title.isEmpty ? "学习通" : title, urlString: urlString)
                }
            }
            .sheet(isPresented: $showingCoursePicker) {
                ScheduleCoursePickerSheet(
                    courses: rankedSuggestedCourses,
                    selectedCourse: $courseName
                )
                .presentationDetents([.medium, .large])
            }
            .animation(.snappy(duration: 0.22), value: kind)
            .animation(.snappy(duration: 0.22), value: hasDeadline)
            .animation(.snappy(duration: 0.22), value: hasOpenWindow)
        }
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
                            isSelected ? Color.accentColor : Color(.tertiarySystemFill),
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

        var item = editingItem ?? ScheduleItem(kind: kind, title: finalTitle)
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
        dismiss()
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
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
