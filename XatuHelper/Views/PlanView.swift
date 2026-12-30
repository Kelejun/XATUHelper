import SwiftUI
import UIKit

/// 学业完成情况：拿「要求学分 / 实修学分」算毕业进度。
struct PlanView: View {
    @EnvironmentObject var app: AppState
    @State private var showWebPage = false
    @State private var searchText = ""
    /// nil 表示不筛选
    @State private var termFilter: String?
    @State private var expandedSectionIDs: Set<String> = []

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            XAmbientTopGlow(
                color: .green,
                secondaryColor: Color.green.opacity(0.4),
                height: 220
            )

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if app.planLoading && app.plan.sections.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("正在读学业完成情况…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 24)
                        .xCard(cornerRadius: XRadius.card)
                    }

                    if let error = app.planError, !app.planLoading {
                        VStack(alignment: .leading, spacing: 12) {
                            XCardHeader(
                                systemName: "exclamationmark.triangle.fill",
                                tint: .orange,
                                title: "没读出来",
                                showsChevron: false
                            )
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 12) {
                                Button("重新读一次") { Task { await app.refreshPlan() } }
                                    .buttonStyle(.borderedProminent)
                                    .tint(.green)
                                Button("在网页里打开") { showWebPage = true }
                                    .buttonStyle(.bordered)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 18)
                        .xCard(tint: .orange, tintStrength: 0.06, cornerRadius: XRadius.card)
                    }

                    if !app.plan.sections.isEmpty {
                        if searchText.isEmpty {
                            overview

                            VStack(alignment: .leading, spacing: 14) {
                                XCardHeader(
                                    systemName: "square.stack.3d.up.fill",
                                    tint: .green,
                                    title: "各板块完成情况",
                                    trailing: "\(filteredSections.count) 项",
                                    showsChevron: false
                                )

                                VStack(spacing: 0) {
                                    ForEach(Array(filteredSections.enumerated()), id: \.element.id) { idx, section in
                                        if idx > 0 {
                                            Divider()
                                                .opacity(0.65)
                                                .padding(.vertical, 10)
                                        }
                                        moduleRow(section)
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 18)
                            .xCard(cornerRadius: XRadius.card)
                        } else {
                            searchResults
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
        }
        .modifier(CourseNativeSearch(text: $searchText))
        .modifier(CourseSearchToolbarBehavior())
        .navigationTitle("学业完成情况")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        termFilter = nil
                    } label: {
                        if termFilter == nil {
                            Label("全部学期", systemImage: "checkmark")
                        } else {
                            Text("全部学期")
                        }
                    }
                    Divider()
                    ForEach(availableTerms, id: \.self) { term in
                        Button {
                            termFilter = term
                        } label: {
                            if termFilter == term {
                                Label("学期 \(term)", systemImage: "checkmark")
                            } else {
                                Text("学期 \(term)")
                            }
                        }
                    }
                } label: {
                    Image(systemName: termFilter == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
                .disabled(availableTerms.isEmpty)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task {
                        await app.refreshPlanCatalogIfNeeded(force: true)
                        await app.refreshPlan()
                    }
                } label: {
                    if app.planLoading {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(app.planLoading)
            }
        }
        .sheet(isPresented: $showWebPage) {
            WebSheet(title: "计划完成情况", urlString: "http://jwgl2018.xatu.edu.cn/eams/myPlanCompl.action")
        }
        .task {
            if app.isStale(.plan) { await app.refreshPlan() }
            if AcademicRefreshSettings.reduced { await app.refreshPlanCatalogIfNeeded() }
        }
    }

    private var overview: some View {
        let tint: Color = .green

        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 12) {
                Text(app.plan.major.isEmpty ? "学业进度" : app.plan.major)
                    .font(.title2.bold())
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                XIconBadge(systemName: "graduationcap.fill", tint: tint, size: 46)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("毕业学分")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(tint)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        earnedCredits(tint: tint)
                        Text("/ \(number(app.plan.totalRequired)) 学分")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                    if !app.plan.gpa.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("GPA").font(.subheadline).foregroundStyle(.secondary)
                            Text(app.plan.gpa)
                                .font(.headline)
                                .monospacedDigit()
                                .foregroundStyle(tint)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            ProgressView(value: app.plan.progress)
                .tint(tint)
                .accessibilityLabel("毕业学分进度")
        }
        .padding(20)
        .xCard(tint: tint, tintStrength: 0.11, cornerRadius: XRadius.card)
    }

