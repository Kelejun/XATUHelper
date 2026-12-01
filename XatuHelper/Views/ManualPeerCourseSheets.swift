import SwiftUI

/// 新建手动外校课表 Sheet
struct ManualPeerCreateSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let suggestedColorIndex: Int
    let onCreated: (PeerTimetable) -> Void

    @State private var nickname = ""
    @State private var schoolName = ""
    @State private var colorIndex: Int
    @State private var weekOffset = 0

    init(suggestedColorIndex: Int, onCreated: @escaping (PeerTimetable) -> Void) {
        self.suggestedColorIndex = suggestedColorIndex
        self.onCreated = onCreated
        _colorIndex = State(initialValue: suggestedColorIndex)
    }

    private var canCreate: Bool {
        !nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("成员信息") {
                    TextField("昵称（必填）", text: $nickname)
                        .onChange(of: nickname) { _, newValue in
                            if newValue.count > 20 { nickname = String(newValue.prefix(20)) }
                        }

                    TextField("学校名称（选填）", text: $schoolName)
                        .onChange(of: schoolName) { _, newValue in
                            if newValue.count > 24 { schoolName = String(newValue.prefix(24)) }
                        }

                    PeerColorPickerRow(colorIndex: $colorIndex)
                }

                Section {
                    Picker("周次对齐", selection: $weekOffset) {
                        ForEach(-4...4, id: \.self) { offset in
                            Text(PeerTimetable.weekOffsetLabel(offset)).tag(offset)
                        }
                    }
                } header: {
                    Text("开学周次")
                } footer: {
                    Text("若对方学校开学周次与本校不同，可在此调整偏移，查看本校课表时会自动换算对应教学周。")
                }
            }
            .navigationTitle("添加外校课表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建") {
                        let created = app.createManualPeer(
                            nickname: nickname,
                            schoolName: schoolName,
                            colorIndex: colorIndex,
                            weekOffset: weekOffset
                        )
                        dismiss()
                        onCreated(created)
                    }
                    .disabled(!canCreate)
                }
            }
        }
    }
}

