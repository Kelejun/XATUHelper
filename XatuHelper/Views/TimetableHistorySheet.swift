import SwiftUI

struct TimetableHistorySheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var selectedEdit: TimetableEdit?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                XAmbientTopGlow(height: 160)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if app.timetableEdits.isEmpty {
                            VStack(spacing: 12) {
                                XIconBadge(systemName: "clock.arrow.circlepath", tint: .accentColor, size: 52)
                                VStack(spacing: 4) {
                                    Text("暂无课表修改")
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text("手动添加、调课或移除的记录会显示在这里")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 64)
                        } else {
                            let reversed = Array(app.timetableEdits.reversed())
                            VStack(alignment: .leading, spacing: 12) {
                                XCardHeader(
                                    systemName: "clock.arrow.circlepath",
                                    tint: .accentColor,
                                    title: "修改记录",
                                    trailing: "\(reversed.count) 条",
                                    showsChevron: false
                                )

                                VStack(spacing: 0) {
                                    ForEach(Array(reversed.enumerated()), id: \.element.id) { index, edit in
                                        if index > 0 { Divider().padding(.leading, 44) }
                                        Button {
                                            selectedEdit = edit
                                        } label: {
                                            HStack(spacing: 12) {
                                                let isPending = app.pendingTimetableEdits[edit.id] != nil
                                                XIconBadge(
                                                    systemName: isPending ? "exclamationmark.circle.fill" : "pencil",
                                                    tint: isPending ? .orange : .accentColor,
                                                    size: 32
                                                )
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(edit.title)
                                                        .font(.subheadline.weight(.medium))
                                                        .foregroundStyle(.primary)
                                                        .multilineTextAlignment(.leading)
                                                    if let weeks = app.pendingTimetableEdits[edit.id] {
                                                        Text("待确认 · 第 \(weeks.map(String.init).joined(separator: "、")) 周")
                                                            .font(.caption.weight(.medium))
                                                            .foregroundStyle(.orange)
                                                    }
                                                }
                                                Spacer(minLength: 4)
                                                Image(systemName: "chevron.right")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(.tertiary)
                                            }
                                            .padding(.vertical, 10)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .xCard(cornerRadius: XRadius.card)

                            if let edit = app.timetableEdits.last {
                                Button(role: .destructive) {
                                    do {
                                        try app.saveTimetableEdits(app.timetableEdits.filter { $0.id != edit.id })
                                    } catch {
                                        self.error = error.localizedDescription
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "arrow.uturn.backward")
                                        Text("撤销上一次修改")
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

                        if let error {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .padding(.horizontal, 4)
                        }
                    }
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("我的课表修改")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("关闭")
                }
            }
            .sheet(item: $selectedEdit) { edit in
                TimetableHistoryDetail(editID: edit.id)
            }
        }
    }
}

private struct TimetableHistoryDetail: View {
    let editID: UUID
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    @State private var confirmUndo = false
    @State private var confirmUndoBatch = false
    @State private var replacement: Replacement?

    private struct Replacement: Identifiable {
        var edit: TimetableEdit
        var conflicts: [TimetableConflict]
        var id: UUID { edit.id }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                XAmbientTopGlow(height: 160)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let edit = app.timetableEdits.first(where: { $0.id == editID }) {
                            VStack(alignment: .leading, spacing: 14) {
                                XCardHeader(
                                    systemName: "info.circle.fill",
                                    tint: .accentColor,
                                    title: "修改内容",
                                    showsChevron: false
                                )

                                Text(edit.title)
                                    .font(.headline)
                                    .foregroundStyle(.primary)

                                if let source = edit.source {
                                    let weeks = source.weeks.map { $0.resolve(monday: app.semesterStartMonday) }
                                    Divider()
                                    HStack {
                                        Text("影响周次")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text(weeks.map(String.init).joined(separator: "、"))
                                            .font(.subheadline.weight(.medium))
                                            .monospacedDigit()
                                    }
                                    if case .move(_, let destination) = edit.change, destination.effectiveWeekOffset != 0 {
                                        let targets = weeks.map { $0 + destination.effectiveWeekOffset }
                                        Divider()
                                        HStack {
                                            Text("调至周次")
                                                .font(.subheadline)
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            Text(targets.map(String.init).joined(separator: "、"))
                                                .font(.subheadline.weight(.medium))
                                                .monospacedDigit()
                                        }
                                    }
                                }
                                if let batchTitle = edit.batchTitle, !batchTitle.isEmpty {
                                    Divider()
                                    HStack {
                                        Text("来源批次")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                        Text(batchTitle)
                                            .font(.subheadline.weight(.medium))
                                    }
                                }
                            }
                            .padding(20)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .xCard(cornerRadius: XRadius.card)

                            if let source = edit.source, let weeks = app.pendingTimetableEdits[edit.id] {
                                pendingSections(edit: edit, source: source, weeks: weeks)
                            }

                            VStack(spacing: 8) {
                                Button(role: .destructive) {
                                    confirmUndo = true
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "arrow.uturn.backward")
                                        Text(edit.source?.courseKey.hasPrefix("local-") == false ? "恢复教务安排" : "撤销这项修改")
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.red)
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, 20)
                                    .padding(.vertical, 14)
                                    .xCard(tint: .red, tintStrength: 0.04, cornerRadius: XRadius.card)
                                }
                                .buttonStyle(XCardPressStyle())

