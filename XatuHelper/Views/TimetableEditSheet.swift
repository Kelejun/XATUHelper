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

    private enum TimeInputMode: String, CaseIterable {
        case periods = "按节次"
        case custom = "自定义时间"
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
    @State private var selectedBlockIDs: Set<String> = []
    @State private var cachedRelatedBlocks: [CourseBlock] = []
    @State private var batchStartPeriod: Int? = nil
    @State private var initialRoom = ""
    @State private var timeInputMode: TimeInputMode = .periods
    @State private var customStartDate = TimetableEditSheet.date(fromMinutes: 13 * 60 + 30)
    @State private var customEndDate = TimetableEditSheet.date(fromMinutes: 15 * 60 + 30)
    @State private var weekOffset = 0
    @State private var error: String?
    @State private var conflicts: [TimetableConflict] = []
    @State private var editID = UUID()
    @State private var scope: [String] = []
    @State private var initialized = false
    @Namespace private var rangeModeNamespace
    @Namespace private var timeModeNamespace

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

    private static func date(fromMinutes totalMinutes: Int) -> Date {
        let clamped = min(max(totalMinutes, 0), 23 * 60 + 59)
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = clamped / 60
        comps.minute = clamped % 60
        return Calendar.current.date(from: comps) ?? Date()
    }

    private func minutes(from date: Date) -> Int {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
    }

    private var customStartMinutes: Int { minutes(from: customStartDate) }
    private var customEndMinutes: Int { minutes(from: customEndDate) }
    private var customStartString: String { PeriodScheduleConfig.formatMinutes(customStartMinutes) }
    private var customEndString: String { PeriodScheduleConfig.formatMinutes(customEndMinutes) }
    private var hasValidCustomTimeRange: Bool { customEndMinutes > customStartMinutes }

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
        let resolvedStart: Int
        let resolvedEnd: Int
        let customStart: String?
        let customEnd: String?
        if timeInputMode == .custom {
            let approx = app.periodSchedule.approximatePeriodRange(
                startMinutes: customStartMinutes,
                endMinutes: max(customStartMinutes + 1, customEndMinutes)
            )
            resolvedStart = approx.start
            resolvedEnd = approx.end
            customStart = customStartString
            customEnd = customEndString
        } else {
            resolvedStart = start
            resolvedEnd = end
            customStart = nil
            customEnd = nil
        }
        return ManualCourse(name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                            teacher: teacher.trimmingCharacters(in: .whitespacesAndNewlines),
                            room: room.trimmingCharacters(in: .whitespacesAndNewlines),
                            days: rangeMode == .once ? [day] : days,
                            startPeriod: resolvedStart,
                            endPeriod: resolvedEnd,
                            range: range,
                            customStartTime: customStart,
                            customEndTime: customEnd)
    }

    private var dates: [Date] {
        let course = course
        let monday = app.semesterStartMonday
        return course.days.flatMap { day in
            course.weeks(for: day, monday: monday).map { TimetableDates.date(week: $0, day: day, monday: monday) }
        }.sorted()
    }

    private var relatedBlocks: [CourseBlock] {
        if !cachedRelatedBlocks.isEmpty { return cachedRelatedBlocks }
        return operation.block.map { [$0] } ?? []
    }

    private var selectedBlocks: [CourseBlock] {
        relatedBlocks.filter { selectedBlockIDs.contains($0.id) }
    }

    private var isMultiSlot: Bool {
        selectedBlocks.count > 1
    }

    private var activeSingleBlock: CourseBlock? {
        selectedBlocks.count == 1 ? selectedBlocks.first : operation.block
    }

    private var commonBatchSpan: Int? {
        guard let first = selectedBlocks.first else { return nil }
        return selectedBlocks.allSatisfy { $0.span == first.span } ? first.span : nil
    }

    private var availableWeeksForSelection: [Int] {
        let sourceBlocks = selectedBlocks.isEmpty ? (operation.block.map { [$0] } ?? []) : selectedBlocks
        return Array(Set(sourceBlocks.flatMap(\.weeks).filter(TimetableDates.weeks.contains))).sorted()
    }

    private var effectiveSelectedWeeks: Set<Int> {
        selectedWeeks.intersection(availableWeeksForSelection)
    }

    private var maximumStart: Int { max(1, app.unitCount - (activeSingleBlock?.span ?? 1) + 1) }
    private var batchMaximumStart: Int? { commonBatchSpan.map { max(1, app.unitCount - $0 + 1) } }
    private var trimmedRoom: String { room.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var roomModifiedInBatch: Bool { trimmedRoom != initialRoom }

    private var hasConsistentRoomsInSelection: Bool {
        guard let first = selectedBlocks.first else { return true }
        return selectedBlocks.allSatisfy { $0.room == first.room }
    }

    private var weekOffsetRange: ClosedRange<Int> {
        guard let first = effectiveSelectedWeeks.min(), let last = effectiveSelectedWeeks.max() else { return 0...0 }
        let lower = TimetableDates.weeks.lowerBound - first
        let upper = TimetableDates.weeks.upperBound - last
        return lower <= upper ? lower...upper : 0...0
    }

    private var singleSelectedWeek: Int? {
        effectiveSelectedWeeks.count == 1 ? effectiveSelectedWeeks.first : nil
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
        switch mode {
        case .add:
            return true
        case .remove:
            return false
        case .move:
            if isMultiSlot {
                return effectiveWeekOffset != 0 || batchStartPeriod != nil
            }
            guard let block = activeSingleBlock else { return true }
            if timeInputMode == .custom {
                return block.day != day
                    || effectiveWeekOffset != 0
                    || block.customStartTime != customStartString
                    || block.customEndTime != customEndString
            }
            return block.day != day
                || block.startPeriod != start
                || effectiveWeekOffset != 0
                || block.hasCustomTime
        }
    }

    private var currentMoveEdits: [TimetableEdit] {
        guard mode == .move else { return [] }
        if isMultiSlot {
            let spec = TimetableEdit.BatchMoveSpec(
                targetDay: nil,
                targetStartPeriod: batchStartPeriod,
                roomOverride: roomModifiedInBatch ? trimmedRoom : nil,
                weekOffset: effectiveWeekOffset
            )
            return TimetableEdit.makeBatchMove(
                blocks: selectedBlocks,
                selectedWeeks: effectiveSelectedWeeks,
                spec: spec,
                monday: app.semesterStartMonday,
                primaryID: editID
            )
        } else if let block = activeSingleBlock {
            let roomOverride = trimmedRoom == block.room ? nil : trimmedRoom
            let targetStart: Int
            let customStart: String?
            let customEnd: String?
            if timeInputMode == .custom {
                let approx = app.periodSchedule.approximatePeriodRange(
                    startMinutes: customStartMinutes,
                    endMinutes: max(customStartMinutes + 1, customEndMinutes)
                )
                targetStart = approx.start
                customStart = customStartString
                customEnd = customEndString
            } else {
                targetStart = start
                customStart = block.hasCustomTime ? "" : nil
                customEnd = block.hasCustomTime ? "" : nil
            }
            let spec = TimetableEdit.BatchMoveSpec(
                targetDay: day,
                targetStartPeriod: targetStart,
                roomOverride: roomOverride,
                weekOffset: effectiveWeekOffset,
                customStartTime: customStart,
                customEndTime: customEnd
            )
            return TimetableEdit.makeBatchMove(
                blocks: [block],
                selectedWeeks: effectiveSelectedWeeks,
                spec: spec,
                monday: app.semesterStartMonday,
                primaryID: editID
            )
        }
        return []
    }

    private var valid: Bool {
        guard initialized, scope == currentScope, app.canEditTimetable else { return false }
        if mode == .add {
            if course.name.isEmpty || dates.isEmpty { return false }
            return timeInputMode == .custom ? hasValidCustomTimeRange : start <= end
        }
        guard !selectedBlocks.isEmpty, !effectiveSelectedWeeks.isEmpty else { return false }
        if mode == .remove { return true }
        let hasOverlappingWeek = selectedBlocks.contains { !Set($0.weeks).intersection(effectiveSelectedWeeks).isEmpty }
        guard hasOverlappingWeek else { return false }
        if isMultiSlot {
            if let batchStart = batchStartPeriod, let maxStart = batchMaximumStart, batchStart > maxStart {
                return false
            }
            return effectiveWeekOffset != 0 || batchStartPeriod != nil || roomModifiedInBatch
        }
        guard let block = activeSingleBlock else { return false }
        if timeInputMode == .custom {
            return hasValidCustomTimeRange && (changesTime || block.room != trimmedRoom)
        }
        return start <= maximumStart && (changesTime || block.room != trimmedRoom)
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
                                        if isMultiSlot {
                                            Text("已选 \(selectedBlocks.count) 个时段 · \(selectedBlocks.map { "周\($0.weekdayLabel)" }.joined(separator: "、"))")
                                                .font(.subheadline)
                                                .foregroundStyle(.secondary)
                                        } else if let current = activeSingleBlock {
                                            Text("原时间：周\(current.weekdayLabel) \(current.displayTimeText)")
                                                .font(.subheadline)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }

                            if relatedBlocks.count > 1 {
                                slotSelectionCard(for: block)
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
                                    } else if !effectiveSelectedWeeks.isEmpty {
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
                                            let targets = effectiveSelectedWeeks.sorted().map { $0 + effectiveWeekOffset }
                                            LabeledContent("调至周次", value: "第 \(weekList(targets)) 周")
                                                .font(.subheadline)
                                        }
                                        Divider()
                                    }

                                    if isMultiSlot {
                                        if let maxStart = batchMaximumStart, let span = commonBatchSpan {
                                            HStack {
                                                Text("节次调整")
                                                    .font(.subheadline)
                                                Spacer()
                                                Picker("节次调整", selection: $batchStartPeriod) {
                                                    Text("保持原节次").tag(Int?.none)
                                                    ForEach(1...maxStart, id: \.self) { value in
                                                        Text("第 \(value) 节").tag(Optional(value))
                                                    }
                                                }
                                                .labelsHidden()
                                            }
                                            if let batchStart = batchStartPeriod {
                                                HStack {
                                                    Text("结束节次")
                                                        .font(.subheadline)
                                                        .foregroundStyle(.secondary)
                                                    Spacer()
                                                    Text("第 \(batchStart + span - 1) 节")
                                                        .font(.subheadline.weight(.medium))
                                                        .monospacedDigit()
                                                }
                                            }
                                            Divider()
                                        }
                                        TextField(
                                            hasConsistentRoomsInSelection ? "教室（选填）" : "教室（留空保持各时段原教室）",
                                            text: $room
                                        )
                                        .font(.subheadline)
                                        Text("各时段将保留原星期，以上修改将同步应用到所选时段。")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        weekdayButtons(singleSelection: true)
                                        Divider()
                                        HStack(spacing: 8) {
                                            Text("时间")
                                                .font(.subheadline)
                                            Spacer(minLength: 4)
                                            timeInputModeToggle
                                        }
                                        if timeInputMode == .custom {
                                            Divider()
                                            customTimePickers
                                        } else {
                                            Divider()
                                            periodPickerRow("起始节次", selection: $start, range: 1...maximumStart)
                                            Divider()
                                            HStack {
                                                Text("结束节次")
                                                    .font(.subheadline)
                                                    .foregroundStyle(.secondary)
                                                Spacer()
                                                Text("第 \(start + (activeSingleBlock?.span ?? block.span) - 1) 节")
                                                    .font(.subheadline.weight(.medium))
                                                    .monospacedDigit()
                                            }
                                        }
                                        Divider()
                                        TextField("教室（选填）", text: $room)
                                            .font(.subheadline)
                                    }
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
            .onChange(of: selectedBlockIDs) { _, _ in
                guard initialized else { return }
                let available = Set(availableWeeksForSelection)
                var nextWeeks = selectedWeeks.intersection(available)
                if nextWeeks.isEmpty, available.contains(week) {
                    nextWeeks = [week]
                }
                if nextWeeks != selectedWeeks {
                    selectedWeeks = nextWeeks
                }
                batchStartPeriod = nil
                if selectedBlocks.count == 1, let single = selectedBlocks.first {
                    day = single.day
                    start = min(single.startPeriod, max(1, app.unitCount - single.span + 1))
                    room = single.room
                    initialRoom = single.room
                    applyCustomTime(from: single)
                } else if selectedBlocks.count > 1 {
                    if let first = selectedBlocks.first, selectedBlocks.allSatisfy({ $0.room == first.room }) {
                        room = first.room
                        initialRoom = first.room
                    } else {
                        room = ""
                        initialRoom = ""
                    }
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
         lastDate.description, selectedWeeks.sorted().description, String(effectiveWeekOffset),
         selectedBlockIDs.sorted().description, String(describing: batchStartPeriod),
         timeInputMode.rawValue, customStartString, customEndString]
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
                title: "时间与重复规则",
                showsChevron: false
            )

            HStack(spacing: 8) {
                Text("时间")
                    .font(.subheadline)
                Spacer(minLength: 4)
                timeInputModeToggle
            }

            if timeInputMode == .custom {
                Divider()
                customTimePickers
            } else {
                Divider()
                periodPickerRow("起始节次", selection: $start, range: 1...max(1, app.unitCount))
                Divider()
                periodPickerRow("结束节次", selection: $end, range: start...max(start, app.unitCount))
                    .onChange(of: start) { _, value in end = max(value, end) }
            }
            Divider()

            HStack(spacing: 8) {
                Text("循环")
                    .font(.subheadline)
                Spacer(minLength: 4)
                rangeModeToggle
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
        let periods: String
        if timeInputMode == .custom {
            periods = "\(customStartString)-\(customEndString)"
        } else {
            periods = start == end ? "第 \(start) 节" : "第 \(start)–\(end) 节"
        }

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

    private var timeInputModeToggle: some View {
        HStack(spacing: 2) {
            ForEach(TimeInputMode.allCases, id: \.self) { option in
                let isSelected = timeInputMode == option
                Button {
                    guard timeInputMode != option else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        timeInputMode = option
                    }
                } label: {
                    Text(option.rawValue)
                        .font(.footnote.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Color(.secondarySystemGroupedBackground))
                                    .overlay {
                                        Capsule().strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                                    }
                                    .shadow(color: Color.black.opacity(0.06), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "timeModeThumb", in: timeModeNamespace)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }

    @ViewBuilder
    private var customTimePickers: some View {
        DatePicker("开始时间", selection: $customStartDate, displayedComponents: .hourAndMinute)
            .font(.subheadline)
            .onChange(of: customStartDate) { _, value in
                let startMins = minutes(from: value)
                if customEndMinutes <= startMins {
                    customEndDate = Self.date(fromMinutes: min(startMins + 45, 23 * 60 + 59))
                }
            }
        Divider()
        DatePicker("结束时间", selection: $customEndDate, displayedComponents: .hourAndMinute)
            .font(.subheadline)
        if !hasValidCustomTimeRange {
            Text("结束时间需晚于开始时间")
                .font(.caption)
                .foregroundStyle(.red)
        }
    }

    private func applyCustomTime(from block: CourseBlock) {
        if let s = block.customStartTime, let e = block.customEndTime,
           let sMin = PeriodScheduleConfig.parseMinutes(s),
           let eMin = PeriodScheduleConfig.parseMinutes(e),
           eMin > sMin {
            timeInputMode = .custom
            customStartDate = Self.date(fromMinutes: sMin)
            customEndDate = Self.date(fromMinutes: eMin)
        } else {
            timeInputMode = .periods
            let sMin = app.periodSchedule.startMinutes(of: block)
            let eMin = app.periodSchedule.endMinutes(of: block)
            customStartDate = Self.date(fromMinutes: sMin)
            customEndDate = Self.date(fromMinutes: max(sMin + 1, eMin))
        }
    }

    private var rangeModeToggle: some View {
        let modes = RangeMode.allCases.filter { $0 != .dates || app.canUseTimetableDates }
        return HStack(spacing: 2) {
            ForEach(modes, id: \.self) { option in
                let isSelected = rangeMode == option
                Button {
                    guard rangeMode != option else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        rangeMode = option
                    }
                } label: {
                    Text(option.rawValue)
                        .font(.footnote.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(Color(.secondarySystemGroupedBackground))
                                    .overlay {
                                        Capsule().strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                                    }
                                    .shadow(color: Color.black.opacity(0.06), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "rangeModeThumb", in: rangeModeNamespace)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color(.tertiarySystemFill), in: Capsule())
    }

    private func slotSelectionCard(for block: CourseBlock) -> some View {
        editCard {
            XCardHeader(
                systemName: "square.stack.3d.up.fill",
                tint: sheetTint,
                title: "影响时段",
                trailing: "已选 \(selectedBlocks.count)/\(relatedBlocks.count)",
                showsChevron: false
            )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    slotPresetChip("仅当前时段") {
                        selectedBlockIDs = [block.id]
                    }
                    slotPresetChip("全选本门课") {
                        selectedBlockIDs = Set(relatedBlocks.map(\.id))
                    }
                }
                .padding(.vertical, 2)
            }

            VStack(spacing: 0) {
                ForEach(Array(relatedBlocks.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider() }
                    let isSelected = selectedBlockIDs.contains(item.id)
                    let subtitle = [item.weeksText, item.shortRoom]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · ")
                    Button {
                        if isSelected {
                            selectedBlockIDs.remove(item.id)
                        } else {
                            selectedBlockIDs.insert(item.id)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(isSelected ? sheetTint : Color(.tertiaryLabel))
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text("周\(item.weekdayLabel) \(item.displayTimeText)")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    if item.id == block.id {
                                        Text("当前")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(sheetTint)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(sheetTint.opacity(0.12), in: Capsule())
                                    }
                                }
                                if !subtitle.isEmpty {
                                    Text(subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 4)
                        }
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("周\(item.weekdayLabel) \(item.periodText)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private func slotPresetChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(.tertiarySystemFill), in: Capsule())
            .buttonStyle(.plain)
    }

    private func weekSelection(_ block: CourseBlock) -> some View {
        let available = availableWeeksForSelection
        return editCard {
            XCardHeader(
                systemName: "calendar",
                tint: sheetTint,
                title: "影响周次",
                trailing: effectiveSelectedWeeks.isEmpty ? nil : "已选 \(effectiveSelectedWeeks.count) 周",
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
            let keyTrimmed = block.courseKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let nameTrimmed = block.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let idSet = Set(block.occurrenceIDs)
            let candidateOccurrences = app.occurrences.filter { item in
                idSet.contains(item.id)
                    || (!keyTrimmed.isEmpty && item.courseKey.trimmingCharacters(in: .whitespacesAndNewlines) == keyTrimmed)
                    || (!nameTrimmed.isEmpty && item.name.trimmingCharacters(in: .whitespacesAndNewlines) == nameTrimmed)
            }
            let displayable = candidateOccurrences.courseBlocks().filter {
                $0.id == block.id || TimetableDisplaySettings.shouldDisplay($0)
            }
            cachedRelatedBlocks = block.relatedCourseBlocks(in: displayable)
            selectedBlockIDs = [block.id]
            day = block.day
            start = min(block.startPeriod, max(1, app.unitCount - block.span + 1))
            room = block.room
            initialRoom = block.room
            batchStartPeriod = nil
            applyCustomTime(from: block)
        } else {
            let calendar = TimetableDates.calendar
            let today = Date()
            if TimetableDates.week(of: today, monday: app.semesterStartMonday) == firstWeek {
                day = (calendar.component(.weekday, from: today) + 5) % 7 + 1
            }
            days = [day]
            let sMin = app.periodSchedule.slots.first.flatMap { PeriodScheduleConfig.parseMinutes($0.start) } ?? (8 * 60)
            customStartDate = Self.date(fromMinutes: sMin)
            customEndDate = Self.date(fromMinutes: min(sMin + 90, 23 * 60 + 59))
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
        let time = "周\(conflict.course.weekdayLabel) \(conflict.course.displayTimeText)"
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
            let newEdits: [TimetableEdit]
            if operation.block != nil {
                if mode == .move {
                    newEdits = currentMoveEdits
                } else {
                    newEdits = TimetableEdit.makeBatchRemove(
                        blocks: selectedBlocks,
                        selectedWeeks: effectiveSelectedWeeks,
                        monday: app.semesterStartMonday,
                        primaryID: editID
                    )
                }
            } else {
                newEdits = [TimetableEdit(id: editID, change: .add(course))]
            }
            guard !newEdits.isEmpty else { return }
            let edits = app.timetableEdits + newEdits
            let result = app.editedTimetable(edits)
            guard newEdits.allSatisfy({ result.pending[$0.id] == nil }) else { throw TimetableEditError.sourceChanged }
            let prefixes = newEdits.map(\.prefix)
            let blocks = result.occurrences.courseBlocks()
            let added = blocks.filter { block in prefixes.contains { block.id.hasPrefix($0) } }
            let others = blocks.filter { block in
                !prefixes.contains { block.id.hasPrefix($0) } && TimetableDisplaySettings.shouldDisplay(block)
            }
            let found = changesTime
                ? TimetableConflict.find(added: added, among: others, periodSchedule: app.periodSchedule)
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
