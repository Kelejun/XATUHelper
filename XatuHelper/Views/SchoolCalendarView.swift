import SwiftUI
import UIKit

struct SchoolCalendarView: View {
    @EnvironmentObject private var app: AppState
    @State private var correctionTarget: CorrectionTarget?

    private struct CorrectionTarget: Identifiable {
        let id = UUID()
        let info: CalendarService.Info
    }
    @State private var info: CalendarService.Info?
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var showsOriginal = false
    @State private var cachedImage: UIImage?
    @State private var showsCachedImage = false
    @AppStorage("showDiagnostics") private var diagnosticsEnabled = false

    private let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M月d日"
        return f
    }()

    private let keyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            XAmbientTopGlow(
                color: .blue,
                secondaryColor: Color.indigo.opacity(0.4),
                height: 220
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if isLoading && info == nil {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("正在认校历上的日期…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 24)
                        .xCard(cornerRadius: XRadius.card)
                    } else if let info {
                        if let semester = highlightedSemester(info) {
                            semesterSummary(semester)
                        }
                        semestersSection(info)
                        if !breakRows(info).isEmpty {
                            breaksSection(info)
                        }
                        if !info.notes.isEmpty {
                            notesSection(info)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            VStack(spacing: 0) {
                                Button {
                                    if let data = CalendarCache.loadImage(for: info.imageURL) {
                                        cachedImage = UIImage(data: data)
                                        showsCachedImage = true
                                    } else {
                                        showsOriginal = true
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        XIconBadge(systemName: "photo", tint: .blue, size: 30)
                                        Text("查看校历原图")
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Divider()
                                    .opacity(0.65)
                                    .padding(.vertical, 12)

                                Button {
                                    correctionTarget = CorrectionTarget(info: info)
                                } label: {
                                    HStack(spacing: 12) {
                                        XIconBadge(systemName: "square.and.pencil", tint: .indigo, size: 30)
                                        Text("手动校正")
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if diagnosticsEnabled {
                                    Divider()
                                        .opacity(0.65)
                                        .padding(.vertical, 12)
                                    DiagnosticExportButton(filenamePrefix: "XATune-calendar-diagnostics") { info.rawText }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 18)
                            .xCard(cornerRadius: XRadius.card)

                            Text("图片 \(info.title) · 识别于 \(info.fetchedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                        }
                    } else {
                        VStack(spacing: 12) {
                            XIconBadge(systemName: "calendar.badge.exclamationmark", tint: .blue, size: 52)
                            Text("暂时无法加载校历")
                                .font(.title3.weight(.semibold))
                            Text("请稍后重试。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button("重新加载") { Task { await load(force: true) } }
                                .buttonStyle(.borderedProminent)
                                .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 28)
                        .xCard(cornerRadius: XRadius.card)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        if let errorText {
                            Text(errorText)
                        }
                        Text("校历放在教务处的网站上，只有连校内网才打得开。")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                }
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .refreshable { await load(force: true) }
        }
        .navigationTitle("校历")
        .navigationBarTitleDisplayMode(.large)
        .task { await load(force: false) }
        .sheet(isPresented: $showsCachedImage) {
            NavigationStack {
                ScrollView([.horizontal, .vertical]) {
                    if let cachedImage {
                        Image(uiImage: cachedImage)
                            .resizable()
                            .scaledToFit()
                    }
                }
                .navigationTitle("校历原图")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showsCachedImage = false } label: { Image(systemName: "xmark") }
                            .accessibilityLabel("关闭")
                    }
                }
            }
        }
        .sheet(item: $correctionTarget) { target in
            SchoolCalendarCorrectionView(info: target.info) { correction in
                CalendarCache.saveCorrection(correction, for: target.info.imageURL)
                if info?.imageURL == target.info.imageURL, let current = info {
                    if let original = CalendarCache.original(), original.imageURL == current.imageURL {
                        info = CalendarCache.applyingCorrection(to: original)
                    } else {
                        info = CalendarCache.applyingCorrection(to: current)
                    }
                }
                if errorText == "校历上的日期没认出来，可以先看原图。", info?.semesters.isEmpty == false {
                    errorText = nil
                }
                app.publishWidgetSnapshot()
                PhoneWatchBridge.shared.publish()
            }
        }
        .sheet(isPresented: $showsOriginal) {
            if let url = info?.imageURL {
                WebSheet(title: "校历", urlString: url)
            }
        }
    }

    // MARK: - 分区

    private func highlightedSemester(_ info: CalendarService.Info) -> CalendarService.SemesterSpan? {
        let today = Calendar.current.startOfDay(for: Date())
        let semesters = info.semesters.sorted { $0.start < $1.start }
        return semesters.first {
            guard let end = AppState.parseDate($0.end) else { return false }
            return end >= today
        } ?? semesters.last
    }

    private func semesterProgress(_ span: CalendarService.SemesterSpan) -> Double? {
        guard let start = AppState.parseDate(span.start),
              let end = AppState.parseDate(span.end), end > start else { return nil }
        let today = Calendar.current.startOfDay(for: Date())
        return min(max(today.timeIntervalSince(start) / end.timeIntervalSince(start), 0), 1)
    }

    private func semesterSummary(_ span: CalendarService.SemesterSpan) -> some View {
        let untilStart = remainingDays(span.start)
        let untilEnd = remainingDays(span.end)
        let upcoming = (untilStart ?? 0) > 0
        let active = !upcoming && (untilEnd ?? -1) >= 0
        let tint: Color = active ? .blue : .indigo

        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(active ? "当前学期" : upcoming ? "即将开学" : "学期回顾")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(tint)
                    Text(span.label)
                        .font(.title2.bold())
                }
                Spacer(minLength: 0)
                XIconBadge(systemName: "calendar", tint: tint, size: 46)
            }

            if let days = upcoming ? untilStart : active ? untilEnd : nil {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(upcoming ? "距开学" : "距结课")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("\(days)")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .foregroundStyle(tint)
                    Text("天")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }

            VStack(spacing: 10) {
                if let progress = semesterProgress(span) {
                    ProgressView(value: progress)
                        .tint(tint)
                        .accessibilityLabel("学期进度")
                }
                HStack(alignment: .top) {
                    summaryDate("开学", date: span.start, alignment: .leading)
                    Spacer(minLength: 16)
                    summaryDate("结课", date: span.end, alignment: .trailing)
                }
            }
        }
        .padding(20)
        .xCard(tint: tint, tintStrength: 0.11, cornerRadius: XRadius.card)
    }

    private func summaryDate(_ title: String, date: String, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(dayText(date)).font(.subheadline.weight(.semibold))
        }
        .accessibilityElement(children: .combine)
    }

    private func statusBadge(_ title: String, tint: Color) -> some View {
        Text(title)
            .font(.caption.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(tint.opacity(0.10), in: Capsule())
            .fixedSize(horizontal: false, vertical: true)
    }

    private func calendarIcon(_ symbol: String, tint: Color) -> some View {
        XIconBadge(systemName: symbol, tint: tint, size: 36)
    }

    @ViewBuilder
    private func semestersSection(_ info: CalendarService.Info) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            XCardHeader(
                systemName: "book.closed.fill",
                tint: .blue,
                title: "学期安排",
                showsChevron: false
            )

            VStack(spacing: 0) {
                ForEach(Array(info.semesters.enumerated()), id: \.element) { idx, span in
                    if idx > 0 {
                        Divider()
                            .opacity(0.65)
                            .padding(.vertical, 10)
                    }
                    let tint: Color = span == info.semesters.first ? .blue : .indigo
                    HStack(alignment: .top, spacing: 12) {
                        calendarIcon("book.closed.fill", tint: tint)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(span.label).font(.headline)
                            Text("\(dayText(span.start)) — \(dayText(span.end))")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if let status = semesterStatus(span) {
                                statusBadge(status.text, tint: status.finished ? .secondary : tint)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .xCard(cornerRadius: XRadius.card)
    }

    /// 学期状态：还没开学 / 已经开学 N 天 / 学期已结束 N 天
    private func semesterStatus(_ span: CalendarService.SemesterSpan) -> (text: String, finished: Bool)? {
        guard let start = AppState.parseDate(span.start), let end = AppState.parseDate(span.end) else {
            return nil
        }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        if today < start {
            let days = calendar.dateComponents([.day], from: today, to: start).day ?? 0
            return ("还有 \(days) 天开学", false)
        }
        if today <= end {
            let days = calendar.dateComponents([.day], from: start, to: today).day ?? 0
            return ("已经开学 \(days) 天", false)
        }
        let days = calendar.dateComponents([.day], from: end, to: today).day ?? 0
        return ("学期已结束 \(days) 天", true)
    }

    @ViewBuilder
    private func breaksSection(_ info: CalendarService.Info) -> some View {
        let rows = breakRows(info)
        VStack(alignment: .leading, spacing: 14) {
            XCardHeader(
                systemName: "sun.max.fill",
                tint: .orange,
                title: "假期安排",
                showsChevron: false
            )

            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.title) { idx, row in
                    if idx > 0 {
                        Divider()
                            .opacity(0.65)
                            .padding(.vertical, 10)
                    }
                    let winter = row.title == "寒假"
                    let tint: Color = winter ? .teal : .orange
                    HStack(alignment: .top, spacing: 12) {
                        calendarIcon(winter ? "snowflake" : "sun.max.fill", tint: tint)
                        VStack(alignment: .leading, spacing: 8) {
                            ViewThatFits(in: .horizontal) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(row.title).font(.headline)
                                    Spacer(minLength: 12)
                                    breakStatus(row, tint: tint)
                                }
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(row.title).font(.headline)
                                    breakStatus(row, tint: tint)
                                }
                            }
                            Text("\(dayText(row.start)) — \(dayText(row.end))")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .xCard(cornerRadius: XRadius.card)
    }

    @ViewBuilder
    private func breakStatus(_ row: BreakRow, tint: Color) -> some View {
        if let days = remainingDays(row.start), days > 0 {
            statusBadge("还有 \(days) 天", tint: tint)
        } else if let days = remainingDays(row.start), days <= 0,
                  remainingDays(row.end).map({ $0 >= 0 }) == true {
            statusBadge("放假中", tint: tint)
        }
    }

    @ViewBuilder
    private func notesSection(_ info: CalendarService.Info) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 12) {
                XCardHeader(
                    systemName: "text.alignleft",
                    tint: .indigo,
                    title: "校历备注",
                    showsChevron: false
                )

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(info.notes.enumerated()), id: \.offset) { idx, note in
                        if idx > 0 {
                            Divider()
                                .opacity(0.65)
                                .padding(.vertical, 10)
                        }
                        Label {
                            Text(note)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } icon: {
                            Image(systemName: "text.alignleft")
                                .font(.subheadline)
                                .foregroundStyle(.indigo)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .xCard(cornerRadius: XRadius.card)

            Text("这一节是从校历图上自动识别出来的文字，可能有识别错误，仅供参考。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
        }
    }

    // MARK: - 计算

    private struct BreakRow {
        let title: String
        let start: String
        let end: String
    }

    private func breakRows(_ info: CalendarService.Info) -> [BreakRow] {
        guard info.semesters.count >= 2 else { return [] }
        var rows: [BreakRow] = []
        let first = info.semesters[0]
        let second = info.semesters[1]
        if let start = shifted(first.end, by: 1), let end = shifted(second.start, by: -1), start <= end {
            rows.append(BreakRow(title: "寒假", start: start, end: end))
        }
        if info.semesters.count >= 3 {
            if let start = shifted(second.end, by: 1), let end = shifted(info.semesters[2].start, by: -1), start <= end {
                rows.append(BreakRow(title: "暑假", start: start, end: end))
            }
        } else if let start = shifted(info.semesters.last!.end, by: 1) {
            // 校历按一整学年 52 周排（两学期各 26 周），最后一天就是暑假的最后一天
            let yearEnd = academicYearEnd(startOf: first.start) ?? "开学另行通知"
            rows.append(BreakRow(title: "暑假", start: start, end: yearEnd))
        }
        return rows
    }

    /// 校历图上那一格：学年第一天 + 363 天（52 周整），比如 2026-08-31 → 2027-08-29
    private func academicYearEnd(startOf key: String) -> String? {
        guard let start = keyFormatter.date(from: key),
              let end = Calendar.current.date(byAdding: .day, value: 363, to: start) else { return nil }
        return keyFormatter.string(from: end)
    }

    private func shifted(_ key: String, by days: Int) -> String? {
        guard let date = keyFormatter.date(from: key),
              let moved = Calendar.current.date(byAdding: .day, value: days, to: date) else { return nil }
        return keyFormatter.string(from: moved)
    }

    private func remainingDays(_ key: String) -> Int? {
        guard let date = keyFormatter.date(from: key) else { return nil }
        let today = Calendar.current.startOfDay(for: Date())
        return Calendar.current.dateComponents([.day], from: today, to: date).day
    }

    private func dayText(_ key: String) -> String {
        if let date = keyFormatter.date(from: key) {
            return dayFormatter.string(from: date)
        }
        return key
    }

    // MARK: - 加载

    /// 校内网才通教务处，断网/外网时给一句人话
    private func friendly(_ reason: String) -> String {
        let offline = ["-1009", "-1001", "-1004", "-1005", "timed out", "TimedOut", "找不到", "已断开"]
        if offline.contains(where: { reason.contains($0) }) {
            return "教务处的校历页只能在校内网络打开，现在连不上"
        }
        return reason
    }

    private func fallbackToCache(_ reason: String) {
        if let cached = CalendarCache.load() {
            info = cached
            errorText = reason + "。下面显示的是上次的结果。"
        } else {
            errorText = reason
        }
    }

    private func load(force: Bool) async {
        if !force && !AcademicRefreshSettings.reduced {
            info = CalendarCache.load()
            isLoading = info == nil
            await app.refreshCalendarIfNeeded()
            info = CalendarCache.load()
            errorText = app.calendarRefreshError
            isLoading = false
            return
        }
        if !force, let cached = CalendarCache.load() {
            info = cached
            Task { await refreshIfNeeded() }
            return
        }
        await refreshIfNeeded(force: force)
    }

    private func refreshIfNeeded(force: Bool = false) async {
        isLoading = true
        errorText = nil
        defer { isLoading = false }

        switch await CalendarCache.refresh(force: force) {
        case .failure(let error):
            fallbackToCache(friendly(error.localizedDescription))
            return
        case .success(let effective):
            info = effective
            if effective.semesters.isEmpty {
                errorText = "校历上的日期没认出来，可以先看原图。"
            }
        }
        app.publishWidgetSnapshot()
        PhoneWatchBridge.shared.publish()
    }
}


private struct SchoolCalendarCorrectionView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var semesters: [SemesterDraft]
    @State private var notes: String
    let info: CalendarService.Info
    let onSave: (CalendarCache.Correction) -> Void

    private struct SemesterDraft: Identifiable {
        let id = UUID()
        var label: String
        var start: Date
        var end: Date

        init(label: String, start: Date, end: Date) {
            self.label = label
            self.start = start
            self.end = end
        }

        @MainActor init(_ span: CalendarService.SemesterSpan) {
            label = span.label
            start = AppState.parseDate(span.start) ?? Calendar.current.startOfDay(for: Date())
            end = AppState.parseDate(span.end) ?? start
        }
    }

    init(info: CalendarService.Info, onSave: @escaping (CalendarCache.Correction) -> Void) {
        self.info = info
        self.onSave = onSave
        _semesters = State(initialValue: info.semesters.map(SemesterDraft.init))
        _notes = State(initialValue: info.notes.joined(separator: "\n"))
    }

    private var correction: CalendarCache.Correction {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return CalendarCache.Correction(
            semesters: semesters.map {
                CalendarService.SemesterSpan(
                    label: $0.label.trimmingCharacters(in: .whitespacesAndNewlines),
                    start: formatter.string(from: $0.start), end: formatter.string(from: $0.end))
            }.sorted { $0.start < $1.start },
            notes: notes.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        )
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                XAmbientTopGlow(
                    color: .blue,
                    secondaryColor: Color.indigo.opacity(0.4),
                    height: 160
                )

                ScrollView {
                    VStack(spacing: 14) {
                        ForEach($semesters) { $semester in
                            VStack(alignment: .leading, spacing: 12) {
                                XCardHeader(
                                    systemName: "calendar",
                                    tint: .blue,
                                    title: semester.label.isEmpty ? "学期" : semester.label,
                                    showsChevron: false
                                )

                                TextField("学期名称", text: $semester.label)
                                Divider().opacity(0.65)
                                DatePicker("开学日期", selection: $semester.start, displayedComponents: .date)
                                Divider().opacity(0.65)
                                DatePicker("结课日期", selection: $semester.end, displayedComponents: .date)
                                Divider().opacity(0.65)
                                Button(role: .destructive) {
                                    semesters.removeAll { $0.id == semester.id }
                                } label: {
                                    Label("删除学期", systemImage: "trash")
                                        .font(.subheadline.weight(.medium))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 18)
                            .xCard(cornerRadius: XRadius.card)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Button {
                                let start = semesters.map(\.end).max()
                                    .flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) } ?? Date()
                                let end = Calendar.current.date(byAdding: .day, value: 139, to: start) ?? start
                                semesters.append(SemesterDraft(label: "第\(semesters.count + 1)学期", start: start, end: end))
                            } label: {
                                HStack(spacing: 10) {
                                    XIconBadge(systemName: "plus", tint: .blue, size: 28)
                                    Text("添加学期")
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                }
                                .padding(.horizontal, 20)
                                .padding(.vertical, 14)
                                .xCard(cornerRadius: XRadius.card)
                            }
                            .buttonStyle(XCardPressStyle())

                            Text("假期日期根据学期起止日期自动计算。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                        }

                        VStack(alignment: .leading, spacing: 12) {
                            XCardHeader(
                                systemName: "text.alignleft",
                                tint: .indigo,
                                title: "校历备注",
                                showsChevron: false
                            )
                            TextEditor(text: $notes)
                                .frame(minHeight: 120)
                                .scrollContentBackground(.hidden)
                                .accessibilityLabel("校历备注")
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 18)
                        .xCard(cornerRadius: XRadius.card)

                        if let error = correction.validationError {
                            Label(error, systemImage: "exclamationmark.circle")
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 14)
                                .xCard(tint: .red, tintStrength: 0.06, cornerRadius: XRadius.card)
                        }

                        if let original = CalendarCache.original(), original.imageURL == info.imageURL {
                            Button {
                                semesters = original.semesters.map(SemesterDraft.init)
                                notes = original.notes.joined(separator: "\n")
                            } label: {
                                Text("恢复识别结果")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.blue)
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, 20)
                                    .padding(.vertical, 14)
                                    .xCard(cornerRadius: XRadius.card)
                            }
                            .buttonStyle(XCardPressStyle())
                        }
                    }
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("手动校正")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let value = correction
                        guard value.validationError == nil else { return }
                        onSave(value)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(correction.validationError != nil)
                }
            }
        }
    }
}
