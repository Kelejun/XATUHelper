import SwiftUI

struct UniversalImportSheet: View {
    var onImported: (() -> Void)? = nil

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Route] = []
    @State private var searchText = ""
    @State private var lastImportedSchoolID: String? = Preferences.lastImportedSchoolID

    private static let cachedIndex: SchoolIndexDocument? = try? UniversalImportCatalog.loadBundledIndex()

    private enum Route: Hashable {
        case adapters(SchoolEntry)
        case customPortal
        case web(UniversalImportTarget)
        case preview(UniversalImportTarget, UniversalImportResult)
        case licenses
    }

    private var schools: [SchoolEntry] {
        Self.cachedIndex?.schools ?? []
    }

    private var filteredSchools: [SchoolEntry] {
        UniversalImportCatalog.searchSchools(schools, query: searchText)
    }

    private var groupedInitials: [(initial: String, items: [SchoolEntry])] {
        let grouped = Dictionary(grouping: schools, by: \.initial)
        return grouped.keys.sorted().map { key in
            (initial: key, items: grouped[key] ?? [])
        }
    }

    private var lastUsedSchool: SchoolEntry? {
        UniversalImportCatalog.resolveLastUsedSchool(
            in: schools,
            lastSchoolID: lastImportedSchoolID,
            fallbackSchoolName: app.standaloneSchoolName
        )
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let lastUsedSchool {
                    Section("上次使用") {
                        schoolRow(lastUsedSchool)
                    }
                }

                Section {
                    Button {
                        path.append(.customPortal)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "globe")
                                .font(.title3)
                                .foregroundStyle(.tint)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("未找到学校？按教务类型输入网址")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text("支持新旧正方、强智、金智、树维、联奕、URP、青果、超星")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                }

                if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ForEach(groupedInitials, id: \.initial) { group in
                        Section(group.initial) {
                            ForEach(group.items) { school in
                                schoolRow(school)
                            }
                        }
                    }
                } else if filteredSchools.isEmpty {
                    Section {
                        ContentUnavailableView {
                            Label("没有匹配的学校", systemImage: "magnifyingglass")
                        } description: {
                            Text("可以尝试学校简称、拼音首字母，或按教务系统类型手动输入网址。")
                        } actions: {
                            Button("按教务类型输入网址") {
                                path.append(.customPortal)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    Section("搜索结果（\(filteredSchools.count)）") {
                        ForEach(filteredSchools) { school in
                            schoolRow(school)
                        }
                    }
                }

                Section {
                    Button {
                        path.append(.licenses)
                    } label: {
                        HStack {
                            Text("高校入口索引致谢与开源许可")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("导入课表")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "搜索学校名、拼音或首字母"
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("关闭")
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .adapters(let school):
                    SchoolAdapterPickerView(school: school) { target in
                        path.append(.web(target))
                    }
                case .customPortal:
                    CustomPortalSetupView(genericTemplates: Self.cachedIndex?.genericTemplates ?? []) { target in
                        path.append(.web(target))
                    }
                case .web(let target):
                    UniversalImportWebStepView(target: target) { effectiveTarget, result in
                        path.append(.preview(effectiveTarget, result))
                    }
                case .preview(let target, let result):
                    UniversalImportPreviewView(target: target, result: result) {
                        onImported?()
                        dismiss()
                    }
                case .licenses:
                    OpenSourceLicensesView()
                }
            }
        }
    }

    @ViewBuilder
    private func schoolRow(_ school: SchoolEntry) -> some View {
        Button {
            rememberSchoolSelection(school.id)
            if school.adapters.count == 1, let adapter = school.adapters.first {
                path.append(.web(makeTarget(school: school, adapter: adapter)))
            } else {
                path.append(.adapters(school))
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(school.name)
                        .font(.body)
                        .foregroundStyle(.primary)
                    if school.adapters.count == 1, let adapter = school.adapters.first {
                        Text("\(adapter.engine.shortName) · 贡献者：\(adapter.maintainer)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(school.adapters.count) 个教务入口")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func rememberSchoolSelection(_ schoolID: String) {
        lastImportedSchoolID = schoolID
        Preferences.lastImportedSchoolID = schoolID
    }

    private func makeTarget(school: SchoolEntry, adapter: SchoolAdapterEntry) -> UniversalImportTarget {
        UniversalImportTarget(
            id: adapter.adapterId,
            schoolID: school.id,
            schoolName: school.name,
            displayTitle: school.name,
            adapterName: adapter.name,
            urlString: adapter.url,
            engine: adapter.engine,
            maintainer: adapter.maintainer,
            sourcePath: adapter.sourcePath
        )
    }
}

private struct SchoolAdapterPickerView: View {
    let school: SchoolEntry
    let onSelect: (UniversalImportTarget) -> Void

    var body: some View {
        List {
            Section("选择教务入口") {
                ForEach(school.adapters) { adapter in
                    Button {
                        onSelect(UniversalImportTarget(
                            id: adapter.adapterId,
                            schoolID: school.id,
                            schoolName: school.name,
                            displayTitle: school.name,
                            adapterName: adapter.name,
                            urlString: adapter.url,
                            engine: adapter.engine,
                            maintainer: adapter.maintainer,
                            sourcePath: adapter.sourcePath
                        ))
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(adapter.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text(adapter.category.displayName)
                                        .font(.caption2.weight(.medium))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                                        .foregroundStyle(.tint)
                                }
                                Text("\(adapter.engine.displayName) · 贡献者：\(adapter.maintainer)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if !adapter.description.isEmpty {
                                    Text(adapter.description)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(school.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CustomPortalSetupView: View {
    let genericTemplates: [GenericTemplateEntry]
    let onOpen: (UniversalImportTarget) -> Void

    @State private var selectedEngine: TimetableEngineID = .zfNew
    @State private var urlText = ""
    @State private var schoolNameText = ""
    @State private var validationError: String?

    private var matchingTemplate: GenericTemplateEntry? {
        genericTemplates.first(where: { $0.engine == selectedEngine })
    }

    var body: some View {
        Form {
            Section {
                Picker("教务系统类型", selection: $selectedEngine) {
                    ForEach(TimetableEngineID.allCases) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }
                if let tpl = matchingTemplate {
                    LabeledContent("通用规则参考", value: "贡献者：\(tpl.maintainer)")
                }
            } footer: {
                Text("如果不清楚本校教务类型，可打开网页后在右上角菜单中随时切换尝试。")
            }

            Section("教务网址") {
                TextField("教务系统网址（如 https://jw.example.edu.cn）", text: $urlText)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("学校名称（选填，用于显示）", text: $schoolNameText)
            }

            if let validationError {
                Section {
                    Text(validationError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button {
                    submit()
                } label: {
                    Text("打开网页登录")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 16))
                .controlSize(.large)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("自定义教务导入")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func submit() {
        guard let normalized = UniversalImportCatalog.normalizePortalURL(urlText) else {
            validationError = "请输入有效的 http 或 https 教务系统网址。"
            return
        }
        validationError = nil
        let cleanSchool = schoolNameText.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = cleanSchool.isEmpty ? (normalized.host ?? "教务导入") : cleanSchool
        onOpen(UniversalImportTarget(
            id: "custom-\(selectedEngine.rawValue)-\(normalized.absoluteString)",
            schoolName: cleanSchool.isEmpty ? nil : cleanSchool,
            displayTitle: title,
            adapterName: selectedEngine.displayName,
            urlString: normalized.absoluteString,
            engine: selectedEngine,
            maintainer: matchingTemplate?.maintainer,
            sourcePath: matchingTemplate?.sourcePath
        ))
    }
}

private struct UniversalImportWebStepView: View {
    let target: UniversalImportTarget
    let onExtracted: (UniversalImportTarget, UniversalImportResult) -> Void

    @StateObject private var controller = UniversalImportWebController()
    @State private var activeEngine: TimetableEngineID
    @State private var isExtracting = false
    @State private var statusMessage: String?
    @State private var statusIsError = false
    @State private var pendingTerms: [ImportedTermOption]?
    @State private var showURLEditor = false
    @State private var editedURLText = ""

    init(
        target: UniversalImportTarget,
        onExtracted: @escaping (UniversalImportTarget, UniversalImportResult) -> Void
    ) {
        self.target = target
        self.onExtracted = onExtracted
        _activeEngine = State(initialValue: target.engine)
    }

    private var headerTitle: String {
        if let host = controller.currentURL?.host, !host.isEmpty {
            return host
        }
        return target.displayTitle
    }

    var body: some View {
        Group {
            if let initialURL = UniversalImportCatalog.normalizePortalURL(target.urlString) {
                UniversalImportWebContainer(initialURL: initialURL, controller: controller)
            } else {
                ContentUnavailableView("教务网址无效", systemImage: "link.badge.plus")
            }
        }
        .navigationTitle(headerTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if controller.isLoading {
                    ProgressView()
                }
                Menu {
                    if controller.canGoBack {
                        Button {
                            controller.goBack()
                        } label: {
                            Label("后退", systemImage: "chevron.backward")
                        }
                    }
                    if controller.canGoForward {
                        Button {
                            controller.goForward()
                        } label: {
                            Label("前进", systemImage: "chevron.forward")
                        }
                    }
                    Button {
                        controller.reload()
                    } label: {
                        Label("刷新页面", systemImage: "arrow.clockwise")
                    }
                    Button {
                        controller.toggleDesktopUA()
                    } label: {
                        Label(
                            controller.prefersDesktopUA ? "切换手机版网页" : "切换电脑版网页",
                            systemImage: controller.prefersDesktopUA ? "iphone" : "laptopcomputer"
                        )
                    }
                    Button {
                        editedURLText = controller.currentURL?.absoluteString ?? target.urlString
                        showURLEditor = true
                    } label: {
                        Label("修改网址…", systemImage: "pencil")
                    }

                    Menu("教务类型：\(activeEngine.shortName)") {
                        ForEach(TimetableEngineID.allCases) { engine in
                            Toggle(engine.displayName, isOn: Binding(
                                get: { activeEngine == engine },
                                set: { on in
                                    if on { activeEngine = engine }
                                }
                            ))
                        }
                    }

                    Divider()

                    Section("适配来源") {
                        Text("引擎：\(activeEngine.displayName)")
                        if let maintainer = target.maintainer, !maintainer.isEmpty {
                            Text("贡献者：\(maintainer)")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("网页工具菜单")
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Divider()
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(activeEngine.displayName)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(currentHintText)
                            .font(.caption)
                            .foregroundStyle(statusIsError ? .red : .secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 8)
                    Button {
                        runExtraction(termId: nil)
                    } label: {
                        if isExtracting {
                            ProgressView()
                                .controlSize(.small)
                                .frame(minWidth: 96)
                        } else {
                            Text("导入当前课表")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isExtracting)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background(.ultraThinMaterial)
        }
        .alert("修改教务网址", isPresented: $showURLEditor) {
            TextField("https://...", text: $editedURLText)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("前往") {
                if let url = UniversalImportCatalog.normalizePortalURL(editedURLText) {
                    controller.load(url: url)
                }
            }
            Button("取消", role: .cancel) {}
        }
        .sheet(isPresented: Binding(
            get: { pendingTerms != nil },
            set: { if !$0 { pendingTerms = nil } }
        )) {
            if let terms = pendingTerms {
                UniversalTermPickerSheet(terms: terms) { selected in
                    pendingTerms = nil
                    runExtraction(termId: selected.id)
                }
            }
        }
        .onDisappear {
            controller.clearSessionData()
        }
    }

    private var currentHintText: String {
        if let statusMessage, !statusMessage.isEmpty {
            return statusMessage
        }
        if let loadError = controller.loadError, !loadError.isEmpty {
            return "页面加载异常：\(loadError)"
        }
        return "登录教务系统并打开个人课表页后点击导入"
    }

    private func runExtraction(termId: String?) {
        guard !isExtracting else { return }
        isExtracting = true
        statusMessage = "正在识别课表…"
        statusIsError = false

        Task {
            defer { isExtracting = false }
            do {
                let result = try await controller.extract(engine: activeEngine, termId: termId)
                switch result.status {
                case .ok:
                    let occurrences = result.toCourseOccurrences()
                    if occurrences.isEmpty {
                        statusMessage = "识别到空课表，请确认已切换到有排课的学期或列表页。"
                        statusIsError = true
                    } else {
                        statusMessage = nil
                        statusIsError = false
                        var effective = target
                        effective.engine = activeEngine
                        onExtracted(effective, result)
                    }
                case .needTerm:
                    if result.terms.isEmpty {
                        statusMessage = result.message.isEmpty ? "请选择学期后重试。" : result.message
                        statusIsError = true
                    } else {
                        statusMessage = "请选择要导入的学期"
                        statusIsError = false
                        pendingTerms = result.terms
                    }
                case .error:
                    statusMessage = result.message.isEmpty
                        ? "暂未识别到课表，请确认已在个人课表页或切换教务类型。"
                        : result.message
                    statusIsError = true
                }
            } catch {
                statusMessage = "解析失败：\(error.localizedDescription)"
                statusIsError = true
            }
        }
    }
}

private struct UniversalTermPickerSheet: View {
    let terms: [ImportedTermOption]
    let onSelect: (ImportedTermOption) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("选择要导入的学期") {
                    ForEach(terms) { term in
                        Button {
                            onSelect(term)
                        } label: {
                            HStack {
                                Text(term.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if term.isCurrent == true {
                                    Text("当前")
                                        .font(.caption)
                                        .foregroundStyle(.tint)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("选择学期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct UniversalImportPreviewView: View {
    let target: UniversalImportTarget
    let result: UniversalImportResult
    let onConfirmed: () -> Void

    @EnvironmentObject private var app: AppState
    @State private var semesterName: String
    @State private var importMode: StandaloneImportMode
    @State private var weekOneDate: Date
    @State private var applyDetectedSchedule: Bool

    private let occurrences: [CourseOccurrence]
    private let blocks: [CourseBlock]
    private let detectedSchedule: PeriodScheduleConfig?

    init(
        target: UniversalImportTarget,
        result: UniversalImportResult,
        onConfirmed: @escaping () -> Void
    ) {
        self.target = target
        self.result = result
        self.onConfirmed = onConfirmed

        let occurrences = result.toCourseOccurrences()
        self.occurrences = occurrences
        self.blocks = occurrences.courseBlocks()
        self.detectedSchedule = result.toPeriodScheduleConfig()

        let defaultMonday = result.parsedWeekOneMonday()
            ?? StandaloneWorkspace.mondayOfWeek(containing: Date())
        let defaultName = result.semesterName?.trimmingCharacters(in: .whitespacesAndNewlines)
        _semesterName = State(initialValue: (defaultName?.isEmpty == false ? defaultName! : StandaloneWorkspace.defaultSemesterName(for: defaultMonday)))
        _weekOneDate = State(initialValue: defaultMonday)
        _importMode = State(initialValue: .newSemester)
        _applyDetectedSchedule = State(initialValue: result.toPeriodScheduleConfig() != nil)
    }

    private var alignedMonday: Date {
        StandaloneWorkspace.mondayOfWeek(containing: weekOneDate)
    }

    private var maxPeriod: Int {
        occurrences.map(\.period).max() ?? 0
    }

    private var maxWeek: Int {
        occurrences.flatMap(\.weeks).max() ?? 0
    }

    var body: some View {
        Form {
            Section("识别结果") {
                if let school = target.schoolName, !school.isEmpty {
                    LabeledContent("学校", value: school)
                }
                LabeledContent("课程数", value: "\(blocks.count) 项（\(occurrences.count) 个节次）")
                LabeledContent("周次与节次", value: "第 1–\(max(1, maxWeek)) 周 · 最高第 \(max(1, maxPeriod)) 节")
            }

            Section("导入设置") {
                TextField("学期名称", text: $semesterName)
                Picker("导入方式", selection: $importMode) {
                    Text("新建本地学期").tag(StandaloneImportMode.newSemester)
                    Text("覆盖当前学期").tag(StandaloneImportMode.overwriteCurrent)
                }
                DatePicker("第 1 周周一", selection: $weekOneDate, displayedComponents: .date)
                Text("将对齐为周一：\(StandaloneSemester.formatDayKey(alignedMonday))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let detectedSchedule {
                    Toggle("应用识别到的作息（\(detectedSchedule.periodCount) 节）", isOn: $applyDetectedSchedule)
                }
            }

            Section("课程预览（\(blocks.count)）") {
                ForEach(blocks) { block in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(block.name)
                            .font(.body.weight(.medium))
                        Text("周\(block.weekdayLabel) \(block.periodText) · \(block.weeksText)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        let detail = [block.teacher, block.room].filter { !$0.isEmpty }.joined(separator: " · ")
                        if !detail.isEmpty {
                            Text(detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Section {
                Button {
                    if let schoolID = target.schoolID {
                        Preferences.lastImportedSchoolID = schoolID
                    }
                    app.applyStandaloneImport(
                        schoolName: target.schoolName,
                        semesterName: semesterName,
                        mode: importMode,
                        weekOneMonday: alignedMonday,
                        occurrences: occurrences,
                        periodSchedule: applyDetectedSchedule ? detectedSchedule : nil
                    )
                    onConfirmed()
                } label: {
                    Text("确认导入课表")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 16))
                .controlSize(.large)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }
        }
        .onAppear {
            if app.occurrences.isEmpty {
                importMode = .overwriteCurrent
            }
        }
        .navigationTitle("确认导入")
        .navigationBarTitleDisplayMode(.inline)
    }
}