                                if let batchID = edit.batchID {
                                    let batchCount = app.timetableEdits.filter { $0.batchID == batchID }.count
                                    if batchCount > 1 {
                                        Button(role: .destructive) {
                                            confirmUndoBatch = true
                                        } label: {
                                            HStack(spacing: 6) {
                                                Image(systemName: "trash")
                                                Text("撤销整批导入（\(batchCount) 条）")
                                            }
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.red)
                                            .frame(maxWidth: .infinity)
                                            .padding(.horizontal, 20)
                                            .padding(.vertical, 14)
                                            .xCard(tint: .red, tintStrength: 0.06, cornerRadius: XRadius.card)
                                        }
                                        .buttonStyle(XCardPressStyle())
                                    }
                                }

                                Text("后续针对同一次课程的修改可能也需要重新确认。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }

                        if let error {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .padding(.horizontal, 4)
                        }
                    }
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("修改详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("关闭")
                }
            }
            .confirmationDialog("撤销这项修改？", isPresented: $confirmUndo, titleVisibility: .visible) {
                Button("撤销修改", role: .destructive) {
                    save(app.timetableEdits.filter { $0.id != editID })
                }
            }
            .confirmationDialog("撤销整批导入？", isPresented: $confirmUndoBatch, titleVisibility: .visible) {
                Button("撤销整批", role: .destructive) {
                    if let batchID = app.timetableEdits.first(where: { $0.id == editID })?.batchID {
                        save(app.timetableEdits.filter { $0.batchID != batchID })
                    }
                }
            }
            .alert("重新应用后有课程冲突", isPresented: Binding(
                get: { replacement != nil },
                set: { if !$0 { replacement = nil } }
            ), presenting: replacement) { value in
                Button("仍然保存") {
                    save(app.timetableEdits.map { $0.id == editID ? value.edit : $0 }, dismissAfter: false)
                }
                Button("返回", role: .cancel) {}
            } message: { value in
                Text(value.conflicts.map { "\($0.course.name) · 第 \($0.weeks.map(String.init).joined(separator: "、")) 周" }
                    .joined(separator: "\n"))
            }
        }
    }

    @ViewBuilder
    private func pendingSections(edit: TimetableEdit, source: TimetableEdit.Source, weeks: [Int]) -> some View {
        let earlier = Array(app.timetableEdits.prefix { $0.id != edit.id })
        let blocks = app.editedTimetable(earlier).occurrences.courseBlocks()
        ForEach(weeks, id: \.self) { week in
            let candidates = blocks.filter {
                $0.courseKey == source.courseKey && $0.weeks.contains(week) && $0.span == source.ids.count
            }
            VStack(alignment: .leading, spacing: 12) {
                XCardHeader(
                    systemName: "exclamationmark.circle.fill",
                    tint: .orange,
                    title: "第 \(week) 周待确认",
                    showsChevron: false
                )

                if candidates.isEmpty {
                    Text("当前课表里没有可重新应用的安排。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(candidates.enumerated()), id: \.element.id) { index, block in
                            if index > 0 { Divider() }
                            Button {
                                reapply(edit: edit, source: source, week: week, block: block)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("应用到周\(block.weekdayLabel) \(block.periodText)")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                        if !block.room.isEmpty || !block.teacher.isEmpty {
                                            Text([block.room, block.teacher].filter { !$0.isEmpty }.joined(separator: " · "))
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Text("请选择这项修改要对应的最新课程安排。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .xCard(tint: .orange, tintStrength: 0.08, cornerRadius: XRadius.card)
        }
    }

    private func reapply(edit: TimetableEdit, source: TimetableEdit.Source, week: Int, block: CourseBlock) {
        guard let index = source.weeks.firstIndex(where: { $0.resolve(monday: app.semesterStartMonday) == week }) else { return }
        var updated = source
        updated.replacements[index] = block.occurrenceIDs
        let newEdit = edit.replacingSource(updated)
        let edits = app.timetableEdits.map { $0.id == edit.id ? newEdit : $0 }
        let result = app.editedTimetable(edits)
        guard result.pending[edit.id]?.contains(week) != true else {
            error = TimetableEditError.sourceChanged.localizedDescription
            return
        }
        let targetWeek: Int
        if case .move(_, let destination) = edit.change {
            targetWeek = week + destination.effectiveWeekOffset
        } else {
            targetWeek = week
        }
        let blocks = result.occurrences.courseBlocks().filter { $0.weeks.contains(targetWeek) }.map { block in
            var copy = block
            copy.weeks = [targetWeek]
            return copy
        }
        let added = blocks.filter { $0.id.hasPrefix(edit.prefix) }
        let others = blocks.filter {
            !$0.id.hasPrefix(edit.prefix) && TimetableDisplaySettings.shouldDisplay($0)
        }
        let conflicts = TimetableConflict.find(added: added, among: others, periodSchedule: app.periodSchedule)
        if conflicts.isEmpty {
            save(edits, dismissAfter: false)
        } else {
            replacement = Replacement(edit: newEdit, conflicts: conflicts)
        }
    }

    private func save(_ edits: [TimetableEdit], dismissAfter: Bool = true) {
        do {
            try app.saveTimetableEdits(edits)
            if dismissAfter { dismiss() }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