    private func earnedCredits(tint: Color) -> some View {
        Text(number(app.plan.totalEarned))
            .font(.system(.largeTitle, design: .rounded, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(tint)
    }

    private var searchResults: some View {
        let found = searchMatches
        return VStack(alignment: .leading, spacing: 14) {
            XCardHeader(
                systemName: "magnifyingglass",
                tint: .green,
                title: "搜索结果",
                trailing: "\(found.count) 门",
                showsChevron: false
            )

            if found.isEmpty {
                Text("没搜到这门课")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 16)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(found.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 {
                            Divider()
                                .opacity(0.65)
                                .padding(.vertical, 10)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            courseRow(item.course)
                            Text(item.path)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .xCard(cornerRadius: XRadius.card)
    }

    private func moduleRow(_ section: PlanSection) -> some View {
        let isExpanded = expandedSectionIDs.contains(section.id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.24)) {
                    if isExpanded {
                        expandedSectionIDs.remove(section.id)
                    } else {
                        expandedSectionIDs.insert(section.id)
                    }
                }
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    sectionRow(section)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                PlanSectionContent(
                    section: section,
                    expandedIDs: $expandedSectionIDs,
                    number: number,
                    detail: detailFor
                )
                .padding(.top, 8)
                .transition(.opacity)
            }
        }
    }

    private func moduleTint(_ section: PlanSection) -> Color {
        let colors: [Color] = [.blue, .indigo, .teal, .orange, .purple]
        let index = app.plan.sections.firstIndex { $0.id == section.id } ?? 0
        return colors[index % colors.count]
    }

    private func sectionRow(_ section: PlanSection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(section.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text("\(number(section.earned)) / \(number(section.required)) 学分")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if section.required > 0 {
                ProgressView(value: section.progress)
                    .tint(section.shortfall <= 0 ? .green : moduleTint(section))
                    .accessibilityLabel("模块学分进度")
            }
        }
        .padding(.vertical, 6)
    }

    private func courseRow(_ course: PlanCourse) -> some View {
        PlanCourseRow(course: course, number: number, detail: detailFor(course))
    }

    private struct Match {
        let id: String
        let course: PlanCourse
        let path: String
    }

    private var searchMatches: [Match] {
        let keyword = searchText.trimmingCharacters(in: .whitespaces)
        guard !keyword.isEmpty else { return [] }
        var result: [Match] = []
        func walk(_ section: PlanSection, path: [String]) {
            let here = path + [section.title]
            for course in section.courses where course.name.contains(keyword) || course.code.contains(keyword) {
                result.append(Match(id: course.id, course: course, path: here.joined(separator: " › ")))
            }
            for child in section.children {
                walk(child, path: here)
            }
        }
        for section in app.plan.sections {
            walk(section, path: [])
        }
        return result
    }

    /// 所有出现在教学计划里的开课学期，按数字排序
    private var availableTerms: [String] {
        var all: Set<String> = []
        func walk(_ section: PlanSection) {
            for course in section.courses {
                guard let info = app.courseInfo(for: course) else { continue }
                for part in info.term.split(separator: ",") {
                    let term = part.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !term.isEmpty { all.insert(term) }
                }
            }
            section.children.forEach(walk)
        }
        app.plan.sections.forEach(walk)
        return all.sorted { (Int($0) ?? 999) < (Int($1) ?? 999) }
    }

    private func matchesTerm(_ course: PlanCourse) -> Bool {
        guard let filter = termFilter else { return true }
        guard let info = app.courseInfo(for: course) else { return false }
        return info.term
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .contains(filter)
    }

    /// 按学期筛掉不匹配的课程，顺带去掉空模块
    private var filteredSections: [PlanSection] {
        guard termFilter != nil else { return app.plan.sections }
        func prune(_ section: PlanSection) -> PlanSection? {
            var copy = section
            copy.courses = section.courses.filter(matchesTerm)
            copy.children = section.children.compactMap(prune)
            guard !copy.courses.isEmpty || !copy.children.isEmpty else { return nil }
            return copy
        }
        return app.plan.sections.compactMap(prune)
    }

    private func detailFor(_ course: PlanCourse) -> String? {
        guard let info = app.courseInfo(for: course) else { return nil }
        return detailText(info)
    }

    private func detailText(_ info: PlanCourseInfo) -> String {
        var parts: [String] = []
        if !info.term.isEmpty {
            parts.append(info.term.contains("学期") ? info.term : "学期 \(info.term)")
        }
        if !info.hours.isEmpty { parts.append("\(info.hours) 学时") }
        if !info.nature.isEmpty { parts.append(info.nature) }
        return parts.joined(separator: " · ")
    }

    private func number(_ value: Double) -> String {
        if value == value.rounded() { return String(Int(value)) }
        return String(format: "%.2f", value)
            .replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\.$"#, with: "", options: .regularExpression)
    }
}

/// 递归展开：点某一层，直接看到它下面的分组和课程。
private struct PlanSectionContent: View {
    let section: PlanSection
    @Binding var expandedIDs: Set<String>
    let number: (Double) -> String
    let detail: (PlanCourse) -> String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(section.children.enumerated()), id: \.element.id) { idx, child in
                if idx > 0 {
                    Divider()
                        .opacity(0.5)
                        .padding(.vertical, 6)
                }
                let isOpen = expandedIDs.contains(child.id)
                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        withAnimation(.snappy(duration: 0.24)) {
                            if isOpen {
                                expandedIDs.remove(child.id)
                            } else {
                                expandedIDs.insert(child.id)
                            }
                        }
                    } label: {
                        HStack(alignment: .center, spacing: 8) {
                            label(child)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(isOpen ? 90 : 0))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if isOpen {
                        PlanSectionContent(
                            section: child,
                            expandedIDs: $expandedIDs,
                            number: number,
                            detail: detail
                        )
                        .padding(.top, 6)
                        .transition(.opacity)
                    }
                }
            }

