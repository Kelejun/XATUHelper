import SwiftUI

struct TimetableEditSheet: View {
    enum Mode {
        case add, move, remove
    }

    enum Operation: Identifiable {
        case add
        case move(CourseBlock)
        case remove(CourseBlock)

        var id: String {
            switch self {
            case .add: return "add"
            case .move(let block): return "move-\(block.id)"
            case .remove(let block): return "remove-\(block.id)"
            }
        }

        var mode: Mode {
            switch self {
            case .add: return .add
            case .move: return .move
            case .remove: return .remove
            }
        }

        var block: CourseBlock? {
            switch self {
            case .add: return nil
            case .move(let block), .remove(let block): return block
            }
        }
    }

    private enum RangeMode: String, CaseIterable {
        case once = "只上一次"
        case weeks = "按教学周"
        case dates = "按日期"
    }

    let operation: Operation
    let week: Int
    var onSaved: (() -> Void)?
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var teacher = ""
    @State private var room = ""
    @State private var days: Set<Int> = [1]
    @State private var day = 1
    @State private var start = 1
    @State private var end = 1
    @State private var rangeMode = RangeMode.once
    @State private var firstWeek = 1
    @State private var lastWeek = 1
    @State private var firstDate = Date()
    @State private var lastDate = Date()
    @State private var selectedWeeks: Set<Int> = []
    @State private var weekOffset = 0
    @State private var error: String?
    @State private var conflicts: [TimetableConflict] = []
    @State private var editID = UUID()
    @State private var scope: [String] = []
    @State private var initialized = false

    private let dayLabels = ["一", "二", "三", "四", "五", "六", "日"]

    private var mode: Mode { operation.mode }

    private var title: String {
        switch mode {
        case .add: return "添加课程"
        case .move: return "修改课程"
        case .remove: return "移除课程"
        }
    }

    private var currentScope: [String] { [app.studentID, app.selectedSemesterID, app.kind.rawValue] }

    private var calendarRange: ClosedRange<Date> {
        let monday = app.semesterStartMonday
        return TimetableDates.date(week: 1, day: 1, monday: monday)
            ... TimetableDates.date(week: TimetableDates.weeks.upperBound, day: 7, monday: monday)
    }

    private var course: ManualCourse {
        let range: ManualCourse.Range
        switch rangeMode {
        case .once:
            range = .weeks(firstWeek, firstWeek)
        case .weeks:
            let sorted = selectedWeeks.filter(TimetableDates.weeks.contains).sorted()
            if let first = sorted.first, let last = sorted.last, sorted.count == (last - first + 1) {
                range = .weeks(first, last)
            } else {
                range = .weekList(sorted)
            }
        case .dates:
            range = .dates(firstDate, lastDate)
        }
        return ManualCourse(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            teacher: teacher.trimmingCharacters(in: .whitespacesAndNewlines),
                            room: room.trimmingCharacters(in: .whitespacesAndNewlines),
                            days: rangeMode == .once ? [day] : days, startPeriod: start,
                            endPeriod: end, range: range)
    }

    private var dates: [Date] {
        let course = course
        let monday = app.semesterStartMonday
        return course.days.flatMap { day in
            course.weeks(for: day, monday: monday).map { TimetableDates.date(week: $0, day: day, monday: monday) }
        }.sorted()
    }

