import SwiftUI
import UIKit

/// 点击 weekBar 右侧胶囊弹出的成员选择与管理 Sheet
struct PeerSelectorSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let week: Int
    let showWeekend: Bool
    let participants: [TimetableParticipant]
    let onOpenShare: () -> Void
    let onOpenScanner: () -> Void
    let onOpenManualCreate: () -> Void
    let onOpenManualManage: (PeerTimetable) -> Void
    let onOpenCommonFree: () -> Void

    @State private var editingPeer: PeerTimetable?

    private var modeSummary: String {
        switch participants.count {
        case 0, 1:
            if let only = participants.first, !only.isSelf {
                return "当前查看 \(only.name) 的课表"
            }
            return "单人课表"
        case 2:
            return "双人同屏对比"
        default:
            return "多人查空课 · 已选 \(participants.count) 人"
        }
    }

    private var commonFreeCount: Int {
        guard participants.count >= 3 else { return 0 }
        let periodCount = max(participants.flatMap(\.blocks).map(\.endPeriod).max() ?? 0, min(max(app.unitCount, 8), 12))
        return MultiTimetablePlanner.commonFreeSlots(
            participants: participants,
            dayCount: showWeekend ? 7 : 5,
            periodCount: periodCount
        ).count
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    memberRow(
                        id: TimetableMemberID.selfID,
                        name: "我",
                        subtitle: app.kind == .student ? "我的课表" : "我的个人课表",
                        colorIndex: PeerPalette.selfColorIndex,
                        isSelected: app.isParticipantSelected(TimetableMemberID.selfID)
                    )

                    ForEach(app.peerTimetables) { peer in
                        HStack(spacing: 12) {
                            memberRow(
                                id: peer.id,
                                name: peer.nickname,
                                subtitle: peerSubtitle(for: peer),
                                colorIndex: peer.colorIndex,
                                isSelected: app.isParticipantSelected(peer.id)
                            )

                            Menu {
                                if peer.isManualPeer {
                                    Button {
                                        dismiss()
                                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                            onOpenManualManage(peer)
                                        }
                                    } label: {
                                        Label("管理课程", systemImage: "calendar.badge.plus")
                                    }
                                }
                                Button {
                                    editingPeer = peer
                                } label: {
                                    Label("备注与配色", systemImage: "paintpalette")
                                }
                                Button(role: .destructive) {
                                    app.deletePeerTimetable(id: peer.id)
                                } label: {
                                    Label("移除课表", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                                    .font(.body)
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 4)
                            }
                            .buttonStyle(.borderless)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                app.deletePeerTimetable(id: peer.id)
                            } label: {
                                Label("移除", systemImage: "trash")
                            }
                            if peer.isManualPeer {
                                Button {
                                    dismiss()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                        onOpenManualManage(peer)
                                    }
                                } label: {
                                    Label("课程", systemImage: "calendar")
                                }
                                .tint(.indigo)
                            }
                            Button {
                                editingPeer = peer
                            } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                    }
                } header: {
                    Text(modeSummary)
                } footer: {
                    if app.peerTimetables.isEmpty {
                        Text("当前学期（\(app.semesterName)）还没有好友课表。扫描好友的二维码即可加入，按学期自动归档。")
                    } else {
                        Text("勾选 1 人看单人课表，勾选 2 人进入双人同屏对比，勾选 3 人及以上自动切换多人查空课。")
                    }
                }

                if participants.count >= 3 {
                    Section {
                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                onOpenCommonFree()
                            }
                        } label: {
                            HStack {
                                Label("查看第 \(week) 周共同空课", systemImage: "calendar.badge.checkmark")
                                    .foregroundStyle(Color(red: 0.12, green: 0.56, blue: 0.34))
                                Spacer()
                                Text("\(commonFreeCount) 个时段")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("添加与共享") {
                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            onOpenScanner()
                        }
                    } label: {
                        Label("扫一扫 / 相册导入好友课表", systemImage: "qrcode.viewfinder")
                    }

                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            onOpenManualCreate()
                        }
                    } label: {
                        Label("手动添加外校课表", systemImage: "person.badge.plus")
                    }

                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            onOpenShare()
                        }
                    } label: {
                        Label("展示我的课表二维码", systemImage: "qrcode")
                    }
                }
            }
            .navigationTitle("多人课表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $editingPeer) { peer in
                PeerEditSheet(peer: peer)
            }
        }
    }

    private func memberRow(
        id: String,
        name: String,
        subtitle: String,
        colorIndex: Int,
        isSelected: Bool
    ) -> some View {
        Button {
            app.toggleParticipant(id)
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(PeerPalette.color(for: colorIndex))
                    .frame(width: 12, height: 12)

                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? PeerPalette.color(for: colorIndex) : Color(.tertiaryLabel))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func peerSubtitle(for peer: PeerTimetable) -> String {
        if peer.isManualPeer {
            var parts: [String] = []
            parts.append(peer.trimmedSchoolName.isEmpty ? "外校课表" : peer.trimmedSchoolName)
            parts.append("\(peer.allCourseBlocks.count) 项课程")
            if peer.effectiveWeekOffset != 0 {
                parts.append(PeerTimetable.weekOffsetLabel(peer.effectiveWeekOffset))
            }
            return parts.joined(separator: " · ")
        }
        return "\(peer.contentSummaryLabel) · \(Self.dateFormatter.string(from: peer.importedAt))导入"
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "M/d"
        return formatter
    }()
}

