import SwiftUI

/// 学习通同步管理与课程任务点进度明细页面。
struct ChaoxingSyncView: View {
    @EnvironmentObject private var app: AppState

    @State private var showingLogin = false
    @State private var showingDisconnectDialog = false
    @State private var showsCompletedCourses = false
    @State private var expandedCourseIDs: Set<String> = []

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
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .teal, secondaryColor: .cyan, height: 220)

            ScrollView {
                VStack(spacing: 14) {
                    connectionCard

                    if let error = app.chaoxingError, !error.isEmpty {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(app.chaoxingAuthExpired ? .orange : .red)
                                .font(.subheadline)
                                .padding(.top, 1)
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.primary)
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .xCard(
                            tint: app.chaoxingAuthExpired ? .orange : .red,
                            tintStrength: 0.12,
                            cornerRadius: XRadius.callout
                        )
                    }

                    if !app.chaoxingWarnings.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            XCardHeader(
                                systemName: "info.circle.fill",
                                tint: .orange,
                                title: "部分课程同步提示",
                                showsChevron: false
                            )

                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(app.chaoxingWarnings, id: \.self) { warning in
                                    Text(warning)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .xCard(tint: .orange, tintStrength: 0.08, cornerRadius: XRadius.callout)
                    }

                    if !pendingCourses.isEmpty {
                        pendingCoursesCard
                    }

                    if !completedCourses.isEmpty {
                        completedCoursesCard
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 24)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .refreshable {
                if app.isChaoxingConnected {
                    await app.syncChaoxing(force: true)
                }
            }
        }
        .navigationTitle("学习通同步")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingLogin) {
            ChaoxingLoginSheet()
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

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                XIconBadge(systemName: statusIconName, tint: statusTint, size: 46)

                VStack(alignment: .leading, spacing: 3) {
                    Text(statusTitle)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(statusSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)
            }

            if app.chaoxingSyncing {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(app.chaoxingSyncProgress ?? "正在同步学习通…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            VStack(spacing: 0) {
                if app.isChaoxingConnected {
                    NavigationLink {
                        ChaoxingCourseSelectionView()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                                .foregroundStyle(.teal)
                                .frame(width: 24, alignment: .center)
                            Text("管理同步课程")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Spacer()
                            if !app.chaoxingCourses.isEmpty {
                                Text("已开启 \(activeSyncedCourseCount)/\(app.chaoxingCourses.count) 门")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Divider()

                    Button {
                        Task { await app.syncChaoxing(force: true) }
                    } label: {
                        actionRow("立即同步", systemImage: "arrow.triangle.2.circlepath", tint: .teal)
                    }
                    .buttonStyle(.plain)
                    .disabled(app.chaoxingSyncing)

                    Divider()

                    Button {
                        showingLogin = true
                    } label: {
                        actionRow("重新登录学习通", systemImage: "person.badge.key", tint: .blue)
                    }
                    .buttonStyle(.plain)
                    .disabled(app.chaoxingSyncing)

                    Divider()

                    Button(role: .destructive) {
                        showingDisconnectDialog = true
                    } label: {
                        actionRow(
                            "退出学习通",
                            systemImage: "rectangle.portrait.and.arrow.right",
                            tint: app.chaoxingSyncing ? .red.opacity(0.4) : .red,
                            textColor: app.chaoxingSyncing ? .red.opacity(0.4) : .red
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(app.chaoxingSyncing)
                } else {
                    Button {
                        showingLogin = true
                    } label: {
                        Label(
                            app.chaoxingAuthExpired ? "重新登录学习通" : "登录学习通",
                            systemImage: "person.crop.circle.badge.plus"
                        )
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(.teal)
                    .padding(.top, 2)
                }
            }
        }
        .padding(20)
        .xCard(tint: statusTint, tintStrength: 0.12)
    }

    private func actionRow(
        _ title: String,
        systemImage: String,
        tint: Color,
        textColor: Color = .primary
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
                .frame(width: 24, alignment: .center)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(textColor)
            Spacer()
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var pendingCoursesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            XCardHeader(
                systemName: "checklist",
                tint: .teal,
                title: "待完成任务点",
                trailing: "共 \(totalPendingTasks) 个",
                showsChevron: false
            )

            VStack(spacing: 0) {
                ForEach(Array(pendingCourses.enumerated()), id: \.element.id) { index, course in
                    courseExpandableRow(course)

                    if index < pendingCourses.count - 1 {
                        Divider()
                    }
                }
            }
        }
        .padding(20)
        .xCard()
    }

    private func courseExpandableRow(_ course: ChaoxingCourseProgress) -> some View {
        let isExpanded = expandedCourseIDs.contains(course.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    if isExpanded {
                        expandedCourseIDs.remove(course.id)
                    } else {
                        expandedCourseIDs.insert(course.id)
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(course.courseName)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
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

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(course.leaves) { leaf in
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 1)
                                .fill(Color.teal.opacity(0.45))
                                .frame(width: 2, height: 14)

                            Text(leafTitle(leaf))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)

                            Spacer(minLength: 8)

                            Text("\(leaf.pendingCount) 个")
                                .font(.caption.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                        }
                    }
                }
                .padding(.leading, 4)
                .padding(.bottom, 10)
                .transition(.opacity)
                .clipped()
            }
        }
        .clipped()
    }

    private var completedCoursesCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.22)) {
                    showsCompletedCourses.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.green)
                    Text("已清零任务点课程")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(completedCourses.count) 门")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(showsCompletedCourses ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showsCompletedCourses {
                Divider()
                    .padding(.vertical, 10)

                VStack(spacing: 0) {
                    ForEach(Array(completedCourses.enumerated()), id: \.element.id) { index, course in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(course.courseName)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                if !course.clazzName.isEmpty && course.clazzName != course.courseName {
                                    Text(course.clazzName)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                        .padding(.vertical, 8)

                        if index < completedCourses.count - 1 {
                            Divider()
                        }
                    }
                }
                .transition(.opacity)
                .clipped()
            }
        }
        .padding(20)
        .xCard()
        .clipped()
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

        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .teal, secondaryColor: .cyan, height: 160)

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
            .scrollContentBackground(.hidden)
        }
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