    private var maximumStart: Int { max(1, app.unitCount - (operation.block?.span ?? 1) + 1) }
    private var trimmedRoom: String { room.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var weekOffsetRange: ClosedRange<Int> {
        guard let first = selectedWeeks.min(), let last = selectedWeeks.max() else { return 0...0 }
        let lower = TimetableDates.weeks.lowerBound - first
        let upper = TimetableDates.weeks.upperBound - last
        return lower <= upper ? lower...upper : 0...0
    }

    private var singleSelectedWeek: Int? {
        selectedWeeks.count == 1 ? selectedWeeks.first : nil
    }

    private var effectiveWeekOffset: Int {
        min(max(weekOffset, weekOffsetRange.lowerBound), weekOffsetRange.upperBound)
    }

    private var targetWeekBinding: Binding<Int> {
        Binding(
            get: {
                guard let base = singleSelectedWeek else { return firstWeek }
                return min(max(base + effectiveWeekOffset, TimetableDates.weeks.lowerBound), TimetableDates.weeks.upperBound)
            },
            set: { newValue in
                guard let base = singleSelectedWeek else { return }
                weekOffset = newValue - base
            }
        )
    }

    private var clampedWeekOffsetBinding: Binding<Int> {
        Binding(
            get: { effectiveWeekOffset },
            set: { weekOffset = $0 }
        )
    }

    private var changesTime: Bool {
        guard let block = operation.block else { return true }
        return block.day != day || block.startPeriod != start || effectiveWeekOffset != 0
    }

    private var valid: Bool {
        guard initialized, scope == currentScope, app.canEditTimetable else { return false }
        if mode == .add { return !course.name.isEmpty && !dates.isEmpty && start <= end }
        return !selectedWeeks.isEmpty && (mode == .remove || (
            start <= maximumStart && (changesTime || operation.block?.room != trimmedRoom)
        ))
    }

    private var sheetTint: Color {
        switch mode {
        case .remove:
            return .red
        case .move:
            return operation.block.map(CoursePalette.color(for:)) ?? Color.accentColor
        case .add:
            return CoursePalette.color(forCourseKey: "local-" + editID.uuidString)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                XAmbientTopGlow(color: sheetTint, secondaryColor: sheetTint.opacity(0.45), height: 160)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if mode == .add {
                            addFields
                        } else if let block = operation.block {
                            editCard(tint: sheetTint) {
                                HStack(spacing: 12) {
                                    XIconBadge(
                                        systemName: mode == .remove ? "trash.fill" : "book.closed.fill",
                                        tint: sheetTint,
                                        size: 38
                                    )
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(block.name)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                        Text("原时间：周\(block.weekdayLabel) \(block.periodText)")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }

                            if mode == .move {
                                editCard {
                                    XCardHeader(
                                        systemName: "clock.fill",
                                        tint: sheetTint,
                                        title: "调整后安排",
                                        showsChevron: false
                                    )

                                    if singleSelectedWeek != nil {
                                        weekPickerRow("目标周次", selection: targetWeekBinding, range: TimetableDates.weeks)
                                        Divider()
                                    } else if !selectedWeeks.isEmpty {
                                        HStack {
                                            Text("周次调整")
                                                .font(.subheadline)
                                            Spacer()
                                            Picker("周次调整", selection: clampedWeekOffsetBinding) {
                                                ForEach(Array(weekOffsetRange), id: \.self) { offset in
                                                    Text(weekOffsetLabel(offset)).tag(offset)
                                                }
                                            }
                                            .labelsHidden()
                                        }
                                        if effectiveWeekOffset != 0 {
                                            let targets = selectedWeeks.sorted().map { $0 + effectiveWeekOffset }
                                            LabeledContent("调至周次", value: "第 \(weekList(targets)) 周")
                                                .font(.subheadline)
                                        }
                                        Divider()
                                    }

                                    weekdayButtons(singleSelection: true)
                                    Divider()
                                    periodPickerRow("起始节次", selection: $start, range: 1...maximumStart)
                                    Divider()
                                    HStack {
                                        Text("结束节次")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text("第 \(start + block.span - 1) 节")
                                            .font(.subheadline.weight(.medium))
                                            .monospacedDigit()
                                    }
                                    Divider()
                                    TextField("教室（选填）", text: $room)
                                        .font(.subheadline)
                                }
                            }

                            weekSelection(block)
                        }

                        if let error {
                            editCard(tint: .red) {
                                HStack(spacing: 8) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(.red)
                                    Text(error)
                                        .font(.subheadline)
                                        .foregroundStyle(.red)
                                }
                            }
                        }

                        if !conflicts.isEmpty {
                            editCard(tint: .orange) {
                                XCardHeader(
                                    systemName: "exclamationmark.triangle.fill",
                                    tint: .orange,
                                    title: "时间冲突",
                                    showsChevron: false
                                )

                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(Array(conflicts.enumerated()), id: \.element.id) { index, conflict in
                                        if index > 0 { Divider() }
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(conflict.course.name)
                                                .font(.subheadline.weight(.semibold))
                                            Text(conflictDetails(conflict))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }

                                Text("保留后，可以在课表中点开冲突查看每门课。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                HStack(spacing: 10) {
                                    Button {
                                        save(allowing: conflictSignature(conflicts))
                                    } label: {
                                        Text("仍然保存")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 40)
                                            .background(Color.orange, in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
                                    }
                                    .buttonStyle(XCardPressStyle())

                                    Button {
                                        clearConflicts()
                                    } label: {
                                        Text("返回调整")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 40)
                                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
                                    }
                                    .buttonStyle(XCardPressStyle())
                                }
                            }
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
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(mode == .remove ? "确认移除" : "保存") { save() }
                        .disabled(!valid)
                }
            }
            .onAppear(perform: initialize)
            .onChange(of: selectedWeeks) { _, _ in
                let range = weekOffsetRange
                if weekOffset < range.lowerBound {
                    weekOffset = range.lowerBound
                } else if weekOffset > range.upperBound {
                    weekOffset = range.upperBound
                }
            }
            .onChange(of: draftKey) { _, _ in clearConflicts() }
        }
    }

    private func editCard<Content: View>(tint: Color? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .xCard(tint: tint, tintStrength: 0.08, cornerRadius: XRadius.card)
    }

    private var draftKey: [String] {
        [name, teacher, room, String(day), days.sorted().description, String(start), String(end),
         rangeMode.rawValue, String(firstWeek), String(lastWeek), firstDate.description,
         lastDate.description, selectedWeeks.sorted().description, String(effectiveWeekOffset)]
    }

    @ViewBuilder private var addFields: some View {
        editCard(tint: sheetTint) {
            HStack(spacing: 12) {
                XIconBadge(systemName: "book.closed.fill", tint: sheetTint, size: 38)
                TextField("课程名", text: $name)
                    .font(.title3.weight(.semibold))
            }
            Divider()
            TextField("教室（选填）", text: $room)
                .font(.subheadline)
            Divider()
            TextField("教师（选填）", text: $teacher)
                .font(.subheadline)
        }

        editCard {
            XCardHeader(
                systemName: "clock.fill",
                tint: sheetTint,
                title: "节次与重复规则",
                showsChevron: false
            )

            periodPickerRow("起始节次", selection: $start, range: 1...max(1, app.unitCount))
            Divider()
            periodPickerRow("结束节次", selection: $end, range: start...max(start, app.unitCount))
                .onChange(of: start) { _, value in end = max(value, end) }
            Divider()

            HStack {
                Text("范围")
                    .font(.subheadline)
                Spacer()
                Picker("范围", selection: $rangeMode) {
                    ForEach(RangeMode.allCases.filter { $0 != .dates || app.canUseTimetableDates }, id: \.self) {
                        Text($0.rawValue).tag($0)
                    }
                }
                .labelsHidden()
            }

            weekdayButtons(singleSelection: rangeMode == .once)

            switch rangeMode {
            case .once:
                Divider()
                weekPickerRow("上课周次", selection: $firstWeek, range: TimetableDates.weeks)
            case .weeks:
                Divider()
                WeekGridSelector(selectedWeeks: $selectedWeeks, referenceWeek: firstWeek)
            case .dates:
                Divider()
                DatePicker("开始日期", selection: $firstDate, in: calendarRange, displayedComponents: .date)
                    .font(.subheadline)
                Divider()
                DatePicker("结束日期", selection: $lastDate, in: calendarRange, displayedComponents: .date)
                    .font(.subheadline)
                    .onChange(of: firstDate) { _, value in lastDate = max(value, lastDate) }
            }
        }

        coursePreview
    }

    private func weekdayButtons(singleSelection: Bool) -> some View {
        HStack(spacing: 0) {
            ForEach(1...7, id: \.self) { value in
                let isSelected = singleSelection ? day == value : days.contains(value)
                let label = dayLabels[value - 1]
                Button {
                    if singleSelection {
                        day = value
                    } else if isSelected {
                        days.remove(value)
                    } else {
                        days.insert(value)
                    }
                } label: {
                    Text(label)
                        .font(.callout.weight(.semibold))
                        .minimumScaleFactor(0.7)
                        .frame(width: 34, height: 34)
                        .foregroundStyle(isSelected ? .white : .primary)
                        .background(isSelected ? sheetTint : Color(uiColor: .tertiarySystemFill), in: Circle())
                        .shadow(color: isSelected ? sheetTint.opacity(0.24) : .clear, radius: 4, x: 0, y: 2)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("星期" + label)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private var coursePreview: some View {
        let draft = course
        let scheduledDates = dates
        let tint = CoursePalette.color(forCourseKey: "local-" + editID.uuidString)
        let weekdays = draft.days.sorted().map { dayLabels[$0 - 1] }.joined(separator: "、")
        let periods = start == end ? "第 \(start) 节" : "第 \(start)–\(end) 节"

        return VStack(alignment: .leading, spacing: 8) {
            XCardHeader(
                systemName: "eye.fill",
                tint: tint,
                title: "预览",
                showsChevron: false
            )

            VStack(alignment: .leading, spacing: 5) {
                Text(draft.name.isEmpty ? "课程名" : draft.name)
                    .font(.headline)
                    .foregroundStyle(draft.name.isEmpty ? .secondary : .primary)
                Text(weekdays.isEmpty ? periods : "周\(weekdays) · \(periods)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                let details = [draft.room, draft.teacher].filter { !$0.isEmpty }
                if !details.isEmpty {
                    Text(details.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let first = scheduledDates.first, let last = scheduledDates.last {
                    let firstLabel = first.formatted(date: .abbreviated, time: .omitted)
                    let lastLabel = last.formatted(date: .abbreviated, time: .omitted)
                    let dateLabel = first == last ? firstLabel : firstLabel + " – " + lastLabel
                    let countLabel = "\(scheduledDates.count) 次"
                    let summary = app.canUseTimetableDates
                        ? (first == last ? dateLabel : dateLabel + " · " + countLabel)
                        : countLabel
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "calendar")
                            .accessibilityHidden(true)
                        Text(summary)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                } else {
                    Text("所选范围内没有符合重复规则的日期。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, 12)
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(tint)
                    .frame(width: 3)
                    .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(tint: tint, tintStrength: 0.08, cornerRadius: XRadius.card)
        .accessibilityElement(children: .combine)
    }

    private func periodPickerRow(_ title: String, selection: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
            Spacer()
            Picker(title, selection: selection) {
                ForEach(range, id: \.self) { Text("第 \($0) 节").tag($0) }
            }
            .labelsHidden()
        }
    }

    private func weekPickerRow(_ title: String, selection: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
            Spacer()
            Picker(title, selection: selection) {
                ForEach(range, id: \.self) { Text("第 \($0) 周").tag($0) }
            }
            .labelsHidden()
        }
    }

    private func weekOffsetLabel(_ offset: Int) -> String {
        if offset == 0 { return "不跨周" }
        return offset > 0 ? "延后 \(offset) 周" : "提前 \(-offset) 周"
    }

    private func weekSelection(_ block: CourseBlock) -> some View {
        let available = block.weeks.filter(TimetableDates.weeks.contains).sorted()
        return editCard {
            XCardHeader(
                systemName: "calendar",
                tint: sheetTint,
                title: "影响周次",
                trailing: selectedWeeks.isEmpty ? nil : "已选 \(selectedWeeks.count) 周",
                showsChevron: false
            )
            WeekGridSelector(
                selectedWeeks: $selectedWeeks,
                availableWeeks: available,
                referenceWeek: week
            )
        }
    }

    private func initialize() {
        guard !initialized else { return }
        scope = currentScope
        firstWeek = min(max(week, 1), TimetableDates.weeks.upperBound)
        lastWeek = firstWeek
        selectedWeeks = [firstWeek]
        if let block = operation.block {
            day = block.day
            start = min(block.startPeriod, maximumStart)
            room = block.room
        } else {
            let calendar = TimetableDates.calendar
            let today = Date()
            if TimetableDates.week(of: today, monday: app.semesterStartMonday) == firstWeek {
                day = (calendar.component(.weekday, from: today) + 5) % 7 + 1
            }
            days = [day]
        }
        firstDate = TimetableDates.date(week: firstWeek, day: day, monday: app.semesterStartMonday)
        lastDate = firstDate
        initialized = true
    }

    private func clearConflicts() {
        conflicts = []
        error = nil
    }

    private func weekList(_ weeks: [Int]) -> String { weeks.map(String.init).joined(separator: "、") }

    private func conflictDetails(_ conflict: TimetableConflict) -> String {
        let time = "周\(conflict.course.weekdayLabel) \(conflict.course.periodText)"
        if mode == .add && rangeMode == .dates {
            let dates = conflict.weeks.map { week in
                TimetableDates.date(week: week, day: conflict.course.day, monday: app.semesterStartMonday)
                    .formatted(date: .abbreviated, time: .omitted)
            }
            return time + " · " + dates.joined(separator: "、")
        }
        return time + " · 第 \(weekList(conflict.weeks)) 周"
    }

    private func conflictSignature(_ conflicts: [TimetableConflict]) -> [String] {
        conflicts.map { "\($0.id):\(weekList($0.weeks))" }.sorted()
    }

    private func save(allowing accepted: [String] = []) {
        guard valid else { return }
        do {
            let change: TimetableEdit.Change
            if let block = operation.block {
                let source = TimetableEdit.Source(
                    ids: block.occurrenceIDs, name: block.name, courseKey: block.courseKey,
                    weeks: selectedWeeks.sorted().map { value in
                        block.usesFixedDates
                            ? .date(TimetableDates.date(week: value, day: block.day, monday: app.semesterStartMonday))
                            : .teachingWeek(value)
                    }
                )
                let roomOverride = trimmedRoom == block.room ? nil : trimmedRoom
                let offsetOverride = effectiveWeekOffset == 0 ? nil : effectiveWeekOffset
                change = mode == .move
                    ? .move(source, .init(day: day, startPeriod: start, room: roomOverride, weekOffset: offsetOverride))
                    : .remove(source)
            } else {
                change = .add(course)
            }
            let edit = TimetableEdit(id: editID, change: change)
            let edits = app.timetableEdits + [edit]
            let result = app.editedTimetable(edits)
            guard result.pending[editID] == nil else { throw TimetableEditError.sourceChanged }
            let blocks = result.occurrences.courseBlocks()
            let added = blocks.filter { $0.id.hasPrefix(edit.prefix) }
            let others = blocks.filter {
                !$0.id.hasPrefix(edit.prefix) && TimetableDisplaySettings.shouldDisplay($0)
            }
            let found = changesTime
                ? TimetableConflict.find(added: added, among: others)
                : []
            if !found.isEmpty, accepted != conflictSignature(found) {
                conflicts = found
                return
            }
            try app.saveTimetableEdits(edits)
            dismiss()
            onSaved?()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