/// 扫码/相册识别成功后的导入确认 Sheet
struct PeerImportConfirmSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let payload: TimetableShareCodec.Payload
    let onSaved: (PeerTimetable, Bool) -> Void

    @State private var nickname: String
    @State private var colorIndex: Int

    init(
        payload: TimetableShareCodec.Payload,
        existingPeer: PeerTimetable?,
        suggestedColorIndex: Int,
        onSaved: @escaping (PeerTimetable, Bool) -> Void
    ) {
        self.payload = payload
        self.onSaved = onSaved
        _nickname = State(initialValue: existingPeer?.nickname ?? payload.nickname)
        _colorIndex = State(initialValue: existingPeer?.colorIndex ?? suggestedColorIndex)
    }

    private var existingPeer: PeerTimetable? {
        app.existingPeer(id: payload.memberID, semesterID: payload.semesterID)
    }

    private var isDifferentSemester: Bool {
        !app.activeTimetableSemesterID.isEmpty && payload.semesterID != app.activeTimetableSemesterID
    }

    private var blockCount: Int {
        payload.occurrences.courseBlocks().count
    }

    var body: some View {
        NavigationStack {
            Form {
                if let existingPeer {
                    Section {
                        Label("已存在「\(existingPeer.nickname)」，保存后将更新对方本学期的课表。", systemImage: "arrow.triangle.2.circlepath")
                            .font(.subheadline)
                            .foregroundStyle(.blue)
                    }
                }

                if isDifferentSemester {
                    Section {
                        Label("该课表属于「\(payload.semesterName)」，保存后将按学期归档到对应学期。", systemImage: "calendar.badge.exclamationmark")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                    }
                }

                Section("课表信息") {
                    LabeledContent("学期", value: payload.semesterName)
                    LabeledContent("内容", value: PeerTimetable.describeContent(mode: payload.mode, occurrences: payload.occurrences))
                    LabeledContent("课时块", value: "\(blockCount) 项")
                }

                Section("本地备注与配色") {
                    TextField("昵称", text: $nickname)
                        .onChange(of: nickname) { _, newValue in
                            if newValue.count > 20 {
                                nickname = String(newValue.prefix(20))
                            }
                        }

                    colorPickerRow
                }
            }
            .navigationTitle(existingPeer == nil ? "导入好友课表" : "更新好友课表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existingPeer == nil ? "保存" : "更新") {
                        let cleanName = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
                        let peer = PeerTimetable(
                            id: payload.memberID,
                            nickname: cleanName.isEmpty ? payload.nickname : cleanName,
                            semesterID: payload.semesterID,
                            semesterName: payload.semesterName,
                            mode: payload.mode,
                            colorIndex: colorIndex,
                            importedAt: Date(),
                            occurrences: payload.occurrences
                        )
                        app.savePeerTimetable(peer)
                        onSaved(peer, isDifferentSemester)
                        dismiss()
                    }
                }
            }
        }
    }

    private var colorPickerRow: some View {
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

/// 编辑已有好友的本地备注名、颜色（手动外校课表同时支持修改学校与周次对齐）
struct PeerEditSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let peer: PeerTimetable
    @State private var nickname: String
    @State private var schoolName: String
    @State private var colorIndex: Int
    @State private var weekOffset: Int

    init(peer: PeerTimetable) {
        self.peer = peer
        _nickname = State(initialValue: peer.nickname)
        _schoolName = State(initialValue: peer.trimmedSchoolName)
        _colorIndex = State(initialValue: peer.colorIndex)
        _weekOffset = State(initialValue: peer.effectiveWeekOffset)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("备注与配色") {
                    TextField("昵称", text: $nickname)
                        .onChange(of: nickname) { _, newValue in
                            if newValue.count > 20 {
                                nickname = String(newValue.prefix(20))
                            }
                        }

                    if peer.isManualPeer {
                        TextField("学校名称（选填）", text: $schoolName)
                            .onChange(of: schoolName) { _, newValue in
                                if newValue.count > 24 {
                                    schoolName = String(newValue.prefix(24))
                                }
                            }
                    }

                    PeerColorPickerRow(colorIndex: $colorIndex)
                }

                if peer.isManualPeer {
                    Section {
                        Picker("周次对齐", selection: $weekOffset) {
                            ForEach(-4...4, id: \.self) { offset in
                                Text(PeerTimetable.weekOffsetLabel(offset)).tag(offset)
                            }
                        }
                    } header: {
                        Text("开学周次")
                    } footer: {
                        Text("查看本校教学周时，将自动按此偏移展示对方的对应周次课程。")
                    }
                }
            }
            .navigationTitle("编辑成员")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let clean = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
                        app.updatePeerMetadata(
                            id: peer.id,
                            nickname: clean.isEmpty ? peer.nickname : clean,
                            colorIndex: colorIndex,
                            schoolName: peer.isManualPeer ? schoolName : nil,
                            weekOffset: peer.isManualPeer ? weekOffset : nil
                        )
                        dismiss()
                    }
                }
            }
        }
    }
}