/// 手动外校课表的课程管理列表：支持连续录入、点击编辑、左滑删除
struct ManualPeerCourseManagerSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let peerID: String
    let defaultWeek: Int

    @State private var showAddCourse = false
    @State private var editingBlock: CourseBlock?
    @State private var showEditMeta = false

    private var peer: PeerTimetable? {
        app.peerTimetables.first { $0.id == peerID }
    }

    private var groupedByDay: [(day: Int, blocks: [CourseBlock])] {
        guard let peer else { return [] }
        let dict = Dictionary(grouping: peer.allCourseBlocks, by: \.day)
        return dict.keys.sorted().compactMap { day in
            guard let items = dict[day] else { return nil }
            let sorted = items.sorted { ($0.startPeriod, $0.endPeriod, $0.name) < ($1.startPeriod, $1.endPeriod, $1.name) }
            return (day, sorted)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let peer {
                    List {
                        Section {
                            HStack(spacing: 12) {
                                Circle()
                                    .fill(PeerPalette.color(for: peer.colorIndex))
                                    .frame(width: 12, height: 12)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(peer.nickname)
                                        .font(.headline)
                                    let details = [
                                        peer.trimmedSchoolName.isEmpty ? "外校课表" : peer.trimmedSchoolName,
                                        PeerTimetable.weekOffsetLabel(peer.effectiveWeekOffset),
                                    ].joined(separator: " · ")
                                    Text(details)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("资料") { showEditMeta = true }
                                    .font(.subheadline)
                            }
                        }

                        if groupedByDay.isEmpty {
                            Section {
                                VStack(spacing: 12) {
                                    Image(systemName: "calendar.badge.plus")
                                        .font(.system(size: 32))
                                        .foregroundStyle(.secondary)
                                    Text("还没有添加课程")
                                        .font(.subheadline.weight(.medium))
                                    Text("录入后即可在课表页单人查看、双人对比或多人查空课。")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                    Button {
                                        showAddCourse = true
                                    } label: {
                                        Label("添加课程", systemImage: "plus")
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .padding(.top, 4)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 20)
                            }
                        } else {
                            ForEach(groupedByDay, id: \.day) { group in
                                Section("周\(group.blocks[0].weekdayLabel)") {
                                    ForEach(group.blocks) { block in
                                        Button {
                                            editingBlock = block
                                        } label: {
                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack {
                                                    Text(block.name)
                                                        .font(.body.weight(.medium))
                                                        .foregroundStyle(.primary)
                                                    Spacer()
                                                    Text(block.periodText)
                                                        .font(.caption.monospacedDigit())
                                                        .foregroundStyle(.secondary)
                                                }
                                                let meta = [block.weeksText, block.room, block.teacher]
                                                    .filter { !$0.isEmpty }
                                                    .joined(separator: " · ")
                                                Text(meta)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                            .padding(.vertical, 2)
                                        }
                                        .swipeActions(edge: .trailing) {
                                            Button(role: .destructive) {
                                                app.removeManualPeerCourse(peerID: peerID, occurrenceIDs: block.occurrenceIDs)
                                            } label: {
                                                Label("删除", systemImage: "trash")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .navigationTitle("\(peer.nickname)的课程")
                } else {
                    ContentUnavailableView("成员不存在", systemImage: "person.slash")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showAddCourse = true
                    } label: {
                        Label("添加课程", systemImage: "plus")
                    }
                    .disabled(peer == nil)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $showAddCourse) {
                ManualPeerCourseEditorSheet(peerID: peerID, editingBlock: nil, defaultWeek: defaultWeek)
            }
            .sheet(item: $editingBlock) { block in
                ManualPeerCourseEditorSheet(peerID: peerID, editingBlock: block, defaultWeek: defaultWeek)
            }
            .sheet(isPresented: $showEditMeta) {
                if let peer {
                    PeerEditSheet(peer: peer)
                }
            }
        }
    }
}

/// 添加或编辑外校好友的单门课程
struct ManualPeerCourseEditorSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let peerID: String
    let editingBlock: CourseBlock?
    let defaultWeek: Int
    var onFinished: (() -> Void)? = nil

    @State private var name: String
    @State private var room: String
    @State private var teacher: String
    @State private var day: Int
    @State private var startPeriod: Int
    @State private var endPeriod: Int
    @State private var selectedWeeks: Set<Int>
    @State private var showExtendedWeeks: Bool

    private let dayLabels = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    init(
        peerID: String,
        editingBlock: CourseBlock?,
        defaultWeek: Int,
        onFinished: (() -> Void)? = nil
    ) {
        self.peerID = peerID
        self.editingBlock = editingBlock
        self.defaultWeek = defaultWeek
        self.onFinished = onFinished

        if let block = editingBlock {
            _name = State(initialValue: block.name)
            _room = State(initialValue: block.room)
            _teacher = State(initialValue: block.teacher)
            _day = State(initialValue: block.day)
            _startPeriod = State(initialValue: block.startPeriod)
            _endPeriod = State(initialValue: block.endPeriod)
            _selectedWeeks = State(initialValue: Set(block.weeks))
            _showExtendedWeeks = State(initialValue: (block.weeks.max() ?? 16) > 20)
        } else {
            _name = State(initialValue: "")
            _room = State(initialValue: "")
            _teacher = State(initialValue: "")
            _day = State(initialValue: 1)
            _startPeriod = State(initialValue: 1)
            _endPeriod = State(initialValue: 2)
            _selectedWeeks = State(initialValue: Set(1...16))
            _showExtendedWeeks = State(initialValue: false)
        }
    }

    private var peer: PeerTimetable? {
        app.peerTimetables.first { $0.id == peerID }
    }

    private var maxDisplayWeek: Int {
        showExtendedWeeks ? 30 : 20
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && startPeriod <= endPeriod
            && !selectedWeeks.isEmpty
    }

    private var conflicts: [CourseBlock] {
        guard let peer else { return [] }
        return peer.conflictingBlocks(
            day: day,
            startPeriod: startPeriod,
            endPeriod: endPeriod,
            weeks: Array(selectedWeeks),
            excludingOccurrenceIDs: Set(editingBlock?.occurrenceIDs ?? [])
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("课程信息") {
                    TextField("课程名称（必填）", text: $name)
                        .onChange(of: name) { _, newValue in
                            if newValue.count > 40 { name = String(newValue.prefix(40)) }
                        }
                    TextField("教室地点（选填）", text: $room)
                        .onChange(of: room) { _, newValue in
                            if newValue.count > 24 { room = String(newValue.prefix(24)) }
                        }
                    TextField("任课教师（选填）", text: $teacher)
                        .onChange(of: teacher) { _, newValue in
                            if newValue.count > 20 { teacher = String(newValue.prefix(20)) }
                        }
                }

                Section("上课时间") {
                    Picker("星期", selection: $day) {
                        ForEach(1...7, id: \.self) { value in
                            Text(dayLabels[value - 1]).tag(value)
                        }
                    }

                    Picker("开始节次", selection: $startPeriod) {
                        ForEach(1...12, id: \.self) { period in
                            Text("第 \(period) 节 (\(PeriodSchedule.startTime(period)))").tag(period)
                        }
                    }
                    .onChange(of: startPeriod) { _, newStart in
                        if endPeriod < newStart {
                            endPeriod = newStart
                        }
                    }

                    Picker("结束节次", selection: $endPeriod) {
                        ForEach(startPeriod...12, id: \.self) { period in
                            Text("第 \(period) 节 (\(PeriodSchedule.endTime(period)))").tag(period)
                        }
                    }
                }

                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            presetChip("1-16周") { selectedWeeks = Set(1...16) }
                            presetChip("1-18周") { selectedWeeks = Set(1...18) }
                            presetChip("单周") { selectedWeeks = Set(stride(from: 1, through: 16, by: 2)) }
                            presetChip("双周") { selectedWeeks = Set(stride(from: 2, through: 16, by: 2)) }
                            presetChip("仅第\(clampedDefaultWeek)周") { selectedWeeks = [clampedDefaultWeek] }
                            presetChip("清空") { selectedWeeks = [] }
                        }
                        .padding(.vertical, 2)
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                        ForEach(1...maxDisplayWeek, id: \.self) { week in
                            let on = selectedWeeks.contains(week)
                            Button {
                                if on {
                                    selectedWeeks.remove(week)
                                } else {
                                    selectedWeeks.insert(week)
                                }
                            } label: {
                                Text("\(week)")
                                    .font(.subheadline.monospacedDigit().weight(on ? .semibold : .regular))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .background(
                                        on ? Color.accentColor : Color(.tertiarySystemFill),
                                        in: RoundedRectangle(cornerRadius: 8)
                                    )
                                    .foregroundStyle(on ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)

                    if !showExtendedWeeks {
                        Button("展开至第 30 周") {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showExtendedWeeks = true
                            }
                        }
                        .font(.footnote)
                    }
                } header: {
                    HStack {
                        Text("上课周次")
                        Spacer()
                        if !selectedWeeks.isEmpty {
                            Text("已选 \(selectedWeeks.count) 周")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if !conflicts.isEmpty {
                    Section {
                        Label(
                            "与「\(conflicts.map(\.name).joined(separator: "、"))」存在时段重叠，仍可保存。",
                            systemImage: "exclamationmark.triangle"
                        )
                        .font(.caption)
                        .foregroundStyle(.orange)
                    }
                }

                if let editingBlock {
                    Section {
                        Button("删除这门课程", role: .destructive) {
                            app.removeManualPeerCourse(peerID: peerID, occurrenceIDs: editingBlock.occurrenceIDs)
                            dismiss()
                            onFinished?()
                        }
                    }
                }
            }
            .navigationTitle(editingBlock == nil ? "添加外校课程" : "编辑外校课程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let sortedWeeks = selectedWeeks.sorted()
                        if let editingBlock {
                            app.updateManualPeerCourse(
                                peerID: peerID,
                                replacingOccurrenceIDs: editingBlock.occurrenceIDs,
                                name: name,
                                teacher: teacher,
                                room: room,
                                day: day,
                                startPeriod: startPeriod,
                                endPeriod: endPeriod,
                                weeks: sortedWeeks
                            )
                        } else {
                            app.addManualPeerCourse(
                                peerID: peerID,
                                name: name,
                                teacher: teacher,
                                room: room,
                                day: day,
                                startPeriod: startPeriod,
                                endPeriod: endPeriod,
                                weeks: sortedWeeks
                            )
                        }
                        dismiss()
                        onFinished?()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }

    private var clampedDefaultWeek: Int {
        min(max(defaultWeek + (peer?.effectiveWeekOffset ?? 0), 1), 30)
    }

    private func presetChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(.tertiarySystemFill), in: Capsule())
            .buttonStyle(.plain)
    }
}

/// 复用的 8 色成员配色选择器
struct PeerColorPickerRow: View {
    @Binding var colorIndex: Int

    var body: some View {
        HStack(spacing: 10) {
            Text("颜色")
            Spacer()
            ForEach(0..<PeerPalette.colors.count, id: \.self) { index in
                Button {
                    colorIndex = index
                } label: {
                    ZStack {
                        Circle()
                            .fill(PeerPalette.color(for: index))
                            .frame(width: 24, height: 24)
                        if colorIndex == index {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }
}
