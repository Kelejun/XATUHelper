import Charts
import SwiftUI
import UIKit

/// 电费页：没选过宿舍就引导去选，选过就直接显示余额。
struct ElectricityView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject var app: AppState
    @State private var editing = false
    @State private var showingCharge = false
    @State private var chargeURL: String?
    @State private var chargeTarget: String?
    @State private var preparingCharge = false
    @State private var selectedUsageDate: Date?

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            XAmbientTopGlow(
                color: .orange,
                secondaryColor: Color.orange.opacity(0.45),
                height: 220
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let dorm = app.dorm {
                        balanceCard

                        VStack(alignment: .leading, spacing: 14) {
                            XCardHeader(
                                systemName: "chart.xyaxis.line",
                                tint: .orange,
                                title: app.isAmountElectricity ? "近30天消费" : "近30天用量",
                                showsChevron: false
                            )

                            trendChart

                            Divider().opacity(0.65)

                            NavigationLink {
                                ElectricityHistoryView()
                            } label: {
                                HStack(spacing: 12) {
                                    XIconBadge(systemName: "clock.arrow.circlepath", tint: .orange, size: 30)
                                    Text("历史余额")
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 18)
                        .xCard(cornerRadius: XRadius.card)

                        Text("每天第一次查到余额时记一条，同一天刷新多次只留一条。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.top, -6)

                        VStack(alignment: .leading, spacing: 12) {
                            XCardHeader(
                                systemName: "building.2.fill",
                                tint: .orange,
                                title: "宿舍",
                                showsChevron: false
                            )

                            LabeledContent("房间", value: dorm.displayName)
                            if !dorm.areaName.isEmpty, dorm.areaName != dorm.buildName {
                                Divider().opacity(0.65)
                                LabeledContent("校区", value: dorm.areaName)
                            }
                            Divider().opacity(0.65)
                            Button { editing = true } label: {
                                HStack(spacing: 12) {
                                    XIconBadge(systemName: "arrow.left.arrow.right", tint: .orange, size: 30)
                                    Text("换一个宿舍")
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 18)
                        .xCard(cornerRadius: XRadius.card)

                        if let error = app.electricityError {
                            Label(error, systemImage: "exclamationmark.circle")
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 14)
                                .xCard(tint: .red, tintStrength: 0.06, cornerRadius: XRadius.card)
                        }
                    } else {
                        VStack(spacing: 12) {
                            XIconBadge(systemName: "building.2.fill", tint: .orange, size: 52)
                            Text("选择宿舍")
                                .font(.title3.weight(.semibold))
                            Text("选择楼栋和房间后，即可查看电费余额。")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                            Button("选择宿舍") { editing = true }
                                .buttonStyle(.borderedProminent)
                                .tint(.orange)
                                .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 28)
                        .xCard(cornerRadius: XRadius.card)
                    }
                }
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
        }
        .navigationTitle("电费")
        .navigationBarTitleDisplayMode(.large)
        .sheet(isPresented: $editing) {
            NavigationStack {
                DormPickerView()
            }
        }
        .sheet(isPresented: $showingCharge) {
            if let chargeURL {
                WebSheet(title: "充值", urlString: chargeURL, followUpURL: chargeTarget)
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await app.refreshElectricityIfNeeded()
        }
    }

    private var chargeButton: some View {
        Button {
            Task {
                preparingCharge = true
                if let page = await app.chargePage() {
                    chargeURL = page.url
                    chargeTarget = page.hash
                    showingCharge = true
                } else {
                    app.electricityError = "没拿到充值页地址，先换一个宿舍再试"
                }
                preparingCharge = false
            }
        } label: {
            HStack(spacing: 8) {
                if preparingCharge {
                    ProgressView().tint(.orange)
                } else {
                    Image(systemName: "yensign.circle.fill")
                }
                Text(preparingCharge ? "正在打开充值…" : "电费充值")
                    .fontWeight(.medium)
            }
            .font(.subheadline)
            .foregroundStyle(.orange)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.orange.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.borderless)
        .disabled(preparingCharge)
        .accessibilityLabel("充值")
    }

    private var refreshButton: some View {
        Button {
            Task { await app.refreshElectricity() }
        } label: {
            ZStack {
                Circle().fill(Color.orange.opacity(0.12))
                if app.electricityLoading {
                    ProgressView().tint(.orange)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.orange)
                }
            }
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.borderless)
        .disabled(app.electricityLoading)
        .accessibilityLabel("刷新电费")
    }

    private var balanceActions: some View {
        HStack(spacing: 10) {
            chargeButton
            refreshButton
        }
    }

    private var balanceCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 12) {
                Text(app.dorm?.displayName ?? "宿舍电费")
                    .font(.title2.bold())
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                XIconBadge(systemName: "bolt.fill", tint: .orange, size: 46)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(app.electricityBalanceLabel)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.orange)
                balanceValue
                    .accessibilityElement(children: .combine)
                if app.isLowBalance {
                    Label(app.dorm?.lowBalanceNotice ?? "电量偏低，请及时充值", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    lastChecked
                    Spacer(minLength: 0)
                    balanceActions
                }
                VStack(alignment: .leading, spacing: 12) {
                    lastChecked
                    balanceActions
                }
            }
        }
        .padding(20)
        .xCard(tint: .orange, tintStrength: 0.11, cornerRadius: XRadius.card)
    }

    @ViewBuilder
    private var lastChecked: some View {
        if let checked = app.electricityCheckedAt {
            VStack(alignment: .leading, spacing: 4) {
                Text("上次查询").font(.caption)
                Text(checked.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption.weight(.medium))
            }
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var trendChart: some View {
        let points = usagePoints
        let plotStart = points.first?.date ?? trendEnd
        let lastDay = points.last?.date ?? plotStart
        let plotEnd = Calendar.current.date(byAdding: .day, value: 1, to: lastDay) ?? lastDay
        let dayCount = Calendar.current.dateComponents([.day], from: plotStart, to: plotEnd).day ?? 1
        let axisStride = dayCount <= 7 ? 1 : (dayCount <= 14 ? 2 : 7)
        let selected = points.first { $0.date == selectedUsageDate }

        let unit = app.electricityUnit
        let isAmount = app.isAmountElectricity

        if points.isEmpty {
            VStack(spacing: 10) {
                XIconBadge(systemName: "chart.xyaxis.line", tint: .orange, size: 40)
                Text(isAmount ? "再攒几天就能看到每天花多少了" : "再攒几天就能看到每天用多少了")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Chart {
                    ForEach(points) { point in
                        if let usage = point.usage {
                            AreaMark(
                                x: .value("日期", point.date, unit: .day),
                                y: .value("用量", usage)
                            )
                            .interpolationMethod(.monotone)
                            .foregroundStyle(
                                .linearGradient(
                                    colors: [.orange.opacity(0.30), .orange.opacity(0.02)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )

                            LineMark(
                                x: .value("日期", point.date, unit: .day),
                                y: .value("用量", usage)
                            )
                            .interpolationMethod(.monotone)
                            .foregroundStyle(.orange)
                            .lineStyle(StrokeStyle(lineWidth: 2))

                            PointMark(
                                x: .value("日期", point.date, unit: .day),
                                y: .value("用量", usage)
                            )
                            .foregroundStyle(.orange)
                            .symbolSize(14)
                            .accessibilityLabel(point.date.formatted(.dateTime.month().day()))
                            .accessibilityValue(String(format: "%.2f %@", usage, unit) + (point.hasRecharge ? "，充值日估算" : ""))
                        }
                    }
                    if let selected {
                        RuleMark(x: .value("日期", selected.date, unit: .day))
                            .foregroundStyle(.orange.opacity(0.6))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .accessibilityHidden(true)
                        if let usage = selected.usage {
                            PointMark(x: .value("日期", selected.date, unit: .day),
                                      y: .value("用量", usage))
                                .foregroundStyle(.orange)
                                .symbolSize(65)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .chartXScale(domain: plotStart...plotEnd)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: axisStride)) {
                        AxisValueLabel(format: .dateTime.month().day())
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let amount = value.as(Double.self) {
                                Text(String(format: amount < 10 ? "%.1f %@" : "%.0f %@", amount, unit))
                            }
                        }
                    }
                }
                .frame(height: 180)
                .overlay(alignment: .topTrailing) {
                    if let selected {
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(selected.date.formatted(.dateTime.month().day()))
                                .foregroundStyle(.secondary)
                            Text(selected.usage.map { String(format: "%.2f %@", $0, unit) }
                                 ?? (isAmount ? "暂无消费估算" : "暂无用量估算"))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundStyle(.orange)
                            if selected.hasRecharge {
                                Text(selected.usage == nil ? "有电费充值" : (isAmount ? "充值日·平均消费估算" : "充值日·平均用量估算"))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.orange)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.orange.opacity(0.12), in: Capsule())
                            }
                        }
                        .font(.subheadline)
                        .padding(8)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityElement(children: .combine)
                        .allowsHitTesting(false)
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        ElectricityChartTouchOverlay { location in
                            guard let location, let plotFrame = proxy.plotFrame else {
                                selectedUsageDate = nil
                                return
                            }
                            let frame = geometry[plotFrame]
                            let x = min(max(location.x - frame.minX, 0), frame.width)
                            guard let date = proxy.value(atX: x, as: Date.self) else { return }
                            let day = Calendar.current.startOfDay(for: date)
                            selectedUsageDate = points.min {
                                abs($0.date.timeIntervalSince(day)) < abs($1.date.timeIntervalSince(day))
                            }?.date
                        }
                        .accessibilityHidden(true)
                    }
                }

                if let average = averageUsageText {
                    Text(average)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var trendEnd: Date { Calendar.current.startOfDay(for: Date()) }

    private var trendStart: Date {
        Calendar.current.date(byAdding: .day, value: -29, to: trendEnd) ?? trendEnd
    }

    private var usagePoints: [ElectricityUsagePoint] {
        ElectricityUsagePoint.make(history: app.electricityHistory, from: trendStart, through: trendEnd)
    }

    private var averageUsageText: String? {
        let values = usagePoints.compactMap(\.usage)
        guard !values.isEmpty else { return nil }
        let average = values.reduce(0, +) / Double(values.count)
        if app.isAmountElectricity {
            return String(format: "有记录的 %d 天，平均每天花 %.2f 元", values.count, average)
        }
        return String(format: "有记录的 %d 天，平均每天用 %.2f 度", values.count, average)
    }

    @ViewBuilder
    private var balanceValue: some View {
        if let balance = app.electricityBalance {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(balance)
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.orange)
                Text(app.electricityUnit)
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        } else if app.electricityLoading {
            Text("查询中…")
                .font(.title3)
                .foregroundStyle(.secondary)
        } else {
            Text("还没查到余额")
                .font(.title3)
                .foregroundStyle(.secondary)
        }
    }
}

private struct ElectricityChartTouchOverlay: UIViewRepresentable {
    let onInspect: (CGPoint?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onInspect: onInspect) }

    func makeUIView(context: Context) -> UIView {
        let view = TouchView()
        let horizontalPan = UIPanGestureRecognizer(target: context.coordinator,
                                                   action: #selector(Coordinator.pan(_:)))
        horizontalPan.delegate = context.coordinator
        horizontalPan.cancelsTouchesInView = false
        horizontalPan.delaysTouchesBegan = false
        horizontalPan.delaysTouchesEnded = false
        view.horizontalPan = horizontalPan
        view.addGestureRecognizer(horizontalPan)
        let press = UILongPressGestureRecognizer(target: context.coordinator,
                                                 action: #selector(Coordinator.inspect(_:)))
        press.minimumPressDuration = 0.3
        press.allowableMovement = 8
        press.cancelsTouchesInView = false
        press.delaysTouchesBegan = false
        press.delaysTouchesEnded = false
        press.delegate = context.coordinator
        view.addGestureRecognizer(press)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onInspect = onInspect
    }

    final class TouchView: UIView {
        var horizontalPan: UIPanGestureRecognizer?
        private weak var configuredNavigationController: UINavigationController?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, let horizontalPan else { return }
            var responder: UIResponder? = self
            while let current = responder {
                if let controller = current as? UIViewController,
                   let navigation = controller.navigationController ?? (controller as? UINavigationController) {
                    guard configuredNavigationController !== navigation else { return }
                    navigation.interactivePopGestureRecognizer?.require(toFail: horizontalPan)
                    if #available(iOS 26.0, *) {
                        navigation.interactiveContentPopGestureRecognizer?.require(toFail: horizontalPan)
                    }
                    configuredNavigationController = navigation
                    return
                }
                responder = current.next
            }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onInspect: (CGPoint?) -> Void
        private var initialLocation: CGPoint?

        init(onInspect: @escaping (CGPoint?) -> Void) { self.onInspect = onInspect }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }

        @objc func pan(_ gesture: UIPanGestureRecognizer) {}

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            otherGestureRecognizer.view === gestureRecognizer.view || otherGestureRecognizer.view is UIScrollView
        }

        @objc func inspect(_ gesture: UILongPressGestureRecognizer) {
            switch gesture.state {
            case .began:
                initialLocation = gesture.location(in: gesture.view)
                onInspect(initialLocation)
            case .changed:
                let location = gesture.location(in: gesture.view)
                if let initialLocation, abs(location.y - initialLocation.y) > 8 {
                    gesture.isEnabled = false
                    gesture.isEnabled = true
                    onInspect(nil)
                } else {
                    onInspect(location)
                }
            default:
                initialLocation = nil
                onInspect(nil)
            }
        }
    }
}