/// 双人同屏对比：点击某时段弹出双方课程详情
struct DualSlotDetailSheet: View {
    let selection: DualSlotSelection
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                participantSection(selection.first, blocks: selection.firstBlocks)
                participantSection(selection.second, blocks: selection.secondBlocks)
            }
            .navigationTitle("周\(selection.weekdayLabel) \(selection.periodText)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func participantSection(_ participant: TimetableParticipant, blocks: [CourseBlock]) -> some View {
        Section {
            if blocks.isEmpty {
                Label("此时段无课", systemImage: "checkmark.circle")
                    .foregroundStyle(Color(red: 0.12, green: 0.56, blue: 0.34))
            } else {
                ForEach(blocks) { block in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(block.name)
                            .font(.headline)
                        Text("周\(block.weekdayLabel) \(block.periodText) · \(block.weeksText)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !block.room.isEmpty || !block.teacher.isEmpty {
                            HStack(spacing: 12) {
                                if !block.room.isEmpty {
                                    Label(block.room, systemImage: "mappin.and.ellipse")
                                }
                                if !block.teacher.isEmpty {
                                    Label(block.teacher, systemImage: "person")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        } header: {
            HStack(spacing: 6) {
                Circle()
                    .fill(PeerPalette.color(for: participant.colorIndex))
                    .frame(width: 8, height: 8)
                Text(participant.name)
            }
        }
    }
}

/// 多人查空课：点击网格块弹出空闲与有课明细
struct GroupSlotDetailSheet: View {
    let run: GroupGridRun
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if !run.freeParticipants.isEmpty {
                    Section("此时空闲（\(run.freeParticipants.count) 人）") {
                        ForEach(run.freeParticipants) { participant in
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(PeerPalette.color(for: participant.colorIndex))
                                    .frame(width: 10, height: 10)
                                Text(participant.name)
                                Spacer()
                                Text("空闲")
                                    .font(.caption)
                                    .foregroundStyle(Color(red: 0.12, green: 0.56, blue: 0.34))
                            }
                        }
                    }
                }

                if !run.busyEntries.isEmpty {
                    Section("此时有课（\(run.busyEntries.count) 人）") {
                        ForEach(run.busyEntries) { entry in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(PeerPalette.color(for: entry.participant.colorIndex))
                                        .frame(width: 10, height: 10)
                                    Text(entry.participant.name)
                                        .font(.subheadline.weight(.semibold))
                                }

                                ForEach(entry.blocks) { block in
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(block.name)
                                            .font(.subheadline)
                                        let details = [block.periodText, block.room, block.teacher]
                                            .filter { !$0.isEmpty }
                                            .joined(separator: " · ")
                                        if !details.isEmpty {
                                            Text(details)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .padding(.leading, 18)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("周\(run.weekdayLabel) \(run.periodText)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

/// 本周共同空课汇总 Sheet（支持一键复制发群里约时间）
struct CommonFreeSlotsSheet: View {
    let week: Int
    let semesterName: String
    let participants: [TimetableParticipant]
    let slots: [CommonFreeSlot]

    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var groupedByDay: [(day: Int, items: [CommonFreeSlot])] {
        let dict = Dictionary(grouping: slots, by: \.day)
        return dict.keys.sorted().compactMap { day in
            guard let items = dict[day] else { return nil }
            return (day, items)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("参与成员（\(participants.count) 人）") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(participants) { participant in
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(PeerPalette.color(for: participant.colorIndex))
                                        .frame(width: 8, height: 8)
                                    Text(participant.name)
                                        .font(.caption.weight(.medium))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color(.tertiarySystemFill), in: Capsule())
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                if groupedByDay.isEmpty {
                    Section {
                        ContentUnavailableView(
                            "暂无全员共同空课",
                            systemImage: "calendar.badge.minus",
                            description: Text("第 \(week) 周内暂无所有成员同时无课的节次")
                        )
                    }
                } else {
                    ForEach(groupedByDay, id: \.day) { group in
                        Section("周\(group.items[0].weekdayLabel)") {
                            ForEach(group.items) { slot in
                                HStack {
                                    Text(slot.periodText)
                                        .font(.body.weight(.medium))
                                    Spacer()
                                    Text(timeSpan(for: slot))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("第 \(week) 周共同空课")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        let summary = MultiTimetablePlanner.formatCommonFreeSummary(
                            week: week,
                            semesterName: semesterName,
                            participantNames: participants.map(\.name),
                            slots: slots
                        )
                        UIPasteboard.general.string = summary
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                            copied = false
                        }
                    } label: {
                        Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .disabled(slots.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func timeSpan(for slot: CommonFreeSlot) -> String {
        let range = PeriodSchedule.range(from: slot.startPeriod, to: slot.endPeriod)
        return range == "-" ? "" : range
    }
}
