import SwiftUI

/// 学习通同步管理与课程任务点进度明细页面。
struct ChaoxingSyncView: View {
    @EnvironmentObject private var app: AppState

    @State private var showingLogin = false
    @State private var showingDisconnectDialog = false
    @State private var showsCompletedCourses = false
    @State private var activeWebLink: ChaoxingWebLink?

    private struct ChaoxingWebLink: Identifiable {
        let id = UUID()
        let title: String
        let urlString: String
    }

    private var courseSyncReasons: [String: ChaoxingCourseSyncReason] {
        app.chaoxingCourseSyncReasons()
    }

    private var activeSyncedCourseCount: Int {
        let reasons = courseSyncReasons
        return app.chaoxingCourses.filter { reasons[$0.id]?.shouldFetch == true }.count
    }

    private var pendingCourses: [ChaoxingCourseProgress] {
        app.chaoxingCourses
            .filter { $0.pendingTaskPoints > 0 }
            .sorted {
                if $0.pendingTaskPoints != $1.pendingTaskPoints {
                    return $0.pendingTaskPoints > $1.pendingTaskPoints
                }
                return $0.courseName < $1.courseName
            }
    }

    private var completedCourses: [ChaoxingCourseProgress] {
        let reasons = courseSyncReasons
        return app.chaoxingCourses
            .filter { $0.pendingTaskPoints <= 0 && (reasons[$0.id]?.shouldFetch == true) }
            .sorted { $0.courseName < $1.courseName }
    }

    private var totalPendingTasks: Int {
        pendingCourses.reduce(0) { $0 + $1.pendingTaskPoints }
    }

