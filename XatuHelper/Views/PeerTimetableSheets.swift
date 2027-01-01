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
    let onOpenScanner: (PeerTimetable?) -> Void
    let onOpenManualCreate: () -> Void
    let onOpenManualManage: (PeerTimetable) -> Void
    let onOpenCommonFree: () -> Void

    @State private var editingPeer: PeerTimetable?
    @State private var pendingDeletePeer: PeerTimetable?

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
        let periodCount = max(participants.flatMap(\.blocks).map(\.endPeriod).max() ?? 0, max(app.unitCount, 8))
        return MultiTimetablePlanner.commonFreeSlots(
            participants: participants,
            dayCount: showWeekend ? 7 : 5,
            periodCount: periodCount
        ).count
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                XAmbientTopGlow(height: 160)
                    .opacity(0.75)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 12) {
                            XCardHeader(
                                systemName: "person.2.fill",
                                tint: .accentColor,
                                title: modeSummary,
                                showsChevron: false
                            )

                            VStack(spacing: 0) {
                                memberRow(
                                    id: TimetableMemberID.selfID,
                                    name: "我",
                                    subtitle: app.kind == .student ? "我的课表" : "我的个人课表",
                                    colorIndex: PeerPalette.selfColorIndex,
                                    isSelected: app.isParticipantSelected(TimetableMemberID.selfID)
                                )
                                .padding(.vertical, 8)

                                ForEach(app.peerTimetables) { peer in
                                    Divider().padding(.leading, 24)
                                    HStack(spacing: 12) {
                                        memberRow(
                                            id: peer.id,
                                            name: peer.nickname,
                                            subtitle: peerSubtitle(for: peer),
                                            colorIndex: peer.colorIndex,
                                            isSelected: app.isParticipantSelected(peer.id)
                                        )

                                        Menu {
                                            Button {
                                                onOpenManualManage(peer)
                                                dismiss()
                                            } label: {
                                                Label("管理课程", systemImage: "calendar.badge.plus")
                                            }
                                            Button {
                                                onOpenScanner(peer)
                                                dismiss()
                                            } label: {
                                                Label("扫码更新课表", systemImage: "qrcode.viewfinder")
                                            }
                                            Button {
                                                editingPeer = peer
                                            } label: {
                                                Label("备注与配色", systemImage: "paintpalette")
                                            }
                                            Button(role: .destructive) {
                                                pendingDeletePeer = peer
                                            } label: {
                                                Label("移除课表", systemImage: "trash")
                                            }
                                        } label: {
                                            Image(systemName: "ellipsis.circle")
                                                .font(.body)
                                                .foregroundStyle(.secondary)
                                                .padding(.leading, 2)
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    .padding(.vertical, 8)
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .xCard(cornerRadius: XRadius.card)

                        Text(app.peerTimetables.isEmpty
                             ? "当前学期（\(app.semesterName)）还没有好友课表。扫描好友的二维码即可加入，按学期自动归档。"
                             : "勾选 1 人看单人课表，勾选 2 人进入双人同屏对比，勾选 3 人及以上自动切换多人查空课。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)

                        if participants.count >= 3 {
                            Button {
                                onOpenCommonFree()
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    XIconBadge(
                                        systemName: "calendar.badge.checkmark",
                                        tint: Color(red: 0.12, green: 0.56, blue: 0.34),
                                        size: 34
                                    )
                                    Text("查看第 \(week) 周共同空课")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text("\(commonFreeCount) 个时段")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 20)
                                .padding(.vertical, 16)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .xCard(tint: .green, tintStrength: 0.08, cornerRadius: XRadius.card)
                            }
                            .buttonStyle(XCardPressStyle())
                        }

                        VStack(alignment: .leading, spacing: 12) {
                            XCardHeader(
                                systemName: "plus.circle.fill",
                                tint: .accentColor,
                                title: "添加与共享",
                                showsChevron: false
                            )

                            VStack(spacing: 0) {
                                Button {
                                    onOpenScanner(nil)
                                    dismiss()
                                } label: {
                                    peerActionRow("扫一扫 / 相册导入好友课表", icon: "qrcode.viewfinder", tint: .blue)
                                }
                                .buttonStyle(.plain)

                                Divider().padding(.leading, 44)

                                Button {
                                    onOpenManualCreate()
                                    dismiss()
                                } label: {
                                    peerActionRow("手动添加外校课表", icon: "person.badge.plus", tint: .indigo)
                                }
                                .buttonStyle(.plain)

                                Divider().padding(.leading, 44)

                                Button {
                                    onOpenShare()
                                    dismiss()
                                } label: {
                                    peerActionRow("展示我的课表二维码", icon: "qrcode", tint: .teal)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .xCard(cornerRadius: XRadius.card)

                        Text("外校同学也可下载 XATune 使用单课表功能，直接通过二维码导入课表。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                    }
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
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
            .confirmationDialog(
                "移除「\(pendingDeletePeer?.nickname ?? "")」的课表？",
                isPresented: Binding(
                    get: { pendingDeletePeer != nil },
                    set: { if !$0 { pendingDeletePeer = nil } }
                ),
                titleVisibility: .visible,
                presenting: pendingDeletePeer
            ) { peer in
                Button("确认移除", role: .destructive) {
                    app.deletePeerTimetable(id: peer.id)
                    pendingDeletePeer = nil
                }
                Button("取消", role: .cancel) {
                    pendingDeletePeer = nil
                }
            } message: { peer in
                Text(peer.isManualPeer
                     ? "移除后该成员手动录入的所有课程将被删除，且无法恢复。"
                     : "移除后可随时重新扫码导入。")
            }
        }
    }

    private func peerActionRow(_ title: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            XIconBadge(systemName: icon, tint: tint, size: 32)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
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
        var parts: [String] = []
        let peerSchool = peer.trimmedSchoolName
        if !peerSchool.isEmpty && peerSchool != app.shareSchoolName {
            parts.append(peerSchool)
        }
        parts.append(peer.contentSummaryLabel)
        if peer.effectiveWeekOffset != 0 {
            parts.append(PeerTimetable.weekOffsetLabel(peer.effectiveWeekOffset))
        }
        parts.append("\(Self.dateFormatter.string(from: peer.importedAt))导入")
        return parts.joined(separator: " · ")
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
    let activeSemesterID: String
    let activeSemesterName: String
    let hasMatchingLocalSemester: Bool
    let localWeekOneMonday: String?
    let replacingPeer: PeerTimetable?
    let onSaved: (PeerTimetable, Bool) -> Void

    @State private var nickname: String
    @State private var schoolName: String
    @State private var colorIndex: Int
    @State private var weekOffset: Int

    private let autoAlignedOffset: Int?

    init(
        payload: TimetableShareCodec.Payload,
        activeSemesterID: String,
        activeSemesterName: String,
        hasMatchingLocalSemester: Bool,
        localWeekOneMonday: String?,
        existingPeer: PeerTimetable?,
        replacingPeer: PeerTimetable? = nil,
        suggestedColorIndex: Int,
        onSaved: @escaping (PeerTimetable, Bool) -> Void
    ) {
        self.payload = payload
        self.activeSemesterID = activeSemesterID
        self.activeSemesterName = activeSemesterName
        self.hasMatchingLocalSemester = hasMatchingLocalSemester
        self.localWeekOneMonday = localWeekOneMonday
        self.replacingPeer = replacingPeer
        self.onSaved = onSaved

        let preferred = replacingPeer ?? existingPeer
        let autoOffset = PeerTimetable.alignedWeekOffset(
            localWeekOneMonday: localWeekOneMonday,
            peerWeekOneMonday: payload.weekOneMonday
        )
        self.autoAlignedOffset = autoOffset
        let initialOffset = min(max(autoOffset ?? preferred?.effectiveWeekOffset ?? 0, -6), 6)
        let initialSchool = payload.schoolName ?? preferred?.trimmedSchoolName ?? ""
        _nickname = State(initialValue: preferred?.nickname ?? payload.nickname)
        _schoolName = State(initialValue: initialSchool)
        _colorIndex = State(initialValue: preferred?.colorIndex ?? suggestedColorIndex)
        _weekOffset = State(initialValue: initialOffset)
    }

    private var isExternalSemester: Bool {
        !activeSemesterID.isEmpty && payload.semesterID != activeSemesterID && !hasMatchingLocalSemester
    }

    private var targetSemesterID: String {
        isExternalSemester ? activeSemesterID : payload.semesterID
    }

    private var targetSemesterName: String {
        isExternalSemester ? activeSemesterName : payload.semesterName
    }

    private var targetExistingPeer: PeerTimetable? {
        if let replacingPeer, replacingPeer.semesterID == targetSemesterID {
            return replacingPeer
        }
        return app.existingPeer(id: payload.memberID, semesterID: targetSemesterID)
    }

    private var isDifferentLocalSemester: Bool {
        !activeSemesterID.isEmpty && targetSemesterID != activeSemesterID
    }

    private var blockCount: Int {
        payload.occurrences.courseBlocks().count
    }

    var body: some View {
        let peerTint = PeerPalette.color(for: colorIndex)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let existing = targetExistingPeer {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.blue)
                            Text("将更新「\(existing.nickname)」当前学期的课表。")
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .xCard(tint: .blue, tintStrength: 0.09, cornerRadius: XRadius.callout)
                    }

                    if isExternalSemester {
                        HStack(spacing: 10) {
                            Image(systemName: "calendar.badge.plus")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.blue)
                            Text("已归入当前学期「\(activeSemesterName)」，可直接同屏对比或查空课。")
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .xCard(tint: .blue, tintStrength: 0.09, cornerRadius: XRadius.callout)
                    } else if isDifferentLocalSemester {
                        HStack(spacing: 10) {
                            Image(systemName: "calendar.badge.exclamationmark")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                            Text("该课表属于「\(payload.semesterName)」，保存后将按学期归档到对应学期。")
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                        .xCard(tint: .orange, tintStrength: 0.10, cornerRadius: XRadius.callout)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(systemName: "info.circle.fill", tint: peerTint, title: "课表信息", showsChevron: false)

                        VStack(spacing: 10) {
                            let trimmedSchool = schoolName.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmedSchool.isEmpty {
                                LabeledContent("学校", value: trimmedSchool)
                                Divider().opacity(0.65)
                            }
                            LabeledContent("学期", value: payload.semesterName)
                            if let monday = payload.weekOneMonday {
                                Divider().opacity(0.65)
                                LabeledContent("第 1 周周一", value: monday)
                            }
                            if let schedule = payload.periodSchedule,
                               let first = schedule.slots.first,
                               let last = schedule.slots.last {
                                Divider().opacity(0.65)
                                LabeledContent("作息时间", value: "\(schedule.periodCount) 节（\(first.start)–\(last.end)）")
                            }
                            Divider().opacity(0.65)
                            LabeledContent("内容", value: PeerTimetable.describeContent(mode: payload.mode, occurrences: payload.occurrences))
                            Divider().opacity(0.65)
                            LabeledContent("课时块", value: "\(blockCount) 项")
                        }
                        .font(.subheadline)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(cornerRadius: XRadius.card)

                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(systemName: "person.fill", tint: peerTint, title: "本地备注与配色", showsChevron: false)

                        TextField("昵称", text: $nickname)
                            .onChange(of: nickname) { _, newValue in
                                if newValue.count > 20 {
                                    nickname = String(newValue.prefix(20))
                                }
                            }
                            .padding(.vertical, 2)

                        if isExternalSemester || !schoolName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Divider().opacity(0.65)
                            TextField("学校名称（选填）", text: $schoolName)
                                .onChange(of: schoolName) { _, newValue in
                                    if newValue.count > 24 {
                                        schoolName = String(newValue.prefix(24))
                                    }
                                }
                                .padding(.vertical, 2)
                        }

                        Divider().opacity(0.65)
                        PeerColorPickerRow(colorIndex: $colorIndex)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(tint: peerTint, tintStrength: 0.06, cornerRadius: XRadius.card)

                    if isExternalSemester || payload.weekOneMonday != nil || weekOffset != 0 {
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

                            Group {
                                if let peerMonday = payload.weekOneMonday {
                                    if let localMonday = localWeekOneMonday, autoAlignedOffset != nil {
                                        Text("已根据双方第 1 周周一（本机 \(localMonday) / 对方 \(peerMonday)）自动对齐，如有差异可手动微调。")
                                    } else {
                                        Text("对方第 1 周周一为 \(peerMonday)，与本机差距较大或无法自动计算，请按实际开学差手动调整。")
                                    }
                                } else {
                                    Text("该二维码未包含第 1 周周一日期（旧版生成），若双方开学时间不同可在此手动调整。")
                                }
                            }
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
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
            .navigationTitle(targetExistingPeer == nil ? "导入好友课表" : "更新好友课表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(targetExistingPeer == nil ? "保存" : "更新") {
                        let cleanName = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanSchool = schoolName.trimmingCharacters(in: .whitespacesAndNewlines)
                        let clampedOffset = min(max(weekOffset, -6), 6)
                        let peer = PeerTimetable(
                            id: payload.memberID,
                            nickname: cleanName.isEmpty ? payload.nickname : cleanName,
                            semesterID: targetSemesterID,
                            semesterName: targetSemesterName,
                            mode: payload.mode,
                            colorIndex: colorIndex,
                            importedAt: Date(),
                            occurrences: payload.occurrences,
                            isManual: targetExistingPeer?.isManual,
                            schoolName: cleanSchool.isEmpty ? nil : cleanSchool,
                            weekOffset: clampedOffset == 0 ? nil : clampedOffset,
                            weekOneMonday: payload.weekOneMonday,
                            periodSchedule: payload.periodSchedule
                        )
                        app.savePeerTimetable(peer, replacingPeerID: targetExistingPeer?.id)
                        onSaved(peer, isDifferentLocalSemester)
                        dismiss()
                    }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}

/// 编辑已有好友的本地备注名、颜色、学校与周次对齐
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
        _weekOffset = State(initialValue: min(max(peer.effectiveWeekOffset, -6), 6))
    }

    var body: some View {
        let peerTint = PeerPalette.color(for: colorIndex)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(systemName: "person.fill", tint: peerTint, title: "备注与配色", showsChevron: false)

                        TextField("昵称", text: $nickname)
                            .onChange(of: nickname) { _, newValue in
                                if newValue.count > 20 {
                                    nickname = String(newValue.prefix(20))
                                }
                            }
                            .padding(.vertical, 2)

                        Divider().opacity(0.65)

                        TextField("学校名称（选填）", text: $schoolName)
                            .onChange(of: schoolName) { _, newValue in
                                if newValue.count > 24 {
                                    schoolName = String(newValue.prefix(24))
                                }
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

                        Group {
                            if let monday = peer.weekOneMonday {
                                Text("对方第 1 周周一：\(monday)。查看本机教学周时，将自动按此偏移展示对方的对应周次课程。")
                            } else {
                                Text("查看本机教学周时，将自动按此偏移展示对方的对应周次课程。")
                            }
                        }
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
                    Color(.systemGroupedBackground)
                        .ignoresSafeArea()
                    XAmbientTopGlow(color: peerTint, secondaryColor: peerTint.opacity(0.45), height: 180)
                        .opacity(0.85)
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
                            schoolName: schoolName,
                            weekOffset: weekOffset
                        )
                        dismiss()
                    }
                }
            }
        }
        .presentationDragIndicator(.visible)
    }
}

/// 双人同屏对比：点击某时段弹出双方课程详情
struct DualSlotDetailSheet: View {
    let selection: DualSlotSelection
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                XAmbientTopGlow(height: 160)
                    .opacity(0.75)

                ScrollView {
                    VStack(spacing: 14) {
                        summaryCard
                        participantCard(selection.first, blocks: selection.firstBlocks)
                        participantCard(selection.second, blocks: selection.secondBlocks)
                    }
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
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

    private var summaryCard: some View {
        HStack(spacing: 12) {
            summaryBadge(for: selection.first, isFree: selection.firstBlocks.isEmpty)
            Divider()
                .frame(height: 28)
            summaryBadge(for: selection.second, isFree: selection.secondBlocks.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .xCard(cornerRadius: XRadius.card)
    }

    private func summaryBadge(for participant: TimetableParticipant, isFree: Bool) -> some View {
        let color = PeerPalette.color(for: participant.colorIndex)
        let statusTint: Color = isFree ? Color(red: 0.12, green: 0.56, blue: 0.34) : color
        return HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 9, height: 9)
            Text(participant.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(isFree ? "空闲" : "有课")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(statusTint)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(statusTint.opacity(0.14), in: Capsule())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func participantCard(_ participant: TimetableParticipant, blocks: [CourseBlock]) -> some View {
        let tint = PeerPalette.color(for: participant.colorIndex)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(tint)
                    .frame(width: 9, height: 9)
                Text(participant.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(blocks.isEmpty ? "空闲" : "\(blocks.count) 门课")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(blocks.isEmpty ? Color(red: 0.12, green: 0.56, blue: 0.34) : .secondary)
            }

            if blocks.isEmpty {
                Label("此时段无课", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color(red: 0.12, green: 0.56, blue: 0.34))
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(blocks.enumerated()), id: \.element.id) { index, block in
                        if index > 0 { Divider() }
                        VStack(alignment: .leading, spacing: 5) {
                            Text(block.name)
                                .font(.headline)
                            Text("周\(block.weekdayLabel) \(block.periodText) · \(block.weeksText)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if !block.room.isEmpty || !block.teacher.isEmpty {
                                HStack(spacing: 14) {
                                    if !block.room.isEmpty {
                                        HStack(spacing: 4) {
                                            Image(systemName: "mappin.and.ellipse")
                                            Text(block.room)
                                        }
                                    }
                                    if !block.teacher.isEmpty {
                                        HStack(spacing: 4) {
                                            Image(systemName: "person")
                                            Text(block.teacher)
                                        }
                                    }
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(tint: blocks.isEmpty ? .green : tint, tintStrength: 0.06, cornerRadius: XRadius.card)
    }
}

/// 多人查空课：点击网格块弹出空闲与有课明细
struct GroupSlotDetailSheet: View {
    let run: GroupGridRun
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                XAmbientTopGlow(color: run.isAllFree ? .green : Color.accentColor, height: 160)
                    .opacity(0.75)

                ScrollView {
                    VStack(spacing: 14) {
                        groupSummaryCard

                        if !run.freeParticipants.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                XCardHeader(
                                    systemName: "checkmark.circle.fill",
                                    tint: Color(red: 0.12, green: 0.56, blue: 0.34),
                                    title: "此时空闲",
                                    trailing: "\(run.freeParticipants.count) 人",
                                    showsChevron: false
                                )

                                VStack(spacing: 10) {
                                    ForEach(Array(run.freeParticipants.enumerated()), id: \.element.id) { index, participant in
                                        if index > 0 { Divider() }
                                        HStack(spacing: 10) {
                                            Circle()
                                                .fill(PeerPalette.color(for: participant.colorIndex))
                                                .frame(width: 10, height: 10)
                                            Text(participant.name)
                                                .font(.subheadline.weight(.medium))
                                            Spacer()
                                            Text("空闲")
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(Color(red: 0.12, green: 0.56, blue: 0.34))
                                        }
                                    }
                                }
                            }
                            .padding(20)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .xCard(tint: .green, tintStrength: 0.06, cornerRadius: XRadius.card)
                        }

                        if !run.busyEntries.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                XCardHeader(
                                    systemName: "book.closed.fill",
                                    tint: .secondary,
                                    title: "此时有课",
                                    trailing: "\(run.busyEntries.count) 人",
                                    showsChevron: false
                                )

                                VStack(alignment: .leading, spacing: 12) {
                                    ForEach(Array(run.busyEntries.enumerated()), id: \.element.id) { index, entry in
                                        if index > 0 { Divider() }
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
                                    }
                                }
                            }
                            .padding(20)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .xCard(cornerRadius: XRadius.card)
                        }
                    }
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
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

    private var groupSummaryCard: some View {
        let freeCount = run.freeParticipants.count
        let busyCount = run.busyEntries.count
        let tint: Color = run.isAllFree ? .green : Color.accentColor

        return HStack(spacing: 12) {
            XIconBadge(
                systemName: run.isAllFree ? "checkmark.circle.fill" : "person.2.fill",
                tint: tint,
                size: 38
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(run.isAllFree ? "全员空闲" : "\(freeCount) 人空闲 · \(busyCount) 人有课")
                    .font(.headline)
                    .foregroundStyle(.primary)

                HStack(spacing: 5) {
                    ForEach(run.freeParticipants.prefix(5)) { participant in
                        Circle()
                            .fill(PeerPalette.color(for: participant.colorIndex))
                            .frame(width: 7, height: 7)
                    }
                    if !run.freeParticipants.isEmpty && !run.busyEntries.isEmpty {
                        Text("/")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    ForEach(run.busyEntries.prefix(5)) { entry in
                        Circle()
                            .fill(PeerPalette.color(for: entry.participant.colorIndex).opacity(0.45))
                            .frame(width: 7, height: 7)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(tint: run.isAllFree ? .green : nil, tintStrength: 0.08, cornerRadius: XRadius.card)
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
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(
                            systemName: "person.2.fill",
                            tint: .green,
                            title: "参与成员（\(participants.count) 人）",
                            showsChevron: false
                        )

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
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(tint: .green, tintStrength: 0.06, cornerRadius: XRadius.card)

                    if groupedByDay.isEmpty {
                        VStack(spacing: 12) {
                            XIconBadge(systemName: "calendar.badge.minus", tint: .green, size: 52)
                            Text("暂无全员共同空课")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text("第 \(week) 周内暂无所有成员同时无课的节次")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                        .padding(.horizontal, 20)
                        .xCard(cornerRadius: XRadius.card)
                    } else {
                        ForEach(groupedByDay, id: \.day) { group in
                            VStack(alignment: .leading, spacing: 12) {
                                XCardHeader(
                                    systemName: "calendar",
                                    tint: .green,
                                    title: "周\(group.items[0].weekdayLabel)",
                                    trailing: "\(group.items.count) 段",
                                    showsChevron: false
                                )

                                VStack(spacing: 0) {
                                    ForEach(Array(group.items.enumerated()), id: \.element.id) { index, slot in
                                        if index > 0 {
                                            Divider().opacity(0.65).padding(.vertical, 10)
                                        }
                                        HStack {
                                            Text(slot.periodText)
                                                .font(.body.weight(.medium))
                                                .foregroundStyle(.primary)
                                            Spacer()
                                            Text(timeSpan(for: slot))
                                                .font(.caption.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .xCard(cornerRadius: XRadius.card)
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
                    XAmbientTopGlow(color: .green, secondaryColor: .mint, height: 180)
                        .opacity(0.8)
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
        .presentationDragIndicator(.visible)
    }

    private func timeSpan(for slot: CommonFreeSlot) -> String {
        let range = PeriodSchedule.range(from: slot.startPeriod, to: slot.endPeriod)
        return range == "-" ? "" : range
    }
}
