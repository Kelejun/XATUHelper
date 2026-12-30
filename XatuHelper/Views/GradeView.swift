import SwiftUI
import UIKit

/// 成绩概览与课程分项。
struct GradeView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("showDiagnostics") private var showDiagnostics = false

    /// 空表示跟当前学期走
    @State private var semesterID = ""
    @State private var listResetToken = 0
    @State private var searchText = ""

    private var accent: Color {
        colorScheme == .dark ? CampusFeatureColors.grade : Color(red: 0.85, green: 0.56, blue: 0.04)
    }

    private var goldTint: Color {
        colorScheme == .dark ? CampusFeatureColors.grade : Color(red: 0.94, green: 0.70, blue: 0.12)
    }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var overviewTitle: String {
        if app.isGraduateMode { return "全部课程成绩" }
        return app.gradeScope == .all ? "全部学期" : (selectedSemester?.name ?? "学期成绩")
    }

    private var filteredGrades: [GradeRecord] {
        let keyword = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return app.grades }
        return app.grades.filter {
            $0.course.localizedCaseInsensitiveContains(keyword)
                || $0.code.localizedCaseInsensitiveContains(keyword)
        }
    }

    private var effectiveSemesterID: String {
        semesterID.isEmpty ? app.currentSemesterID : semesterID
    }

    private var selectedSemester: Semester? {
        app.semesters.first { $0.id == effectiveSemesterID }
    }

    private var selectedYear: String? { selectedSemester?.schoolYear }
    private var selectedTerm: String? { selectedSemester?.termName }

    private var years: [String] {
        Array(Set(app.semesters.compactMap { $0.schoolYear })).sorted(by: >)
    }

    private var terms: [String] {
        let names = Set(app.semesters
            .filter { $0.schoolYear == selectedYear }
            .compactMap { $0.termName })
        let ordered = ["1学期", "2学期"].filter { names.contains($0) }
        return ordered + names.subtracting(ordered).sorted()
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            XAmbientTopGlow(
                color: goldTint,
                secondaryColor: goldTint.opacity(0.4),
                height: 220
            )

            ScrollView {
                let displayedGrades = filteredGrades
                let firstGradeID = displayedGrades.first?.id
                let lastGradeID = displayedGrades.last?.id

                LazyVStack(alignment: .leading, spacing: 0) {
                    if !app.isGraduateMode {
                        Picker("范围", selection: Binding(
                            get: { app.gradeScope },
                            set: { scope in
                                guard scope != app.gradeScope, !app.gradesLoading else { return }
                                listResetToken &+= 1
                                app.gradeScope = scope
                                guard !app.isDemoMode else { return }
                                app.grades = []
                                Task { await app.refreshGrades(semesterID: effectiveSemesterID, scope: scope) }
                            }
                        )) {
                            ForEach(GradeScope.allCases) { scope in
                                Text(scope == .current ? "学期成绩" : "全部成绩").tag(scope)
                            }
                        }
                        .pickerStyle(.segmented)
                        .disabled(app.gradesLoading)
                        .padding(.bottom, 14)
                    }

                    if !app.grades.isEmpty && !isSearching {
                        overviewCard
                            .padding(.bottom, 14)
                    }

                    if let error = app.gradesError {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 14)
                            .xCard(tint: .orange, tintStrength: 0.06, cornerRadius: XRadius.card)
                            .padding(.bottom, 14)
                    }

                    if app.grades.isEmpty {
                        if app.gradesLoading {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("正在查成绩…")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 24)
                            .xCard(cornerRadius: XRadius.card)
                        } else if app.gradesError == nil {
                            VStack(spacing: 12) {
                                XIconBadge(systemName: "chart.bar.doc.horizontal", tint: accent, size: 52)
                                Text("还没有成绩")
                                    .font(.title3.weight(.semibold))
                                Text("出成绩后会出现在这里")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 28)
                            .xCard(cornerRadius: XRadius.card)
                            .padding(.bottom, 14)

                            debugSection
                        }
                    } else {
                        XCardHeader(
                            systemName: "list.bullet.rectangle.portrait",
                            tint: accent,
                            title: isSearching ? "搜索结果" : "课程成绩",
                            trailing: "\(displayedGrades.count) 门",
                            showsChevron: false
                        )
                        .padding(.horizontal, 20)
                        .padding(.top, 18)
                        .padding(.bottom, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            Color(.secondarySystemGroupedBackground),
                            in: UnevenRoundedRectangle(
                                topLeadingRadius: XRadius.card,
                                bottomLeadingRadius: 0,
                                bottomTrailingRadius: 0,
                                topTrailingRadius: XRadius.card,
                                style: .continuous
                            )
                        )

                        if displayedGrades.isEmpty {
                            ContentUnavailableView.search(text: searchText)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 24)
                                .frame(maxWidth: .infinity)
                                .background(
                                    Color(.secondarySystemGroupedBackground),
                                    in: UnevenRoundedRectangle(
                                        topLeadingRadius: 0,
                                        bottomLeadingRadius: XRadius.card,
                                        bottomTrailingRadius: XRadius.card,
                                        topTrailingRadius: 0,
                                        style: .continuous
                                    )
                                )
                        } else {
                            ForEach(displayedGrades) { grade in
                                GradeRowView(
                                    grade: grade,
                                    isFirst: grade.id == firstGradeID,
                                    isLast: grade.id == lastGradeID,
                                    isGraduateMode: app.isGraduateMode,
                                    accent: accent,
                                    resetToken: listResetToken
                                )
                                .equatable()
                            }
                        }
                    }
                }
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await app.refreshGrades(semesterID: effectiveSemesterID, scope: app.gradeScope) }
        }
        .navigationTitle("成绩")
        .navigationBarTitleDisplayMode(.large)
        .modifier(CourseNativeSearch(text: $searchText))
        .modifier(CourseSearchToolbarBehavior())
        .toolbar {
            if !app.isGraduateMode {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Menu("学年") {
                            ForEach(years, id: \.self) { year in
                                Toggle("\(year)学年", isOn: isYearOn(year))
                            }
                        }

                        Menu("学期") {
                            ForEach(terms, id: \.self) { term in
                                Toggle(term, isOn: isTermOn(term))
                            }
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal")
                    }
                    .accessibilityLabel("切换学期")
                    .disabled(app.semesters.isEmpty || app.gradeScope == .all || app.gradesLoading)
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await app.refreshGrades(semesterID: effectiveSemesterID, scope: app.gradeScope) }
                } label: {
                    if app.gradesLoading {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .accessibilityLabel("刷新成绩")
                .disabled(app.gradesLoading)
            }
        }
        .task {
            if !app.hasGradeContext(effectiveSemesterID) || app.isStale(.grades) {
                await app.refreshGrades(semesterID: effectiveSemesterID, scope: app.gradeScope)
            }
        }
    }

    // MARK: - 统计

    /// 教务页面自己带着汇总就用它的，算不出来才退回本地计算（最多遍历一次）
    private var overviewCard: some View {
        let summary = app.gradeSummary
        let hasSummary = !(summary?.isEmpty ?? true)
        let needsCount = summary?.count == nil
        let needsCredits = summary?.credits == nil
        let needsGPA = !app.isGraduateMode && summary?.gpa == nil
        let computed = (needsCount || needsCredits || needsGPA) ? computeStats(app.grades) : nil

        let countText = summary?.count.map { "\($0)" } ?? "\(computed?.count ?? app.grades.count)"
        let creditsText: String
        if let credits = summary?.credits {
            creditsText = credits == credits.rounded() ? "\(Int(credits))" : String(format: "%.1f", credits)
        } else {
            creditsText = computed?.creditsText ?? "0"
        }
        let gpaText: String
        if let gpa = summary?.gpa {
            gpaText = String(format: "%.2f", gpa)
        } else {
            gpaText = computed?.gpaText ?? "-"
        }
        let footnote = app.isGraduateMode
            ? "数据取自研究生管理信息系统"
            : (hasSummary ? "数据取自教务页面" : "平均绩点按学分加权")

        return GradeOverviewCard(
            title: overviewTitle,
            isGraduateMode: app.isGraduateMode,
            countText: countText,
            creditsText: creditsText,
            gpaText: gpaText,
            footnote: footnote,
            accent: accent,
            tint: goldTint
        )
        .equatable()
    }

    private func computeStats(_ grades: [GradeRecord]) -> GradeStats {
        var credits = 0.0
        var weighted = 0.0
        var weight = 0.0
        var plain = 0.0
        var plainCount = 0

        for record in grades {
            let credit = Double(record.credit.trimmingCharacters(in: .whitespaces)) ?? 0
            credits += credit
            guard let gpa = Double(record.gpa.trimmingCharacters(in: .whitespaces)) else { continue }
            plain += gpa
            plainCount += 1
            if credit > 0 {
                weighted += gpa * credit
                weight += credit
            }
        }

        let average: Double?
        if weight > 0 {
            average = weighted / weight
        } else if plainCount > 0 {
            average = plain / Double(plainCount)
        } else {
            average = nil
        }

        return GradeStats(count: grades.count, credits: credits, averageGPA: average)
    }

    private struct GradeStats {
        var count: Int
        var credits: Double
        var averageGPA: Double?

        var creditsText: String {
            credits == credits.rounded() ? "\(Int(credits))" : String(format: "%.1f", credits)
        }

        var gpaText: String {
            guard let averageGPA else { return "-" }
            return String(format: "%.2f", averageGPA)
        }
    }

    /// 空列表时给现场信息，方便判断是没出分还是没解析出来
    @ViewBuilder
    private var debugSection: some View {
        let raw = app.isGraduateMode ? GraduateService.lastGradeRaw : EamsService.lastGradeRaw
        if showDiagnostics {
            VStack(alignment: .leading, spacing: 10) {
                XCardHeader(
                    systemName: "wrench.and.screwdriver",
                    tint: .secondary,
                    title: "诊断",
                    showsChevron: false
                )

                Text("接口返回 \(raw.count) 个字符")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                DiagnosticExportButton(filenamePrefix: "XATune-grade-diagnostics") {
                    let mode = app.isGraduateMode ? "研究生" : "本科生"
                    let scope = app.gradeScope == .all ? "全部学期" : (effectiveSemesterID.isEmpty ? "(空)" : effectiveSemesterID)
                    let serviceError = app.isGraduateMode ? GraduateService.lastError : EamsService.lastError
                    if app.isGraduateMode {
                        return """
                        ===== 成绩诊断摘要 =====
                        版本: \(SettingsContent.versionText)
                        提交: \(BuildInfo.commit) (\(BuildInfo.builtAt))
                        模式: \(mode)
                        范围: \(scope)
                        界面错误: \(app.gradesError ?? "无")
                        服务最后错误: \(serviceError.isEmpty ? "无" : serviceError)
                        当前校园 Cookie: \(CASService.cookieSummary)

                        ===== 成绩表原文 =====
                        \(raw.isEmpty ? "(空)" : raw)
                        """
                    }
                    return """
                    ===== 成绩诊断摘要 =====
                    版本: \(SettingsContent.versionText)
                    提交: \(BuildInfo.commit) (\(BuildInfo.builtAt))
                    模式: \(mode)
                    范围: \(scope)
                    界面错误: \(app.gradesError ?? "无")
                    服务最后错误: \(serviceError.isEmpty ? "无" : serviceError)
                    当前校园 Cookie: \(CASService.cookieSummary)

                    ===== 教务请求时间线 =====
                    \(EamsService.recentEventsSummary)

                    ===== 成绩外壳 =====
                    \(EamsService.lastGradeShellRaw.isEmpty ? "(空)" : EamsService.lastGradeShellRaw)

                    ===== 成绩汇总原文 =====
                    \(EamsService.lastGradeSummaryRaw.isEmpty ? "(空)" : EamsService.lastGradeSummaryRaw)

                    ===== 成绩表原文 =====
                    \(raw.isEmpty ? "(空)" : raw)
                    """
                }
                Text("可导出诊断文件给开发者排查页面解析问题。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .xCard(cornerRadius: XRadius.card)
        }
    }

    // MARK: - 学期菜单

    private func isYearOn(_ year: String) -> Binding<Bool> {
        Binding(
            get: { selectedYear == year },
            set: { on in
                guard on, year != selectedYear else { return }
                selectYear(year)
            }
        )
    }

    private func isTermOn(_ term: String) -> Binding<Bool> {
        Binding(
            get: { selectedTerm == term },
            set: { on in
                guard on, term != selectedTerm else { return }
                selectTerm(term)
            }
        )
    }

    private func selectYear(_ year: String) {
        let candidates = app.semesters.filter { $0.schoolYear == year }
        guard !candidates.isEmpty else { return }
        let target = candidates.first { $0.termName == selectedTerm }
            ?? candidates.min { $0.id < $1.id }
        guard let target else { return }
        select(target.id)
    }

    private func selectTerm(_ term: String) {
        let target = app.semesters.first { $0.schoolYear == selectedYear && $0.termName == term }
            ?? app.semesters.first { $0.termName == term }
        guard let target else { return }
        select(target.id)
    }

    private func select(_ id: String) {
        guard id != effectiveSemesterID else { return }
        semesterID = id
        listResetToken &+= 1
        guard !app.isDemoMode else { return }
        app.grades = []
        Task { await app.refreshGrades(semesterID: id, scope: .current) }
    }
}

private struct GradeOverviewCard: View, Equatable {
    let title: String
    let isGraduateMode: Bool
    let countText: String
    let creditsText: String
    let gpaText: String
    let footnote: String
    let accent: Color
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 12) {
                    Text(title)
                        .font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    XIconBadge(systemName: "chart.bar.fill", tint: accent, size: 46)
                }
                if isGraduateMode {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("已修学分")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(accent)
                        Text(creditsText)
                            .font(.system(.largeTitle, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(accent)
                    }
                    .accessibilityElement(children: .combine)
                    overviewMetric("已出成绩课程", value: "\(countText) 门")
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("平均绩点")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(accent)
                        Text(gpaText)
                            .font(.system(.largeTitle, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(accent)
                    }
                    .accessibilityElement(children: .combine)
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        overviewMetric("课程", value: "\(countText) 门")
                        Spacer(minLength: 0)
                        overviewMetric("总学分", value: creditsText)
                    }
                }
            }
            .padding(20)
            .xCard(tint: tint, tintStrength: 0.11, cornerRadius: XRadius.card)

            Text(footnote)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
        }
    }

    private func overviewMetric(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title).foregroundStyle(.secondary)
            Text(value).fontWeight(.medium).monospacedDigit()
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