    var body: some View {
        List {
            connectionSection

            if let error = app.chaoxingError, !error.isEmpty {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(app.chaoxingAuthExpired ? .orange : .red)
                }
            }

            if !app.chaoxingWarnings.isEmpty {
                Section("部分课程同步提示") {
                    ForEach(app.chaoxingWarnings, id: \.self) { warning in
                        Text(warning)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !pendingCourses.isEmpty {
                Section {
                    ForEach(pendingCourses) { course in
                        courseDisclosureRow(course)
                    }
                } header: {
                    HStack {
                        Text("待完成任务点")
                        Spacer()
                        Text("共 \(totalPendingTasks) 个")
                            .monospacedDigit()
                    }
                    .textCase(nil)
                }
            }

            if !completedCourses.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showsCompletedCourses) {
                        ForEach(completedCourses) { course in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(course.courseName)
                                        .font(.subheadline)
                                    if !course.clazzName.isEmpty && course.clazzName != course.courseName {
                                        Text(course.clazzName)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if let pageURL = course.coursePageURL {
                                    Button("打开") {
                                        activeWebLink = ChaoxingWebLink(title: course.courseName, urlString: pageURL)
                                    }
                                    .font(.caption)
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                    } label: {
                        HStack {
                            Text("已清零任务点课程")
                            Spacer()
                            Text("\(completedCourses.count) 门")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(.secondary)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("学习通同步")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            if app.isChaoxingConnected {
                await app.syncChaoxing(force: true)
            }
        }
        .sheet(isPresented: $showingLogin) {
            ChaoxingLoginSheet()
        }
        .sheet(item: $activeWebLink) { link in
            ChaoxingWebViewSheet(title: link.title, urlString: link.urlString)
        }
        .confirmationDialog("退出学习通同步", isPresented: $showingDisconnectDialog, titleVisibility: .visible) {
            Button("退出并清除已同步条目", role: .destructive) {
                app.disconnectChaoxing(removeSyncedItems: true)
            }
            Button("仅断开连接（保留已同步条目）") {
                app.disconnectChaoxing(removeSyncedItems: false)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("手动添加的日程、作业与考试不会受到影响。")
        }
    }

    private var connectionSection: some View {
        Section("连接状态") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: statusIconName)
                        .font(.title2)
                        .foregroundStyle(statusTint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(statusTitle)
                            .font(.headline)
                        Text(statusSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                if app.chaoxingSyncing {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(app.chaoxingSyncProgress ?? "正在同步学习通…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.vertical, 4)

            if app.isChaoxingConnected {
                NavigationLink {
                    ChaoxingCourseSelectionView()
                } label: {
                    HStack(spacing: 8) {
                        actionLabel("管理同步课程", systemImage: "line.3.horizontal.decrease.circle")
                        Spacer()
                        if !app.chaoxingCourses.isEmpty {
                            Text("已开启 \(activeSyncedCourseCount)/\(app.chaoxingCourses.count) 门")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }

                Button {
                    Task { await app.syncChaoxing(force: true) }
                } label: {
                    actionLabel("立即同步", systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(app.chaoxingSyncing)

                Button {
                    showingLogin = true
                } label: {
                    actionLabel("重新登录学习通", systemImage: "person.badge.key")
                }
                .disabled(app.chaoxingSyncing)

                Button(role: .destructive) {
                    showingDisconnectDialog = true
                } label: {
                    actionLabel("退出学习通", systemImage: "rectangle.portrait.and.arrow.right")
                        .foregroundStyle(app.chaoxingSyncing ? .red.opacity(0.4) : .red)
                }
                .tint(.red)
                .disabled(app.chaoxingSyncing)
            } else {
                Button {
                    showingLogin = true
                } label: {
                    actionLabel(app.chaoxingAuthExpired ? "重新登录学习通" : "登录学习通", systemImage: "person.crop.circle.badge.plus")
                }
            }
        }
    }

    private func actionLabel(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .frame(width: 24, alignment: .center)
            Text(title)
        }
    }

    private func courseDisclosureRow(_ course: ChaoxingCourseProgress) -> some View {
        DisclosureGroup {
            if let pageURL = course.coursePageURL {
                Button {
                    activeWebLink = ChaoxingWebLink(title: course.courseName, urlString: pageURL)
                } label: {
                    Label("打开课程首页", systemImage: "safari")
                        .font(.subheadline)
                }
            }
            ForEach(course.leaves) { leaf in
                HStack(spacing: 8) {
                    Text(leafTitle(leaf))
                        .font(.caption)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text("\(leaf.pendingCount) 个")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.teal)
                }
            }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(course.courseName)
                        .font(.body.weight(.medium))
                    if !course.clazzName.isEmpty && course.clazzName != course.courseName {
                        Text(course.clazzName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Text("\(course.pendingTaskPoints)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.teal)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.teal.opacity(0.12), in: Capsule())
            }
        }
    }

    private func leafTitle(_ leaf: ChaoxingTaskPointLeaf) -> String {
        let num = leaf.chapterNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = leaf.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if num.isEmpty { return name.isEmpty ? "未命名章节" : name }
        if name.isEmpty { return num }
        return "\(num) \(name)"
    }

    private var statusIconName: String {
        if app.chaoxingAuthExpired { return "exclamationmark.triangle.fill" }
        if app.isChaoxingConnected { return "checkmark.icloud.fill" }
        return "icloud.slash"
    }

    private var statusTint: Color {
        if app.chaoxingAuthExpired { return .orange }
        if app.isChaoxingConnected { return .teal }
        return .secondary
    }

    private var statusTitle: String {
        if app.chaoxingAuthExpired { return "学习通登录态已失效" }
        if app.isChaoxingConnected { return "已连接学习通" }
        return "尚未连接学习通"
    }

    private var statusSubtitle: String {
        if app.chaoxingAuthExpired {
            return "请重新登录以恢复作业、考试和任务点自动同步"
        }
        if app.isChaoxingConnected {
            var parts: [String] = []
            if let uid = app.chaoxingAccountHint, !uid.isEmpty {
                parts.append("UID \(uid)")
            }
            if let syncedAt = app.chaoxingSyncedAt {
                parts.append("上次同步 \(Self.syncTimeText(syncedAt))")
            } else {
                parts.append("尚未完成首次同步")
            }
            return parts.joined(separator: " · ")
        }
        return "登录后自动同步学习通作业、线上考试与课程未完成任务点"
    }

    private static let syncTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = ExamRecord.campusCalendar
        formatter.timeZone = ExamRecord.campusCalendar.timeZone
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    private static func syncTimeText(_ date: Date) -> String {
        syncTimeFormatter.string(from: date)
    }
}

/// 弹窗包装器，供日程页面右上角入口快速呼出学习通同步页。
struct ChaoxingSyncSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ChaoxingSyncView()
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

/// 学习通同步课程范围管理页：支持手动开关任意课程与按需扫描全量未结课课程。
private struct ChaoxingCourseSelectionView: View {
    @EnvironmentObject private var app: AppState

    @State private var searchText = ""
    @State private var loadingCourseIDs: Set<String> = []

    private var filteredCourses: [ChaoxingCourseProgress] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return app.chaoxingCourses }
        return app.chaoxingCourses.filter {
            $0.courseName.localizedCaseInsensitiveContains(query)
                || $0.clazzName.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        let reasons = app.chaoxingCourseSyncReasons()
        let active = filteredCourses.filter { reasons[$0.id]?.shouldFetch == true }
        let skipped = filteredCourses.filter { reasons[$0.id]?.shouldFetch != true }

        List {
            Section {
                Button {
                    Task { await app.syncChaoxing(force: true, includeAllActive: true) }
                } label: {
                    HStack(spacing: 8) {
                        Label("扫描全部未结课课程", systemImage: "sparkle.magnifyingglass")
                        Spacer()
                        if app.chaoxingSyncing {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                }
                .disabled(app.chaoxingSyncing)

                if !app.chaoxingTrackedCourseIDs.isEmpty || !app.chaoxingExcludedCourseIDs.isEmpty {
                    Button {
                        Task { await app.resetChaoxingCourseSelection() }
                    } label: {
                        Label("恢复智能默认筛选", systemImage: "arrow.counterclockwise")
                    }
                    .disabled(app.chaoxingSyncing)
                }
            } footer: {
                Text("默认仅同步本学期课表、有进行中作业/考试及手动开启的课程；若漏掉纯网课可点击一次全量扫描。")
            }

            if !active.isEmpty {
                Section {
                    ForEach(active) { course in
                        courseToggleRow(
                            course: course,
                            reason: reasons[course.id] ?? .currentTimetable,
                            isOn: true
                        )
                    }
                } header: {
                    Text("正在同步（\(active.count) 门）")
                        .textCase(nil)
                }
            }

            if !skipped.isEmpty {
                Section {
                    ForEach(skipped) { course in
                        courseToggleRow(
                            course: course,
                            reason: reasons[course.id] ?? .inactiveHistory,
                            isOn: false
                        )
                    }
                } header: {
                    Text("未同步 / 历史课程（\(skipped.count) 门）")
                        .textCase(nil)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("同步课程范围")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "搜索课程或班级")
        .overlay {
            if app.chaoxingCourses.isEmpty {
                ContentUnavailableView {
                    Label("暂无课程列表", systemImage: "books.vertical")
                } description: {
                    Text("完成一次学习通同步后，可在这里按课程控制同步范围")
                }
            }
        }
    }

    private func courseToggleRow(
        course: ChaoxingCourseProgress,
        reason: ChaoxingCourseSyncReason,
        isOn: Bool
    ) -> some View {
        let isBusy = loadingCourseIDs.contains(course.id)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(course.courseName)
                        .font(.body)
                        .lineLimit(2)
                    if isOn && course.pendingTaskPoints > 0 {
                        Text("\(course.pendingTaskPoints)")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.teal)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Color.teal.opacity(0.12), in: Capsule())
                    }
                }

                HStack(spacing: 6) {
                    Text(reason.label)
                        .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
                    if !course.clazzName.isEmpty && course.clazzName != course.courseName {
                        Text("· \(course.clazzName)")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            if isBusy {
                ProgressView()
                    .controlSize(.small)
            } else {
                Toggle(course.courseName, isOn: Binding(
                    get: { isOn },
                    set: { nextValue in
                        guard nextValue != isOn else { return }
                        loadingCourseIDs.insert(course.id)
                        Task {
                            await app.setChaoxingCourseSyncEnabled(course.id, enabled: nextValue)
                            loadingCourseIDs.remove(course.id)
                        }
                    }
                ))
                .labelsHidden()
            }
        }
        .padding(.vertical, 2)
    }
}
