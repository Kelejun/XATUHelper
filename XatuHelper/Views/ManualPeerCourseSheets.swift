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
        let peerTint = PeerPalette.color(for: colorIndex)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(systemName: "person.fill", tint: peerTint, title: "成员信息", showsChevron: false)

                        TextField("昵称（必填）", text: $nickname)
                            .onChange(of: nickname) { _, newValue in
                                if newValue.count > 20 { nickname = String(newValue.prefix(20)) }
                            }
                            .padding(.vertical, 2)

                        Divider().opacity(0.65)

                        TextField("学校名称（选填）", text: $schoolName)
                            .onChange(of: schoolName) { _, newValue in
                                if newValue.count > 24 { schoolName = String(newValue.prefix(24)) }
                            }
                            .padding(.vertical, 2)

                        Divider().opacity(0.65)

                        PeerColorPickerRow(colorIndex: $colorIndex)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(tint: peerTint, tintStrength: 0.07, cornerRadius: XRadius.card)

                    VStack(alignment: .leading, spacing: 8) {
                        VStack(alignment: .leading, spacing: 12) {
                            XCardHeader(systemName: "calendar.badge.clock", tint: peerTint, title: "开学周次", showsChevron: false)

                            LabeledContent("周次对齐") {
                                Picker("周次对齐", selection: $weekOffset) {
                                    ForEach(-6...6, id: \.self) { offset in
                                        Text(PeerTimetable.weekOffsetLabel(offset)).tag(offset)
                                    }
                                }
                                .pickerStyle(.menu)
                                .labelsHidden()
                            }
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .xCard(cornerRadius: XRadius.card)

                        Text("若对方学校开学周次与本校不同，可在此调整偏移，查看本校课表时会自动换算对应教学周。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background {
                ZStack(alignment: .top) {
                    Color(.systemGroupedBackground).ignoresSafeArea()
                    XAmbientTopGlow(color: peerTint, secondaryColor: peerTint.opacity(0.45), height: 180)
                        .opacity(0.85)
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
        .presentationDragIndicator(.visible)
    }
}

/// 手动外校课表的课程管理列表：支持连续录入、点击编辑、长按菜单删除
struct ManualPeerCourseManagerSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let peerID: String
    let defaultWeek: Int
    var onRequestQRUpdate: ((PeerTimetable) -> Void)? = nil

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
                    let peerTint = PeerPalette.color(for: peer.colorIndex)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            peerHeaderCard(peer: peer, tint: peerTint)

                            if groupedByDay.isEmpty {
                                emptyCoursesCard(tint: peerTint)
                            } else {
                                ForEach(groupedByDay, id: \.day) { group in
                                    dayCoursesCard(group: group, tint: peerTint)
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 12)
                        .padding(.bottom, 28)
                        .frame(maxWidth: 720)
                        .frame(maxWidth: .infinity)
                    }
                    .background {
                        ZStack(alignment: .top) {
                            Color(.systemGroupedBackground)
                                .ignoresSafeArea()
                            XAmbientTopGlow(color: peerTint, secondaryColor: peerTint.opacity(0.45), height: 180)
                                .opacity(0.85)
                        }
                    }
                    .navigationTitle("\(peer.nickname)的课程")
                } else {
                    ContentUnavailableView("成员不存在", systemImage: "person.slash")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.systemGroupedBackground).ignoresSafeArea())
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("完成")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showAddCourse = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(peer == nil)
                    .accessibilityLabel("添加课程")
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
        .presentationDragIndicator(.visible)
    }

    private func peerHeaderCard(peer: PeerTimetable, tint: Color) -> some View {
        let details = [
            peer.trimmedSchoolName.isEmpty ? "外校课表" : peer.trimmedSchoolName,
            PeerTimetable.weekOffsetLabel(peer.effectiveWeekOffset),
        ].joined(separator: " · ")

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                XIconBadge(systemName: "person.fill", tint: tint, size: 40)

                VStack(alignment: .leading, spacing: 3) {
                    Text(peer.nickname)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(details)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)
            }

            HStack(spacing: 10) {
                if let onRequestQRUpdate {
                    Button {
                        onRequestQRUpdate(peer)
                        dismiss()
                    } label: {
                        Label("扫码更新", systemImage: "qrcode.viewfinder")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
                    }
                    .buttonStyle(XCardPressStyle())
                }

                Button {
                    showEditMeta = true
                } label: {
                    Label("编辑资料", systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
                }
                .buttonStyle(XCardPressStyle())
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(tint: tint, tintStrength: 0.08, cornerRadius: XRadius.card)
    }

    private func emptyCoursesCard(tint: Color) -> some View {
        VStack(spacing: 12) {
            XIconBadge(systemName: "calendar.badge.plus", tint: tint, size: 52)
            Text("还没有添加课程")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
            Text("录入后即可在课表页单人查看、双人对比或多人查空课。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                showAddCourse = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                    Text("添加课程")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(tint)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
        .xCard(tint: tint, tintStrength: 0.06, cornerRadius: XRadius.card)
    }

    private func dayCoursesCard(group: (day: Int, blocks: [CourseBlock]), tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            XCardHeader(
                systemName: "calendar",
                tint: tint,
                title: "周\(group.blocks[0].weekdayLabel)",
                trailing: "\(group.blocks.count) 门",
                showsChevron: false
            )

            VStack(spacing: 0) {
                ForEach(Array(group.blocks.enumerated()), id: \.element.id) { index, block in
                    if index > 0 {
                        Divider().opacity(0.65).padding(.vertical, 10)
                    }

                    Button {
                        editingBlock = block
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(block.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(block.periodText)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                let meta = [block.weeksText, block.room, block.teacher]
                                    .filter { !$0.isEmpty }
                                    .joined(separator: " · ")
                                if !meta.isEmpty {
                                    Text(meta)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(XCardChildPressStyle())
                    .contextMenu {
                        Button {
                            editingBlock = block
                        } label: {
                            Label("编辑", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            app.removeManualPeerCourse(peerID: peerID, occurrenceIDs: block.occurrenceIDs)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(cornerRadius: XRadius.card)
        .xCardPressContainer()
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
        } else {
            _name = State(initialValue: "")
            _room = State(initialValue: "")
            _teacher = State(initialValue: "")
            _day = State(initialValue: 1)
            _startPeriod = State(initialValue: 1)
            _endPeriod = State(initialValue: 2)
            _selectedWeeks = State(initialValue: Set(1...16))
        }
    }

    private var peer: PeerTimetable? {
        app.peerTimetables.first { $0.id == peerID }
    }

    private var maxPeriod: Int {
        max(1, max(app.unitCount, PeriodSchedule.periodCount))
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
        let peerTint = PeerPalette.color(for: peer?.colorIndex ?? 0)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(systemName: "book.closed.fill", tint: peerTint, title: "课程信息", showsChevron: false)

                        TextField("课程名称（必填）", text: $name)
                            .onChange(of: name) { _, newValue in
                                if newValue.count > 40 { name = String(newValue.prefix(40)) }
                            }
                            .padding(.vertical, 2)

                        Divider().opacity(0.65)

                        TextField("教室地点（选填）", text: $room)
                            .onChange(of: room) { _, newValue in
                                if newValue.count > 24 { room = String(newValue.prefix(24)) }
                            }
                            .padding(.vertical, 2)

                        Divider().opacity(0.65)

                        TextField("任课教师（选填）", text: $teacher)
                            .onChange(of: teacher) { _, newValue in
                                if newValue.count > 20 { teacher = String(newValue.prefix(20)) }
                            }
                            .padding(.vertical, 2)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(tint: peerTint, tintStrength: 0.06, cornerRadius: XRadius.card)

                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(systemName: "clock.fill", tint: peerTint, title: "上课时间", showsChevron: false)

                        LabeledContent("星期") {
                            Picker("星期", selection: $day) {
                                ForEach(1...7, id: \.self) { value in
                                    Text(dayLabels[value - 1]).tag(value)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }

                        Divider().opacity(0.65)

                        LabeledContent("开始节次") {
                            Picker("开始节次", selection: $startPeriod) {
                                ForEach(1...maxPeriod, id: \.self) { period in
                                    Text("第 \(period) 节 (\(PeriodSchedule.startTime(period)))").tag(period)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }
                        .onChange(of: startPeriod) { _, newStart in
                            if endPeriod < newStart {
                                endPeriod = newStart
                            }
                        }

                        Divider().opacity(0.65)

                        LabeledContent("结束节次") {
                            Picker("结束节次", selection: $endPeriod) {
                                ForEach(startPeriod...maxPeriod, id: \.self) { period in
                                    Text("第 \(period) 节 (\(PeriodSchedule.endTime(period)))").tag(period)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(cornerRadius: XRadius.card)
                    .onAppear {
                        startPeriod = min(max(startPeriod, 1), maxPeriod)
                        endPeriod = min(max(endPeriod, startPeriod), maxPeriod)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(
                            systemName: "calendar",
                            tint: peerTint,
                            title: "上课周次",
                            trailing: selectedWeeks.isEmpty ? nil : "已选 \(selectedWeeks.count) 周",
                            showsChevron: false
                        )

                        WeekGridSelector(selectedWeeks: $selectedWeeks, referenceWeek: clampedDefaultWeek)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(cornerRadius: XRadius.card)

                    if !conflicts.isEmpty {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.subheadline)
                                .foregroundStyle(.orange)
                            Text("与「\(conflicts.map(\.name).joined(separator: "、"))」存在时段重叠，仍可保存。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .xCard(tint: .orange, tintStrength: 0.10, cornerRadius: XRadius.callout)
                    }

                    if let editingBlock {
                        Button(role: .destructive) {
                            app.removeManualPeerCourse(peerID: peerID, occurrenceIDs: editingBlock.occurrenceIDs)
                            dismiss()
                            onFinished?()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "trash")
                                Text("删除这门课程")
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 14)
                            .xCard(tint: .red, tintStrength: 0.04, cornerRadius: XRadius.card)
                        }
                        .buttonStyle(XCardPressStyle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background {
                ZStack(alignment: .top) {
                    Color(.systemGroupedBackground).ignoresSafeArea()
                    XAmbientTopGlow(color: peerTint, secondaryColor: peerTint.opacity(0.45), height: 180)
                        .opacity(0.85)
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
        .presentationDragIndicator(.visible)
    }

    private var clampedDefaultWeek: Int {
        min(max(defaultWeek + (peer?.effectiveWeekOffset ?? 0), 1), 30)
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
