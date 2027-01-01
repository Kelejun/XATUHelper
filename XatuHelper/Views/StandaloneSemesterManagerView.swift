import SwiftUI

struct StandaloneSemesterManagerSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            StandaloneSemesterManagerView()
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel("关闭")
                    }
                }
        }
    }
}

struct StandaloneSemesterManagerView: View {
    @EnvironmentObject private var app: AppState
    @State private var showingCreate = false
    @State private var editingSemester: StandaloneSemester?

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .blue, secondaryColor: .indigo, height: 160)

            List {
            Section {
                ForEach(app.standaloneSemesters) { semester in
                    let isSelected = semester.id == app.selectedSemesterID
                    HStack(spacing: 12) {
                        Button {
                            Task { await app.selectSemester(semester.id) }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(semester.name)
                                        .font(.body.weight(isSelected ? .semibold : .regular))
                                        .foregroundStyle(.primary)
                                    Text("第 1 周周一 \(StandaloneSemester.formatDayKey(semester.weekOneMonday)) · \(semester.occurrences.count) 条课程")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 4)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Button {
                            editingSemester = semester
                        } label: {
                            Image(systemName: "pencil")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .padding(6)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("编辑 \(semester.name)")
                    }
                    .deleteDisabled(app.standaloneSemesters.count <= 1)
                }
                .onDelete(perform: deleteSemesters)
            } header: {
                Text("本地学期")
            } footer: {
                Text("点击切换当前学期，向左轻滑可删除多余学期（至少保留一个）。")
            }

            Section {
                Button {
                    showingCreate = true
                } label: {
                    Label("新建学期", systemImage: "plus.circle")
                }
            }
        }
        .scrollContentBackground(.hidden)
        }
        .navigationTitle("学期管理")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingCreate) {
            StandaloneSemesterEditorSheet(editing: nil)
        }
        .sheet(item: $editingSemester) { semester in
            StandaloneSemesterEditorSheet(editing: semester)
        }
    }

    private func deleteSemesters(at offsets: IndexSet) {
        let targets = offsets.map { app.standaloneSemesters[$0].id }
        for id in targets {
            _ = app.deleteStandaloneSemester(id: id)
        }
    }
}

private struct StandaloneSemesterEditorSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    let editing: StandaloneSemester?

    @State private var name: String
    @State private var weekOneDate: Date

    init(editing: StandaloneSemester?) {
        self.editing = editing
        if let editing {
            _name = State(initialValue: editing.name)
            _weekOneDate = State(initialValue: editing.weekOneMonday)
        } else {
            let now = Date()
            _name = State(initialValue: StandaloneWorkspace.defaultSemesterName(for: now))
            _weekOneDate = State(initialValue: StandaloneWorkspace.mondayOfWeek(containing: now))
        }
    }

    private var alignedMonday: Date {
        StandaloneWorkspace.mondayOfWeek(containing: weekOneDate)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(
                            systemName: "calendar.badge.plus",
                            tint: .blue,
                            title: "学期信息",
                            showsChevron: false
                        )

                        TextField("学期名称（如 2026-2027学年 第1学期）", text: $name)
                            .onChange(of: name) { _, newValue in
                                if newValue.count > 40 { name = String(newValue.prefix(40)) }
                            }
                            .padding(.vertical, 2)

                        Divider().opacity(0.65)

                        DatePicker("第 1 周日期", selection: $weekOneDate, displayedComponents: .date)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(tint: .blue, tintStrength: 0.06, cornerRadius: XRadius.card)

                    Text("将自动对齐到所在周的周一（\(StandaloneSemester.formatDayKey(alignedMonday))）作为第 1 周起点。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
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
                    XAmbientTopGlow(color: .blue, secondaryColor: .indigo, height: 180)
                        .opacity(0.8)
                }
            }
            .navigationTitle(editing == nil ? "新建学期" : "编辑学期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if let editing {
                            app.updateStandaloneSemester(id: editing.id, name: name, weekOneMonday: alignedMonday)
                        } else {
                            app.addStandaloneSemester(name: name, weekOneMonday: alignedMonday)
                        }
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}
