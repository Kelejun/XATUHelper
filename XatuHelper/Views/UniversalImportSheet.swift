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
        case aiImport
        case web(UniversalImportTarget)
        case preview(UniversalImportTarget, UniversalImportResult)
        case licenses
    }

    private func isSelfSchool(_ school: SchoolEntry) -> Bool {
        school.id.caseInsensitiveCompare("XATU") == .orderedSame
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

                    Button {
                        path.append(.aiImport)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "sparkles")
                                .font(.title3)
                                .foregroundStyle(.tint)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("AI 识图导入课表")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text("教务未适配时，截图课表交给任意 AI 后粘贴导入")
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
                            HStack(spacing: 10) {
                                Button("按教务类型输入网址") {
                                    path.append(.customPortal)
                                }
                                .buttonStyle(.borderedProminent)

                                Button("AI 识图导入") {
                                    path.append(.aiImport)
                                }
                                .buttonStyle(.bordered)
                            }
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
            .scrollContentBackground(.hidden)
            .background {
                ZStack {
                    Color(.systemGroupedBackground).ignoresSafeArea()
                    XAmbientTopGlow(color: .blue, secondaryColor: .cyan, height: 180)
                }
            }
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
                    CustomPortalSetupView(
                        genericTemplates: Self.cachedIndex?.genericTemplates ?? [],
                        onOpen: { target in
                            path.append(.web(target))
                        },
                        onOpenAIImport: {
                            path.append(.aiImport)
                        }
                    )
                case .aiImport:
                    AIImportSetupView { target, result in
                        path.append(.preview(target, result))
                    }
                case .web(let target):
                    UniversalImportWebStepView(target: target) { effectiveTarget, result in
                        path.append(.preview(effectiveTarget, result))
                    }
                case .preview(let target, let result):
                    UniversalImportPreviewView(
                        target: target,
                        result: result,
                        onTryAIImport: target.id == "ai-import" ? nil : {
                            path.append(.aiImport)
                        },
                        onConfirmed: {
                            onImported?()
                            dismiss()
                        }
                    )
                case .licenses:
                    OpenSourceLicensesView()
                }
            }
        }
    }

    @ViewBuilder
    private func schoolRow(_ school: SchoolEntry) -> some View {
        let selfSchool = isSelfSchool(school)
        Button {
            if selfSchool {
                dismiss()
                app.leaveStandaloneMode()
                return
            }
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
                    if selfSchool {
                        Text("本校账号 · 前往 App 登录页")
                            .font(.caption)
                            .foregroundStyle(.tint)
                    } else if school.adapters.count == 1, let adapter = school.adapters.first {
                        Text("\(adapter.summaryShortName) · 贡献者：\(adapter.maintainer)")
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
            hasDedicatedScript: adapter.hasDedicatedAdapter,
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
                            hasDedicatedScript: adapter.hasDedicatedAdapter,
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
                                Text("\(adapter.summaryDisplayName) · 贡献者：\(adapter.maintainer)")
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
        .scrollContentBackground(.hidden)
        .background {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                XAmbientTopGlow(color: .blue, secondaryColor: .cyan, height: 180)
            }
        }
        .navigationTitle(school.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CustomPortalSetupView: View {
    let genericTemplates: [GenericTemplateEntry]
    let onOpen: (UniversalImportTarget) -> Void
    let onOpenAIImport: () -> Void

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

            Section {
                Button {
                    onOpenAIImport()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles")
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("教务系统不兼容？改用 AI 识图导入")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Text("截图完整课表交给任意 AI，粘贴结果即可导入")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .scrollContentBackground(.hidden)
        .background {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                XAmbientTopGlow(color: .blue, secondaryColor: .indigo, height: 180)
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
    @State private var activeMode: UniversalImportMode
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
        _activeMode = State(initialValue: target.defaultMode)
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

                    Menu("解析方式：\(activeMode.shortName)") {
                        if target.hasDedicatedScript, let sourcePath = target.sourcePath, !sourcePath.isEmpty {
                            Toggle("本校专属适配（推荐）", isOn: Binding(
                                get: { activeMode == .dedicated(sourcePath: sourcePath) },
                                set: { on in
                                    if on { activeMode = .dedicated(sourcePath: sourcePath) }
                                }
                            ))
                            Divider()
                        }
                        ForEach(TimetableEngineID.allCases) { engine in
                            Toggle(engine.displayName, isOn: Binding(
                                get: { activeMode == .universal(engine) },
                                set: { on in
                                    if on { activeMode = .universal(engine) }
                                }
                            ))
                        }
                    }

                    Divider()

                    Section("适配来源") {
                        Text("方式：\(activeMode.displayName)")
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
                        Text(activeMode.displayName)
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
        .alert(
            controller.pendingAlert?.title ?? "提示",
            isPresented: Binding(
                get: { controller.pendingAlert != nil },
                set: { presented in
                    if !presented {
                        controller.resolvePendingAlert(false)
                    }
                }
            ),
            presenting: controller.pendingAlert
        ) { request in
            Button(request.confirmText) {
                controller.resolvePendingAlert(true)
            }
            Button("取消", role: .cancel) {
                controller.resolvePendingAlert(false)
            }
        } message: { request in
            Text(request.content)
        }
        .sheet(
            item: Binding(
                get: { controller.pendingSelection },
                set: { newValue in
                    if newValue == nil {
                        controller.resolvePendingSelection(nil)
                    }
                }
            )
        ) { request in
            BridgeSelectionSheet(request: request) { selectedIndex in
                controller.resolvePendingSelection(selectedIndex)
            }
        }
        .sheet(
            item: Binding(
                get: { controller.pendingPrompt },
                set: { newValue in
                    if newValue == nil {
                        controller.resolvePendingPrompt(nil)
                    }
                }
            )
        ) { request in
            BridgePromptSheet(
                request: request,
                validate: { text in
                    await controller.validatePromptInput(text, validatorFnName: request.validatorFnName)
                },
                onFinish: { result in
                    controller.resolvePendingPrompt(result)
                }
            )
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
        if isExtracting, let liveToast = controller.liveToastMessage, !liveToast.isEmpty {
            return liveToast
        }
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
                let result: UniversalImportResult
                switch activeMode {
                case .dedicated(let sourcePath):
                    result = try await controller.extractDedicated(sourcePath: sourcePath)
                case .universal(let engine):
                    result = try await controller.extract(engine: engine, termId: termId)
                }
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
                        if case .universal(let engine) = activeMode {
                            effective.engine = engine
                        }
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
                        ? "暂未识别到课表，请确认已在个人课表页或在右上角菜单切换解析方式。"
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

private struct BridgeSelectionSheet: View {
    let request: BridgeSelectionRequest
    let onFinish: (Int?) -> Void

    @State private var didResolve = false

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(request.items.enumerated()), id: \.offset) { index, item in
                    Button {
                        guard !didResolve else { return }
                        didResolve = true
                        onFinish(index)
                    } label: {
                        HStack {
                            Text(item)
                                .foregroundStyle(.primary)
                            Spacer()
                            if index == request.defaultIndex {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tint)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background {
                ZStack(alignment: .top) {
                    Color(.systemGroupedBackground).ignoresSafeArea()
                    XAmbientTopGlow(color: .blue, secondaryColor: .cyan, height: 180)
                        .opacity(0.8)
                }
            }
            .navigationTitle(request.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        guard !didResolve else { return }
                        didResolve = true
                        onFinish(nil)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct BridgePromptSheet: View {
    let request: BridgePromptRequest
    let validate: (String) async -> String?
    let onFinish: (String?) -> Void

    @State private var text: String
    @State private var errorMessage: String?
    @State private var isValidating = false
    @State private var didResolve = false

    init(
        request: BridgePromptRequest,
        validate: @escaping (String) async -> String?,
        onFinish: @escaping (String?) -> Void
    ) {
        self.request = request
        self.validate = validate
        self.onFinish = onFinish
        _text = State(initialValue: request.defaultText)
    }

    var body: some View {
        NavigationStack {
            Form {
                if !request.tip.isEmpty {
                    Section {
                        Text(request.tip)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    TextField("请输入内容", text: $text)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                if let errorMessage, !errorMessage.isEmpty {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background {
                ZStack(alignment: .top) {
                    Color(.systemGroupedBackground).ignoresSafeArea()
                    XAmbientTopGlow(color: .blue, secondaryColor: .cyan, height: 180)
                        .opacity(0.8)
                }
            }
            .navigationTitle(request.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        guard !didResolve else { return }
                        didResolve = true
                        onFinish(nil)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        submit()
                    }
                    .disabled(isValidating)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func submit() {
        guard !didResolve, !isValidating else { return }
        isValidating = true
        errorMessage = nil
        let candidate = text
        Task {
            let err = await validate(candidate)
            await MainActor.run {
                isValidating = false
                if let err, !err.isEmpty {
                    errorMessage = err
                } else if !didResolve {
                    didResolve = true
                    onFinish(candidate)
                }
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
            .scrollContentBackground(.hidden)
            .background {
                ZStack(alignment: .top) {
                    Color(.systemGroupedBackground).ignoresSafeArea()
                    XAmbientTopGlow(color: .blue, secondaryColor: .cyan, height: 180)
                        .opacity(0.8)
                }
            }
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

private struct AIImportSetupView: View {
    let onParsed: (UniversalImportTarget, UniversalImportResult) -> Void

    @State private var responseText = ""
    @State private var parseError: String?
    @State private var copiedPrompt = false
    @State private var showPromptPreview = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 14) {
                    XCardHeader(systemName: "list.number", tint: .indigo, title: "导入步骤", showsChevron: false)
                    aiStepRow(
                        number: "1",
                        title: "截图学期完整课表",
                        detail: "在教务系统截取整学期的完整课表（不要只截单周课表）；若页面带有校名、作息时间或开学日期，一并截入可自动识别。"
                    )
                    aiStepRow(
                        number: "2",
                        title: "将提示词与截图发给 AI",
                        detail: "复制下方专用提示词，连同课表截图发给任意支持识图的 AI（建议开启「深度思考」或「专家模式」提升识别准确率）。"
                    )
                    aiStepRow(
                        number: "3",
                        title: "粘贴 AI 回复并解析",
                        detail: "将 AI 返回的完整 JSON 内容粘贴到下方输入框，点击底部「解析并预览课表」即可核对并导入。"
                    )
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .xCard(tint: .indigo, tintStrength: 0.06, cornerRadius: XRadius.card)

                VStack(alignment: .leading, spacing: 12) {
                    XCardHeader(systemName: "sparkles", tint: .blue, title: "专用提示词", showsChevron: false)
                    Button {
                        UIPasteboard.general.string = AITimetableImport.prompt
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        copiedPrompt = true
                        Task {
                            try? await Task.sleep(for: .seconds(2))
                            copiedPrompt = false
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: copiedPrompt ? "checkmark.circle.fill" : "doc.on.doc")
                            Text(copiedPrompt ? "已复制提示词，去发给 AI 吧" : "一键复制 AI 提示词")
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(
                            RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous)
                                .fill(copiedPrompt ? Color.green : Color.accentColor)
                        )
                    }
                    .buttonStyle(XCardPressStyle())

                    Divider().opacity(0.6)

                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            showPromptPreview.toggle()
                        }
                    } label: {
                        HStack {
                            Text("查看提示词全文")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(showPromptPreview ? 90 : 0))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if showPromptPreview {
                        Text(AITimetableImport.prompt)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
                            .transition(.opacity)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .xCard(cornerRadius: XRadius.card)

                VStack(alignment: .leading, spacing: 12) {
                    XCardHeader(systemName: "curlybraces", tint: .teal, title: "粘贴 AI 返回结果", showsChevron: false)
                    ZStack(alignment: .topLeading) {
                        if responseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("在此粘贴 AI 返回的 JSON 内容…")
                                .font(.subheadline)
                                .foregroundStyle(.tertiary)
                                .padding(.top, 10)
                                .padding(.leading, 8)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: $responseText)
                            .font(.footnote.monospaced())
                            .frame(minHeight: 150)
                            .padding(4)
                            .scrollContentBackground(.hidden)
                            .onChange(of: responseText) { _, _ in
                                if parseError != nil { parseError = nil }
                            }
                    }
                    .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))

                    HStack(spacing: 12) {
                        Button {
                            if let text = UIPasteboard.general.string, !text.isEmpty {
                                responseText = text
                                parseError = nil
                            }
                        } label: {
                            Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                                .font(.subheadline.weight(.medium))
                        }
                        .buttonStyle(.borderless)

                        Spacer()

                        if !responseText.isEmpty {
                            Button(role: .destructive) {
                                responseText = ""
                                parseError = nil
                            } label: {
                                Text("清空")
                                    .font(.subheadline.weight(.medium))
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .xCard(cornerRadius: XRadius.card)

                if let parseError {
                    Label(parseError, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .xCard(tint: .red, tintStrength: 0.1, cornerRadius: XRadius.callout)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 20)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Button {
                parseAndContinue()
            } label: {
                Text("解析并预览课表")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(
                        Capsule()
                            .fill(responseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  ? Color.secondary.opacity(0.35)
                                  : Color.accentColor)
                    )
            }
            .buttonStyle(XCardPressStyle())
            .disabled(responseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                XAmbientTopGlow(color: .indigo, secondaryColor: .blue, height: 180)
            }
        }
        .navigationTitle("AI 识图导入")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func aiStepRow(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.accentColor, in: Circle())
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func parseAndContinue() {
        do {
            let parsed = try AITimetableImport.parse(responseText)
            parseError = nil
            let target = UniversalImportTarget(
                id: "ai-import",
                schoolID: nil,
                schoolName: parsed.schoolName,
                displayTitle: parsed.schoolName ?? "AI 识图导入",
                adapterName: "AI 识图导入",
                urlString: "",
                engine: nil,
                hasDedicatedScript: false,
                maintainer: nil,
                sourcePath: nil
            )
            onParsed(target, parsed.result)
        } catch {
            parseError = error.localizedDescription
        }
    }
}

private struct UniversalImportPreviewView: View {
    let target: UniversalImportTarget
    let result: UniversalImportResult
    let onTryAIImport: (() -> Void)?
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
        onTryAIImport: (() -> Void)? = nil,
        onConfirmed: @escaping () -> Void
    ) {
        self.target = target
        self.result = result
        self.onTryAIImport = onTryAIImport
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
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Divider()
                VStack(spacing: 8) {
                    if let onTryAIImport {
                        Button {
                            onTryAIImport()
                        } label: {
                            Label("识别不正确？试试 AI 导入", systemImage: "sparkles")
                                .font(.footnote.weight(.medium))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tint)
                    }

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
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: 16))
                    .controlSize(.large)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 10)
            }
            .background(.bar)
        }
        .onAppear {
            if app.occurrences.isEmpty {
                importMode = .overwriteCurrent
            }
        }
        .scrollContentBackground(.hidden)
        .background {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                XAmbientTopGlow(color: .blue, secondaryColor: .cyan, height: 180)
            }
        }
        .navigationTitle("确认导入")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 校内增量 AI 批量导入（叠加至当前课表，支持精确时间与公历日期）

struct SupplementAIImportSheet: View {
    var onSaved: (() -> Void)? = nil

    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var parsedDrafts: [SupplementDraftBox]? = nil

    var body: some View {
        NavigationStack {
            SupplementAIInputView(
                prompt: AITimetableImport.supplementPrompt(
                    semesterName: app.semesterName,
                    weekOneMonday: StandaloneSemester.formatDayKey(app.semesterStartMonday),
                    periodSchedule: app.periodSchedule
                ),
                referenceSchedule: app.periodSchedule,
                weekOneMonday: app.semesterStartMonday,
                onParsed: { drafts in
                    parsedDrafts = drafts.map { SupplementDraftBox(draft: $0) }
                }
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .navigationDestination(isPresented: Binding(
                get: { parsedDrafts != nil },
                set: { if !$0 { parsedDrafts = nil } }
            )) {
                if let items = parsedDrafts {
                    SupplementAIPreviewView(
                        items: items,
                        onSaved: {
                            dismiss()
                            onSaved?()
                        }
                    )
                }
            }
        }
    }
}

private struct SupplementAIInputView: View {
    let prompt: String
    let referenceSchedule: PeriodScheduleConfig
    let weekOneMonday: Date
    let onParsed: ([ImportedCourseDraft]) -> Void

    @State private var responseText = ""
    @State private var parseError: String?
    @State private var copiedPrompt = false
    @State private var showPromptPreview = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 14) {
                    XCardHeader(systemName: "list.number", tint: .indigo, title: "导入步骤", showsChevron: false)
                    stepRow(
                        number: "1",
                        title: "准备机构或补充课表",
                        detail: "截取培训班、机构、社团或补充实验课表图片（或整理成文字），包含具体日期、起止时间即可，无需手动对齐校内节次。"
                    )
                    stepRow(
                        number: "2",
                        title: "将提示词发给任意 AI",
                        detail: "复制下方专用提示词，连同课表图片或文字发给任意 AI，获取标准 JSON 回复。"
                    )
                    stepRow(
                        number: "3",
                        title: "粘贴并勾选叠加",
                        detail: "解析后可逐条勾选要加入的课程，并以独立批次叠加到当前课表，教务刷新不会丢失，也可整批撤销。"
                    )
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .xCard(tint: .indigo, tintStrength: 0.06, cornerRadius: XRadius.card)

                VStack(alignment: .leading, spacing: 12) {
                    XCardHeader(systemName: "sparkles", tint: .blue, title: "专用提示词", showsChevron: false)
                    Button {
                        UIPasteboard.general.string = prompt
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        copiedPrompt = true
                        Task {
                            try? await Task.sleep(for: .seconds(2))
                            copiedPrompt = false
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: copiedPrompt ? "checkmark.circle.fill" : "doc.on.doc")
                            Text(copiedPrompt ? "已复制提示词，去发给 AI 吧" : "一键复制 AI 提示词")
                                .fontWeight(.semibold)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(
                            RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous)
                                .fill(copiedPrompt ? Color.green : Color.accentColor)
                        )
                    }
                    .buttonStyle(XCardPressStyle())

                    Divider().opacity(0.6)

                    Button {
                        withAnimation(.snappy(duration: 0.22)) {
                            showPromptPreview.toggle()
                        }
                    } label: {
                        HStack {
                            Text("查看提示词全文")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(showPromptPreview ? 90 : 0))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if showPromptPreview {
                        Text(prompt)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
                            .transition(.opacity)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .xCard(cornerRadius: XRadius.card)

                VStack(alignment: .leading, spacing: 12) {
                    XCardHeader(systemName: "curlybraces", tint: .teal, title: "粘贴 AI 返回结果", showsChevron: false)
                    ZStack(alignment: .topLeading) {
                        if responseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("在此粘贴 AI 返回的 JSON 内容…")
                                .font(.subheadline)
                                .foregroundStyle(.tertiary)
                                .padding(.top, 10)
                                .padding(.leading, 8)
                                .allowsHitTesting(false)
                        }
                        TextEditor(text: $responseText)
                            .font(.footnote.monospaced())
                            .frame(minHeight: 150)
                            .padding(4)
                            .scrollContentBackground(.hidden)
                            .onChange(of: responseText) { _, _ in
                                if parseError != nil { parseError = nil }
                            }
                    }
                    .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))

                    HStack(spacing: 12) {
                        Button {
                            if let text = UIPasteboard.general.string, !text.isEmpty {
                                responseText = text
                                parseError = nil
                            }
                        } label: {
                            Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                                .font(.subheadline.weight(.medium))
                        }
                        .buttonStyle(.borderless)

                        Spacer()

                        if !responseText.isEmpty {
                            Button(role: .destructive) {
                                responseText = ""
                                parseError = nil
                            } label: {
                                Text("清空")
                                    .font(.subheadline.weight(.medium))
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .xCard(cornerRadius: XRadius.card)

                if let parseError {
                    Label(parseError, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .xCard(tint: .red, tintStrength: 0.1, cornerRadius: XRadius.callout)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 20)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Button {
                do {
                    let parsed = try AITimetableImport.parse(
                        responseText,
                        referenceSchedule: referenceSchedule,
                        weekOneMonday: weekOneMonday
                    )
                    parseError = nil
                    onParsed(parsed.result.courses)
                } catch {
                    parseError = error.localizedDescription
                }
            } label: {
                Text("解析并预览课程")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(
                        Capsule()
                            .fill(responseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                  ? Color.secondary.opacity(0.35)
                                  : Color.accentColor)
                    )
            }
            .buttonStyle(XCardPressStyle())
            .disabled(responseText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                XAmbientTopGlow(color: .indigo, secondaryColor: .blue, height: 180)
            }
        }
        .navigationTitle("AI 批量导入课程")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func stepRow(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.accentColor, in: Circle())
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct SupplementAIPreviewView: View {
    let items: [SupplementDraftBox]
    let onSaved: () -> Void

    @EnvironmentObject private var app: AppState
    @State private var selectedIDs: Set<UUID>
    @State private var saveError: String?
    @State private var batchID = UUID()

    private let dayLabels = ["一", "二", "三", "四", "五", "六", "日"]

    init(items: [SupplementDraftBox], onSaved: @escaping () -> Void) {
        self.items = items
        self.onSaved = onSaved
        _selectedIDs = State(initialValue: Set(items.map(\.id)))
    }

    private var selectedItems: [SupplementDraftBox] {
        items.filter { selectedIDs.contains($0.id) }
    }

    private func buildEdits(for sourceItems: [SupplementDraftBox]) -> [TimetableEdit] {
        sourceItems.compactMap { item -> TimetableEdit? in
            let draft = item.draft
            let range: ManualCourse.Range
            if let fixedDates = draft.fixedDates, !fixedDates.isEmpty {
                let parsedDates = fixedDates.compactMap(AITimetableImport.parseISODate)
                guard !parsedDates.isEmpty else { return nil }
                range = .dateList(parsedDates)
            } else {
                let sortedWeeks = Array(Set(draft.weeks.filter(TimetableDates.weeks.contains))).sorted()
                guard let first = sortedWeeks.first, let last = sortedWeeks.last else { return nil }
                if sortedWeeks.count == last - first + 1 {
                    range = .weeks(first, last)
                } else {
                    range = .weekList(sortedWeeks)
                }
            }
            let manualCourse = ManualCourse(
                name: draft.name,
                teacher: draft.teacher,
                room: draft.room,
                days: [draft.day],
                startPeriod: draft.startPeriod,
                endPeriod: draft.endPeriod,
                range: range,
                customStartTime: draft.customStartTime,
                customEndTime: draft.customEndTime
            )
            return TimetableEdit(
                id: item.editID,
                change: .add(manualCourse),
                batchID: batchID,
                batchTitle: "AI 批量导入（\(sourceItems.count) 条）"
            )
        }
    }

    private var currentConflicts: [TimetableConflict] {
        let newEdits = buildEdits(for: selectedItems)
        guard !newEdits.isEmpty else { return [] }
        let result = app.editedTimetable(app.timetableEdits + newEdits)
        let prefixes = newEdits.map(\.prefix)
        let blocks = result.occurrences.courseBlocks()
        let added = blocks.filter { block in prefixes.contains { block.id.hasPrefix($0) } }
        let others = blocks.filter { block in
            !prefixes.contains { block.id.hasPrefix($0) } && TimetableDisplaySettings.shouldDisplay(block)
        }
        return TimetableConflict.find(added: added, among: others, periodSchedule: app.periodSchedule)
    }

    var body: some View {
        let conflicts = currentConflicts
        Form {
            Section {
                HStack {
                    Text("已选 \(selectedItems.count) / \(items.count) 条")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Button(selectedIDs.count == items.count ? "全部取消" : "全选") {
                        if selectedIDs.count == items.count {
                            selectedIDs = []
                        } else {
                            selectedIDs = Set(items.map(\.id))
                        }
                    }
                    .font(.subheadline)
                    .buttonStyle(.borderless)
                }
            }

            if !conflicts.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("检测到 \(conflicts.count) 处时间重叠（仍可叠加导入）", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                        ForEach(conflicts.prefix(5)) { conflict in
                            Text("· \(conflict.course.name)（周\(conflict.course.weekdayLabel) \(conflict.course.displayTimeText) · 第 \(conflict.weeks.map(String.init).joined(separator: "、")) 周）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if conflicts.count > 5 {
                            Text("另有 \(conflicts.count - 5) 处重叠…")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("课程预览") {
                ForEach(items) { item in
                    let draft = item.draft
                    let isSelected = selectedIDs.contains(item.id)
                    let weekday = dayLabels[max(0, min(6, draft.day - 1))]
                    let hasCustom = draft.customStartTime != nil && draft.customEndTime != nil
                    let timeLabel = hasCustom
                        ? "\(draft.customStartTime!)-\(draft.customEndTime!)"
                        : (draft.startPeriod == draft.endPeriod ? "第 \(draft.startPeriod) 节" : "第 \(draft.startPeriod)-\(draft.endPeriod) 节")
                    let weekLabel: String = {
                        if let dates = draft.fixedDates, !dates.isEmpty {
                            return dates.count <= 3 ? dates.joined(separator: "、") : "\(dates.first!) 等 \(dates.count) 次"
                        }
                        return "第 \(draft.weeks.map(String.init).joined(separator: ",")) 周"
                    }()
                    let detail = [draft.room, draft.teacher].filter { !$0.isEmpty }.joined(separator: " · ")

                    Button {
                        if isSelected {
                            selectedIDs.remove(item.id)
                        } else {
                            selectedIDs.insert(item.id)
                        }
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(isSelected ? Color.accentColor : Color(.tertiaryLabel))
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(draft.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    if hasCustom {
                                        Text("自定义时间")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                                    }
                                }
                                Text("周\(weekday) \(timeLabel) · \(weekLabel)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                if !detail.isEmpty {
                                    Text(detail)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 4)
                        }
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if let saveError {
                Section {
                    Label(saveError, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Divider()
                Button {
                    saveSelected()
                } label: {
                    Text("添加到当前课表（已选 \(selectedItems.count) 条）")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 16))
                .controlSize(.large)
                .disabled(selectedItems.isEmpty || !app.canEditTimetable)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 10)
            }
            .background(.bar)
        }
        .background {
            ZStack {
                Color(.systemGroupedBackground).ignoresSafeArea()
                XAmbientTopGlow(color: .blue, secondaryColor: .indigo, height: 180)
            }
        }
        .navigationTitle("确认叠加课程")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func saveSelected() {
        let newEdits = buildEdits(for: selectedItems)
        guard !newEdits.isEmpty else { return }
        do {
            try app.saveTimetableEdits(app.timetableEdits + newEdits)
            onSaved()
        } catch {
            saveError = error.localizedDescription
        }
    }
}

private struct SupplementDraftBox: Identifiable {
    let id = UUID()
    let draft: ImportedCourseDraft
    let editID = UUID()
}