            if !section.children.isEmpty && !section.courses.isEmpty {
                Divider()
                    .opacity(0.5)
                    .padding(.vertical, 6)
            }

            ForEach(Array(section.courses.enumerated()), id: \.element.id) { idx, course in
                if idx > 0 {
                    Divider()
                        .opacity(0.5)
                        .padding(.vertical, 6)
                }
                PlanCourseRow(course: course, number: number, detail: detail(course))
            }
        }
        .padding(.leading, 12)
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1)
                .fill(Color(.separator).opacity(0.45))
                .frame(width: 2)
                .padding(.vertical, 2)
        }
    }

    private func label(_ section: PlanSection) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(section.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text("\(number(section.earned)) / \(number(section.required)) 学分")
                .font(.caption.monospacedDigit())
                .foregroundStyle(section.shortfall <= 0 ? .green : .secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 4)
    }
}

private struct PlanCourseRow: View {
    let course: PlanCourse
    let number: (Double) -> String
    let detail: String?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: course.passed ? "checkmark.circle.fill" : "circle.dashed")
                .font(.subheadline)
                .foregroundStyle(course.passed ? Color.green : Color.orange)
                .padding(.top, 2)
                .accessibilityLabel(course.passed ? "已通过" : "未通过")
            VStack(alignment: .leading, spacing: 6) {
                Text(course.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    if !course.code.isEmpty { Text(course.code) }
                    if !course.score.isEmpty, course.score != "--" {
                        Text(course.score)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("\(number(course.earned)) / \(number(course.required)) 学分")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(course.passed ? Color.secondary : Color.orange)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}