private struct GradeRowView: View, Equatable {
    let grade: GradeRecord
    let isFirst: Bool
    let isLast: Bool
    let isGraduateMode: Bool
    let accent: Color
    let resetToken: Int

    @State private var isExpanded = false

    static func == (lhs: GradeRowView, rhs: GradeRowView) -> Bool {
        lhs.grade == rhs.grade
            && lhs.isFirst == rhs.isFirst
            && lhs.isLast == rhs.isLast
            && lhs.isGraduateMode == rhs.isGraduateMode
            && lhs.accent == rhs.accent
            && lhs.resetToken == rhs.resetToken
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !isFirst {
                Divider()
                    .opacity(0.65)
                    .padding(.bottom, 10)
            }

            if grade.components.isEmpty {
                gradeLabel
            } else {
                Button {
                    withAnimation(.snappy(duration: 0.22, extraBounce: 0)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(alignment: .center, spacing: 10) {
                        gradeLabel
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(accent.opacity(0.85))
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    VStack(spacing: 8) {
                        if !grade.code.isEmpty {
                            gradeDetail("课程序号", value: grade.code)
                        }
                        ForEach(grade.components) { component in
                            gradeDetail(component.name, value: component.score)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        Color(.tertiarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous)
                    )
                    .padding(.top, 8)
                    .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, isFirst ? 4 : 10)
        .padding(.bottom, isLast ? 18 : 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if isLast {
                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: XRadius.card,
                    bottomTrailingRadius: XRadius.card,
                    topTrailingRadius: 0,
                    style: .continuous
                )
                .fill(Color(.secondarySystemGroupedBackground))
            } else {
                Color(.secondarySystemGroupedBackground)
            }
        }
        .onChange(of: resetToken) { _, _ in
            isExpanded = false
        }
    }

    private var gradeLabel: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(grade.course.isEmpty ? "课程" : grade.course)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                let subtitle = [
                    grade.term,
                    isGraduateMode ? grade.code : "",
                    grade.credit.isEmpty ? "" : "\(grade.credit) 学分"
                ].filter { !$0.isEmpty }.joined(separator: " · ")
                if !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                Text(grade.score.isEmpty ? "—" : grade.score)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
                if !isGraduateMode || !grade.gpa.isEmpty {
                    Text("绩点 \(grade.gpa.isEmpty ? "—" : grade.gpa)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func gradeDetail(_ title: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).monospacedDigit()
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack {
        GradeView()
            .environmentObject(AppState())
    }
}