/// 选宿舍：直接按电费入口分组展示楼栋，点进去选房间
struct DormPickerView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @AppStorage("showDiagnostics") private var showDiagnostics = false

    @State private var sections: [DormBuildingSection] = []
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            XAmbientTopGlow(
                color: .orange,
                secondaryColor: Color.orange.opacity(0.4),
                height: 160
            )

            ScrollView {
                VStack(spacing: 14) {
                    if let error {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.red)
                            Button("重试") { Task { await loadSections() } }
                                .font(.subheadline.weight(.medium))
                            if showDiagnostics {
                                DiagnosticExportButton(filenamePrefix: "XATune-electricity-diagnostics") {
                                    [
                                        PayService.lastLogin ?? "(没有登录记录)",
                                        PayService.lastRaw ?? "(没有接口返回)",
                                        PayService.lastError ?? "(没有错误记录)"
                                    ].joined(separator: "\n\n")
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 18)
                        .xCard(tint: .red, tintStrength: 0.06, cornerRadius: XRadius.card)
                    }

                    if loading && sections.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            XCardHeader(systemName: "building.2.fill", tint: .orange, title: "楼栋", showsChevron: false)
                            ProgressView()
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 12)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 18)
                        .xCard(cornerRadius: XRadius.card)
                    } else {
                        ForEach(sections) { section in
                            VStack(alignment: .leading, spacing: 12) {
                                XCardHeader(
                                    systemName: "building.2.fill",
                                    tint: .orange,
                                    title: sectionTitle(for: section),
                                    showsChevron: false
                                )

                                VStack(spacing: 0) {
                                    ForEach(Array(section.buildings.enumerated()), id: \.element.id) { idx, option in
                                        if idx > 0 {
                                            Divider()
                                                .opacity(0.65)
                                                .padding(.vertical, 10)
                                        }
                                        NavigationLink {
                                            RoomPickerPage(project: section.project, area: section.area, build: option) { room in
                                                save(project: section.project, area: section.area, build: option, room: room)
                                            }
                                        } label: {
                                            HStack {
                                                Text(option.name)
                                                    .foregroundStyle(.primary)
                                                Spacer()
                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(.tertiary)
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 18)
                            .xCard(cornerRadius: XRadius.card)
                        }
                    }
                }
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
        }
        .navigationTitle("选择宿舍")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }
            }
        }
        .task { await loadSections() }
    }

    private func sectionTitle(for section: DormBuildingSection) -> String {
        guard sections.count > 1 else { return "楼栋" }
        let sameProjectCount = sections.filter { $0.project.id == section.project.id }.count
        if sameProjectCount > 1, !section.area.name.isEmpty {
            return "\(section.project.name) · \(section.area.name)"
        }
        return section.project.name
    }

    private func loadSections() async {
        loading = true
        error = nil
        do {
            sections = try await app.loadDormBuildingSections()
        } catch {
            self.error = (error as? AppError)?.errorDescription ?? error.localizedDescription
        }
        loading = false
    }

    private func save(project: PayProject, area: DormOption, build: DormOption, room: DormOption) {
        let selection = DormSelection(
            projectID: project.id,
            projectName: project.name,
            factoryCode: project.factoryCode,
            areaID: area.id,
            areaName: area.name,
            buildID: build.id,
            buildName: build.name,
            roomID: room.id,
            roomName: room.name
        )
        dismiss()
        Task { await app.saveDorm(selection) }
    }
}

