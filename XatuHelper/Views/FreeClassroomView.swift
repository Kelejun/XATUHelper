import SwiftUI

struct FreeClassroomView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("freeClassroom.lastCampusID") private var lastCampusID = "4"

    private var accentTint: Color {
        colorScheme == .dark ? .mint : Color(red: 0.0, green: 0.58, blue: 0.53)
    }

    private var solidTint: Color {
        Color(red: 0.0, green: 0.58, blue: 0.53)
    }

    @State private var options: FreeClassroomOptions = .fallback
    @State private var selectedCampusID = "4"
    @State private var selectedDate = Date()
    @State private var queryMode: FreeClassroomQueryMode = .period
    @State private var startPeriod = 1
    @State private var endPeriod = 2
    @State private var startTimeDate = FreeClassroomView.makeTimeDate(hour: 8, minute: 20)
    @State private var endTimeDate = FreeClassroomView.makeTimeDate(hour: 10, minute: 0)
    @State private var showsCustomTimeEditor = false

    @State private var selectedBuilding = ""
    @State private var selectedType = ""
    @State private var minSeats = 0
    @State private var sortOrder: SortOrder = .nameAsc
    @State private var searchText = ""

    @State private var result: FreeClassroomSearchResult?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var hasLoadedOnce = false
    @State private var searchGeneration = 0

    private enum SortOrder: String, CaseIterable, Identifiable {
        case nameAsc
        case capacityDesc
        case capacityAsc

        var id: String { rawValue }

        var title: String {
            switch self {
            case .nameAsc: return "按名称排序"
            case .capacityDesc: return "容量从大到小"
            case .capacityAsc: return "容量从小到大"
            }
        }
    }

    private enum PeriodPreset: String, CaseIterable, Identifiable {
        case current
        case p12
        case p34
        case p56
        case p78
        case p910
        case p1112
        case allDay

        var id: String { rawValue }

        var title: String {
            switch self {
            case .current: return "当前"
            case .p12: return "1-2"
            case .p34: return "3-4"
            case .p56: return "5-6"
            case .p78: return "7-8"
            case .p910: return "9-10"
            case .p1112: return "11-12"
            case .allDay: return "全天"
            }
        }

        var range: (Int, Int)? {
            switch self {
            case .current: return nil
            case .p12: return (1, 2)
            case .p34: return (3, 4)
            case .p56: return (5, 6)
            case .p78: return (7, 8)
            case .p910: return (9, 10)
            case .p1112: return (11, 12)
            case .allDay: return (1, 12)
            }
        }
    }

    private var availableBuildings: [String] {
        let items = result?.items ?? []
        let names = Set(items.map(\.building).filter { !$0.isEmpty })
        return names.sorted { lhs, rhs in
            FreeClassroomScheduleHelper.buildingSortRank(lhs) < FreeClassroomScheduleHelper.buildingSortRank(rhs)
        }
    }

    private var availableTypes: [String] {
        let items = result?.items ?? []
        return Set(items.map(\.type).filter { !$0.isEmpty }).sorted()
    }

    private var filteredItems: [FreeClassroom] {
        let raw = result?.items ?? []
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)

        let filtered = raw.filter { item in
            if !selectedBuilding.isEmpty && item.building != selectedBuilding {
                return false
            }
            if !selectedType.isEmpty && item.type != selectedType {
                return false
            }
            if minSeats > 0 && item.capacity < minSeats {
                return false
            }
            if !query.isEmpty {
                return item.name.localizedCaseInsensitiveContains(query)
                    || item.building.localizedCaseInsensitiveContains(query)
                    || item.type.localizedCaseInsensitiveContains(query)
            }
            return true
        }

        return filtered.sorted { lhs, rhs in
            switch sortOrder {
            case .nameAsc:
                let rankL = FreeClassroomScheduleHelper.buildingSortRank(lhs.building)
                let rankR = FreeClassroomScheduleHelper.buildingSortRank(rhs.building)
                if rankL != rankR { return rankL < rankR }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .capacityDesc:
                if lhs.capacity != rhs.capacity { return lhs.capacity > rhs.capacity }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .capacityAsc:
                if lhs.capacity != rhs.capacity { return lhs.capacity < rhs.capacity }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        }
    }

    private var groupedByBuilding: [(building: String, items: [FreeClassroom])] {
        let grouped = Dictionary(grouping: filteredItems) {
            $0.building.isEmpty ? "其他" : $0.building
        }
        return grouped
            .map { (building: $0.key, items: $0.value) }
            .sorted { lhs, rhs in
                FreeClassroomScheduleHelper.buildingSortRank(lhs.building) < FreeClassroomScheduleHelper.buildingSortRank(rhs.building)
            }
    }

    private var hasLocalFilters: Bool {
        !selectedBuilding.isEmpty
            || !selectedType.isEmpty
            || minSeats > 0
            || !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var currentDefaultSelection: (date: Date, startPeriod: Int, endPeriod: Int) {
        FreeClassroomScheduleHelper.defaultSelection(at: Date(), schedule: app.periodSchedule)
    }

    private var activeTimeSummary: String {
        let dateText = Self.shortDateLabel(selectedDate)
        switch queryMode {
        case .period:
            let periodText = startPeriod == endPeriod ? "第\(startPeriod)节" : "第\(startPeriod)-\(endPeriod)节"
            let clock = PeriodSchedule.range(from: startPeriod, to: endPeriod)
            return clock.isEmpty ? "\(dateText) · \(periodText)" : "\(dateText) · \(periodText) (\(clock))"
        case .time:
            return "\(dateText) · \(Self.formatTime(startTimeDate))-\(Self.formatTime(endTimeDate))"
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .mint, secondaryColor: Color.mint.opacity(0.45), height: 220)

            VStack(spacing: 0) {
                controlHeader
                    .zIndex(1)
                resultList
            }
        }
        .navigationTitle("空教室")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(CourseNativeSearch(text: $searchText, prompt: "筛选教室名称、教学楼或设备配置"))
        .modifier(CourseSearchToolbarBehavior())
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Picker("排序方式", selection: $sortOrder) {
                        ForEach(SortOrder.allCases) { order in
                            Text(order.title).tag(order)
                        }
                    }

                    Menu("最少座位数") {
                        seatFilterButton("不限", seats: 0)
                        seatFilterButton("至少 30 座", seats: 30)
                        seatFilterButton("至少 60 座", seats: 60)
                        seatFilterButton("至少 100 座", seats: 100)
                        seatFilterButton("至少 150 座", seats: 150)
                    }

                    if !availableTypes.isEmpty {
                        Menu("教室类型") {
                            Button {
                                selectedType = ""
                            } label: {
                                HStack {
                                    Text("全部类型")
                                    if selectedType.isEmpty { Image(systemName: "checkmark") }
                                }
                            }
                            ForEach(availableTypes, id: \.self) { typeName in
                                Button {
                                    selectedType = typeName
                                } label: {
                                    HStack {
                                        Text(typeName)
                                        if selectedType == typeName { Image(systemName: "checkmark") }
                                    }
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: hasActiveMenuFilter ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
                .accessibilityLabel("排序与筛选")

                Button {
                    Task { await performSearch() }
                } label: {
                    if isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(isLoading)
                .accessibilityLabel("刷新")
            }
        }
        .task {
            guard !hasLoadedOnce else { return }
            hasLoadedOnce = true
            selectedCampusID = lastCampusID
            applyCurrentDefaultSelection(triggerSearch: false)
            // 先拉取筛选页（同时预热 jwgl2018 会话并刷新 JSESSIONID），再发起 POST 查询，避免 CAS 302 丢失 POST 参数返回 500。
            if let fetched = try? await app.fetchFreeClassroomOptions() {
                options = fetched
                if !selectedCampusID.isEmpty && !fetched.campuses.contains(where: { $0.id == selectedCampusID }) {
                    selectedCampusID = fetched.campuses.first?.id ?? ""
                    lastCampusID = selectedCampusID
                }
            }
            await performSearch()
        }
    }

    private var hasActiveMenuFilter: Bool {
        minSeats > 0 || !selectedType.isEmpty || sortOrder != .nameAsc
    }

    private func seatFilterButton(_ title: String, seats: Int) -> some View {
        Button {
            minSeats = seats
        } label: {
            HStack {
                Text(title)
                if minSeats == seats { Image(systemName: "checkmark") }
            }
        }
    }

    // MARK: - 顶部筛选控制区

    private var controlHeader: some View {
        VStack(spacing: 8) {
            campusAndDateRow
            periodStrip
            if showsCustomTimeEditor {
                customTimePanel
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
                    .clipped()
            }
            if !availableBuildings.isEmpty {
                buildingStrip
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 2)
    }

    private var campusAndDateRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options.campuses) { campus in
                    chipButton(campus.name, isSelected: selectedCampusID == campus.id) {
                        selectCampus(campus.id)
                    }
                }
                chipButton("全部校区", isSelected: selectedCampusID.isEmpty) {
                    selectCampus("")
                }

                Divider()
                    .frame(height: 18)

                quickDateButton("今天", offsetDays: 0)
                quickDateButton("明天", offsetDays: 1)

                DatePicker(
                    "",
                    selection: Binding(
                        get: { selectedDate },
                        set: { newDate in
                            selectedDate = newDate
                            Task { await performSearch() }
                        }
                    ),
                    displayedComponents: .date
                )
                .labelsHidden()
                .datePickerStyle(.compact)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .padding(.vertical, -8)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var periodStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chipButton(PeriodPreset.current.title, isSelected: isPresetSelected(.current)) {
                    selectPreset(.current)
                }

                chipButton(
                    showsCustomTimeEditor ? "收起自选" : (queryMode == .time ? "自选时间" : "自选节次"),
                    isSelected: showsCustomTimeEditor || queryMode == .time
                ) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showsCustomTimeEditor.toggle()
                    }
                }

                ForEach(PeriodPreset.allCases.filter { $0 != .current }) { preset in
                    chipButton(preset.title, isSelected: isPresetSelected(preset)) {
                        selectPreset(preset)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .padding(.vertical, -8)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var customTimePanel: some View {
        VStack(spacing: 12) {
            Picker(
                "查询方式",
                selection: Binding(
                    get: { queryMode },
                    set: { newMode in
                        guard newMode != queryMode else { return }
                        queryMode = newMode
                        Task { await performSearch() }
                    }
                )
            ) {
                ForEach(FreeClassroomQueryMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            if queryMode == .period {
                HStack(spacing: 8) {
                    Menu {
                        ForEach(1...12, id: \.self) { period in
                            Button {
                                startPeriod = period
                                if endPeriod < period { endPeriod = period }
                                Task { await performSearch() }
                            } label: {
                                HStack {
                                    Text("第\(period)节")
                                    if startPeriod == period { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    } label: {
                        periodMenuLabel("第\(startPeriod)节")
                    }

                    Text("至")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize()

                    Menu {
                        ForEach(startPeriod...12, id: \.self) { period in
                            Button {
                                endPeriod = period
                                Task { await performSearch() }
                            } label: {
                                HStack {
                                    Text("第\(period)节")
                                    if endPeriod == period { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    } label: {
                        periodMenuLabel("第\(endPeriod)节")
                    }

                    Spacer(minLength: 8)

                    Text(PeriodSchedule.range(from: startPeriod, to: endPeriod))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            } else {
                HStack(spacing: 10) {
                    DatePicker("开始", selection: $startTimeDate, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    Text("至")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    DatePicker("结束", selection: $endTimeDate, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    Spacer()
                    Button("查询") {
                        if endTimeDate <= startTimeDate {
                            endTimeDate = startTimeDate.addingTimeInterval(45 * 60)
                        }
                        Task { await performSearch() }
                    }
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .buttonStyle(.borderedProminent)
                    .tint(solidTint)
                    .controlSize(.small)
                }
            }
        }
        .padding(16)
        .xCard(tint: accentTint, tintStrength: 0.08, cornerRadius: XRadius.callout)
        .padding(.horizontal, 20)
    }

    private var buildingStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chipButton("全部楼栋", isSelected: selectedBuilding.isEmpty) {
                    selectedBuilding = ""
                }
                ForEach(availableBuildings, id: \.self) { building in
                    chipButton(building, isSelected: selectedBuilding == building) {
                        selectedBuilding = selectedBuilding == building ? "" : building
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .padding(.vertical, -8)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func periodMenuLabel(_ title: String) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .lineLimit(1)
            Image(systemName: "chevron.up.chevron.down")
                .font(.caption2.weight(.semibold))
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(accentTint)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(accentTint.opacity(0.12), in: RoundedRectangle(cornerRadius: XRadius.badge, style: .continuous))
        .fixedSize(horizontal: true, vertical: false)
    }

    private func chipButton(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        let glowColor = colorScheme == .dark ? accentTint : solidTint
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.easeInOut(duration: 0.15)) {
                action()
            }
        } label: {
            Text(title)
                .font(.subheadline.weight(isSelected ? .semibold : .regular))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    isSelected ? solidTint : Color(.secondarySystemGroupedBackground),
                    in: Capsule()
                )
                .overlay {
                    if !isSelected {
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                    }
                }
                .shadow(
                    color: isSelected ? glowColor.opacity(colorScheme == .dark ? 0.30 : 0.24) : .clear,
                    radius: 5,
                    x: 0,
                    y: 2
                )
                .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func quickDateButton(_ title: String, offsetDays: Int) -> some View {
        let calendar = FreeClassroomScheduleHelper.beijingCalendar
        let target = calendar.date(byAdding: .day, value: offsetDays, to: calendar.startOfDay(for: Date())) ?? Date()
        let isSelected = calendar.isDate(selectedDate, inSameDayAs: target)
        return chipButton(title, isSelected: isSelected) {
            selectedDate = target
            Task { await performSearch() }
        }
    }

    // MARK: - 列表结果区

    private var resultList: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if let errorMessage {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Button("重试") {
                            Task { await performSearch() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(16)
                    .xCard(tint: .orange, tintStrength: 0.14, cornerRadius: XRadius.callout)
                }

                if isLoading && result == nil {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在查询空教室…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
                    .padding(.horizontal, 20)
                    .xCard()
                } else if let result {
                    summaryBanner(result: result)

                    if filteredItems.isEmpty && !isLoading && errorMessage == nil {
                        emptyStateCard
                    } else if selectedBuilding.isEmpty {
                        ForEach(groupedByBuilding, id: \.building) { group in
                            buildingCard(title: group.building, items: group.items)
                        }
                    } else {
                        buildingCard(title: selectedBuilding, items: filteredItems)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            await performSearch()
        }
        .xTopScrollFade(height: 14)
    }

    private var emptyStateCard: some View {
        VStack(spacing: 12) {
            XIconBadge(systemName: "door.left.hand.closed", tint: accentTint, size: 52)
            Text(hasLocalFilters ? "没有符合筛选条件的空教室" : "当前时段暂无空闲教室")
                .font(.headline)
                .foregroundStyle(.primary)
            Text(hasLocalFilters ? "可以放宽楼栋、类型或座位数筛选。" : "试试切换其他节次、日期或校区。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if hasLocalFilters {
                Button("清除筛选") {
                    clearLocalFilters()
                }
                .buttonStyle(.borderedProminent)
                .tint(solidTint)
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 20)
        .xCard(tint: accentTint, tintStrength: 0.06)
    }

    private func summaryBanner(result: FreeClassroomSearchResult) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(filteredItems.count)")
                        .font(.title2.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(accentTint)
                    Text("间空闲教室")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }

                if result.totalCount > result.items.count {
                    Text("全量 \(result.totalCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Spacer(minLength: 8)

                Text(activeTimeSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 8) {
                if !selectedBuilding.isEmpty {
                    activeFilterPill(selectedBuilding) { selectedBuilding = "" }
                }
                if !selectedType.isEmpty {
                    activeFilterPill(selectedType) { selectedType = "" }
                }
                if minSeats > 0 {
                    activeFilterPill("≥ \(minSeats) 座") { minSeats = 0 }
                }
                if !hasLocalFilters {
                    Text("共涉及 \(groupedByBuilding.count) 栋楼 · 更新于 \(Self.formatTime(result.fetchedAt))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .xCard(tint: accentTint, tintStrength: 0.10)
    }

    private func buildingCard(title: String, items: [FreeClassroom]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            XCardHeader(
                systemName: "building.2.fill",
                tint: accentTint,
                title: title,
                trailing: "\(items.count) 间",
                showsChevron: false
            )

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, room in
                    roomRow(room, showBuilding: false)

                    if index < items.count - 1 {
                        Divider()
                    }
                }
            }
        }
        .padding(20)
        .xCard()
    }

    private func activeFilterPill(_ title: String, onClear: @escaping () -> Void) -> some View {
        Button(action: onClear) {
            HStack(spacing: 4) {
                Text(title)
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(accentTint.opacity(0.12), in: Capsule())
            .foregroundStyle(accentTint)
        }
        .buttonStyle(.plain)
    }

    private func roomRow(_ room: FreeClassroom, showBuilding: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(room.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)

                HStack(spacing: 6) {
                    if showBuilding && !room.building.isEmpty {
                        Text(room.building)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !room.type.isEmpty {
                        Text(room.type)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if selectedCampusID.isEmpty && !room.campus.isEmpty {
                        Text("· \(room.campus)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            Spacer(minLength: 8)

            if room.capacity > 0 {
                Text("\(room.capacity) 座")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(accentTint)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(accentTint.opacity(0.12), in: Capsule())
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.vertical, 10)
    }

    // MARK: - 交互与查询

    private func selectCampus(_ campusID: String) {
        selectedCampusID = campusID
        lastCampusID = campusID
        selectedBuilding = ""
        Task { await performSearch() }
    }

    private func isPresetSelected(_ preset: PeriodPreset) -> Bool {
        guard queryMode == .period else { return false }
        if preset == .current {
            let def = currentDefaultSelection
            return FreeClassroomScheduleHelper.beijingCalendar.isDate(selectedDate, inSameDayAs: def.date)
                && startPeriod == def.startPeriod
                && endPeriod == def.endPeriod
        }
        guard let range = preset.range else { return false }
        return startPeriod == range.0 && endPeriod == range.1
    }

    private func selectPreset(_ preset: PeriodPreset) {
        queryMode = .period
        if preset == .current {
            applyCurrentDefaultSelection(triggerSearch: true)
            return
        }
        guard let range = preset.range else { return }
        startPeriod = range.0
        endPeriod = range.1
        Task { await performSearch() }
    }

    private func applyCurrentDefaultSelection(triggerSearch: Bool) {
        let def = currentDefaultSelection
        selectedDate = def.date
        startPeriod = def.startPeriod
        endPeriod = def.endPeriod
        queryMode = .period
        if triggerSearch {
            Task { await performSearch() }
        }
    }

    private func clearLocalFilters() {
        selectedBuilding = ""
        selectedType = ""
        minSeats = 0
        searchText = ""
    }

    @MainActor
    private func performSearch() async {
        searchGeneration += 1
        let generation = searchGeneration
        isLoading = true
        errorMessage = nil

        let query = FreeClassroomQuery(
            date: selectedDate,
            mode: queryMode,
            startPeriod: startPeriod,
            endPeriod: endPeriod,
            startTime: Self.formatTime(startTimeDate),
            endTime: Self.formatTime(endTimeDate),
            campusID: selectedCampusID
        )

        do {
            let fetched = try await app.searchFreeClassrooms(query)
            guard generation == searchGeneration else { return }
            result = fetched
            if !selectedBuilding.isEmpty && !fetched.items.contains(where: { $0.building == selectedBuilding }) {
                selectedBuilding = ""
            }
            if !selectedType.isEmpty && !fetched.items.contains(where: { $0.type == selectedType }) {
                selectedType = ""
            }
        } catch {
            guard generation == searchGeneration else { return }
            if !(error is CancellationError) {
                errorMessage = error.localizedDescription
            }
        }

        if generation == searchGeneration {
            isLoading = false
        }
    }

    // MARK: - 日期时间格式

    private static func makeTimeDate(hour: Int, minute: Int) -> Date {
        let calendar = FreeClassroomScheduleHelper.beijingCalendar
        let base = calendar.startOfDay(for: Date())
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base) ?? base
    }

    private static func formatTime(_ date: Date) -> String {
        let components = FreeClassroomScheduleHelper.beijingCalendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
    }

    private static func shortDateLabel(_ date: Date) -> String {
        let calendar = FreeClassroomScheduleHelper.beijingCalendar
        let today = calendar.startOfDay(for: Date())
        if calendar.isDate(date, inSameDayAs: today) { return "今天" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
           calendar.isDate(date, inSameDayAs: tomorrow) {
            return "明天"
        }
        let components = calendar.dateComponents([.month, .day, .weekday], from: date)
        let weekdayNames = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let w = weekdayNames[min(max(components.weekday ?? 0, 0), 7)]
        return "\(components.month ?? 1)/\(components.day ?? 1) \(w)"
    }
}

#Preview {
    NavigationStack {
        FreeClassroomView()
            .environmentObject(AppState(isDemo: true))
    }
}