/// 房间列表，选中就直接存
private struct RoomPickerPage: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss

    let project: PayProject
    let area: DormOption
    let build: DormOption
    let onPick: (DormOption) -> Void

    @State private var rooms: [DormOption] = []
    @State private var loading = false
    @State private var error: String?
    @State private var search = ""

    private var filtered: [DormOption] {
        let keyword = search.trimmingCharacters(in: .whitespaces)
        guard !keyword.isEmpty else { return rooms }
        return rooms.filter { $0.name.localizedCaseInsensitiveContains(keyword) }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            XAmbientTopGlow(
                color: .orange,
                secondaryColor: Color.orange.opacity(0.4),
                height: 160
            )

            ScrollView {
                LazyVStack(spacing: 14) {
                    if let error {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.red)
                            Button("重试") { Task { await load() } }
                                .font(.subheadline.weight(.medium))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 18)
                        .xCard(tint: .red, tintStrength: 0.06, cornerRadius: XRadius.card)
                    }

                    if loading && rooms.isEmpty {
                        ProgressView()
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 24)
                            .xCard(cornerRadius: XRadius.card)
                    } else if !filtered.isEmpty {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, option in
                                if idx > 0 {
                                    Divider()
                                        .opacity(0.65)
                                        .padding(.vertical, 10)
                                }
                                Button {
                                    onPick(option)
                                    dismiss()
                                } label: {
                                    HStack {
                                        Text(option.name)
                                            .foregroundStyle(.primary)
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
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
        .navigationTitle(build.name)
        .searchable(text: $search, prompt: "搜房间号")
        .task { await load() }
    }

    private func load() async {
        loading = true
        error = nil
        do {
            rooms = try await app.loadRooms(project: project, areaID: area.id, buildID: build.id)
        } catch {
            self.error = (error as? AppError)?.errorDescription ?? error.localizedDescription
        }
        loading = false
    }
}
