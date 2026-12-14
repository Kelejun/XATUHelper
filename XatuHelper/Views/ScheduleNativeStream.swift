import SwiftUI
import UIKit

struct ScheduleWeekJumpRequest: Equatable {
    let id = UUID()
    let offset: Int
    let animated: Bool
}

struct ScheduleDayJumpRequest: Equatable {
    let id = UUID()
    let offset: Int
    let animated: Bool
}

// MARK: - 纯 UIKit 水平分页周历条

struct ScheduleWeekStripCollectionView: UIViewRepresentable {
    static let centerIndex = 300
    static let totalPages = 601

    let anchorMonday: Date
    let selectedDate: Date
    let today: Date
    let dataIndex: ScheduleDataIndex
    let dataVersion: Int
    let weekJumpRequest: ScheduleWeekJumpRequest?
    let calendar: Calendar
    let onSelectDay: (Date) -> Void
    let onSwipeToWeekOffset: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> PagingWeekCollectionView {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0

        let collectionView = PagingWeekCollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.isPagingEnabled = true
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.showsVerticalScrollIndicator = false
        collectionView.bounces = true
        collectionView.alwaysBounceHorizontal = true
        collectionView.dataSource = context.coordinator
        collectionView.delegate = context.coordinator
        collectionView.register(WeekStripPageCell.self, forCellWithReuseIdentifier: WeekStripPageCell.reuseID)
        collectionView.currentPageIndex = Self.centerIndex + context.coordinator.weekOffset(for: selectedDate)
        return collectionView
    }

    func updateUIView(_ uiView: PagingWeekCollectionView, context: Context) {
        let coordinator = context.coordinator
        let selectedChanged = !calendar.isDate(coordinator.lastSelectedDate, inSameDayAs: selectedDate)
        let todayChanged = !calendar.isDate(coordinator.lastToday, inSameDayAs: today)
        let dataChanged = coordinator.lastDataVersion != dataVersion

        coordinator.parent = self
        coordinator.lastSelectedDate = selectedDate
        coordinator.lastToday = today
        coordinator.lastDataVersion = dataVersion

        if let request = weekJumpRequest, request.id != coordinator.lastHandledJumpID {
            coordinator.lastHandledJumpID = request.id
            let targetIndex = max(0, min(Self.totalPages - 1, Self.centerIndex + request.offset))
            let distance = abs(targetIndex - uiView.currentPageIndex)
            uiView.currentPageIndex = targetIndex

            let width = uiView.bounds.width
            if width > 0 {
                let targetOffset = CGPoint(x: CGFloat(targetIndex) * width, y: 0)
                if abs(uiView.contentOffset.x - targetOffset.x) > 0.5 {
                    let shouldAnimate = request.animated && distance <= 6
                    if shouldAnimate {
                        coordinator.beginProgrammaticScroll()
                    }
                    uiView.setContentOffset(targetOffset, animated: shouldAnimate)
                }
            }
        }

        if selectedChanged || todayChanged || dataChanged {
            coordinator.reconfigureVisibleCells(in: uiView)
        }
    }

    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate {
        var parent: ScheduleWeekStripCollectionView
        var lastSelectedDate: Date
        var lastToday: Date
        var lastDataVersion: Int = -1
        var lastHandledJumpID: UUID?
        private var isProgrammaticScroll = false
        private var programmaticResetTask: Task<Void, Never>?

        private static let weekdayTitles = ["一", "二", "三", "四", "五", "六", "日"]

        init(parent: ScheduleWeekStripCollectionView) {
            self.parent = parent
            self.lastSelectedDate = parent.selectedDate
            self.lastToday = parent.today
        }

        func weekOffset(for date: Date) -> Int {
            let start = parent.calendar.startOfDay(for: date)
            let weekday = ScheduleAggregator.isoWeekday(of: start, in: parent.calendar)
            let monday = parent.calendar.date(byAdding: .day, value: -(weekday - 1), to: start) ?? start
            let days = parent.calendar.dateComponents([.day], from: parent.anchorMonday, to: monday).day ?? 0
            return Int(round(Double(days) / 7.0))
        }

        func beginProgrammaticScroll() {
            programmaticResetTask?.cancel()
            isProgrammaticScroll = true
            programmaticResetTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                self?.isProgrammaticScroll = false
            }
        }

        func reconfigureVisibleCells(in collectionView: UICollectionView) {
            for indexPath in collectionView.indexPathsForVisibleItems {
                if let cell = collectionView.cellForItem(at: indexPath) as? WeekStripPageCell {
                    configure(cell: cell, at: indexPath.item)
                }
            }
        }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            ScheduleWeekStripCollectionView.totalPages
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            guard let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: WeekStripPageCell.reuseID,
                for: indexPath
            ) as? WeekStripPageCell else {
                return UICollectionViewCell()
            }
            configure(cell: cell, at: indexPath.item)
            return cell
        }

        private func configure(cell: WeekStripPageCell, at itemIndex: Int) {
            let weekOffset = itemIndex - ScheduleWeekStripCollectionView.centerIndex
            let monday = parent.calendar.date(byAdding: .day, value: weekOffset * 7, to: parent.anchorMonday) ?? parent.anchorMonday

            var states: [WeekStripPageCell.DayState] = []
            states.reserveCapacity(7)
            for idx in 0..<7 {
                let day = parent.calendar.date(byAdding: .day, value: idx, to: monday) ?? monday
                let isSelected = parent.calendar.isDate(day, inSameDayAs: parent.selectedDate)
                let isToday = parent.calendar.isDate(day, inSameDayAs: parent.today)
                let hasDot = parent.dataIndex.hasActivity(on: day, calendar: parent.calendar)
                let dayNum = parent.calendar.component(.day, from: day)
                states.append(WeekStripPageCell.DayState(
                    date: day,
                    weekdayTitle: Self.weekdayTitles[idx],
                    dayNumber: "\(dayNum)",
                    isSelected: isSelected,
                    isToday: isToday,
                    hasDot: hasDot
                ))
            }

            cell.configure(states: states) { [weak self] tappedDay in
                self?.parent.onSelectDay(tappedDay)
            }
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            programmaticResetTask?.cancel()
            isProgrammaticScroll = false
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            let width = max(1, scrollView.bounds.width)
            let pageIndex = max(0, min(ScheduleWeekStripCollectionView.totalPages - 1, Int(round(scrollView.contentOffset.x / width))))
            if let collectionView = scrollView as? PagingWeekCollectionView {
                collectionView.currentPageIndex = pageIndex
            }
            if isProgrammaticScroll {
                isProgrammaticScroll = false
                return
            }
            let offset = pageIndex - ScheduleWeekStripCollectionView.centerIndex
            parent.onSwipeToWeekOffset(offset)
        }
    }
}

final class PagingWeekCollectionView: UICollectionView {
    var currentPageIndex: Int = ScheduleWeekStripCollectionView.centerIndex
    private var lastBoundsSize: CGSize = .zero

    override func layoutSubviews() {
        let size = bounds.size
        if size != lastBoundsSize && size.width > 0 && size.height > 0 {
            lastBoundsSize = size
            if let flow = collectionViewLayout as? UICollectionViewFlowLayout, flow.itemSize != size {
                flow.itemSize = size
                flow.invalidateLayout()
            }
            super.layoutSubviews()
            let targetX = CGFloat(currentPageIndex) * size.width
            if abs(contentOffset.x - targetX) > 0.5 && !isDragging && !isDecelerating {
                setContentOffset(CGPoint(x: targetX, y: 0), animated: false)
            }
            return
        }
        super.layoutSubviews()
    }
}

private final class WeekStripPageCell: UICollectionViewCell {
    static let reuseID = "WeekStripPageCell"

    struct DayState {
        let date: Date
        let weekdayTitle: String
        let dayNumber: String
        let isSelected: Bool
        let isToday: Bool
        let hasDot: Bool
    }

    private let stackView = UIStackView()
    private let dayButtons: [WeekDayButtonView]
    private var onSelectDay: ((Date) -> Void)?
    private var dates: [Date] = []

    override init(frame: CGRect) {
        self.dayButtons = (0..<7).map { _ in WeekDayButtonView() }
        super.init(frame: frame)

        stackView.axis = .horizontal
        stackView.distribution = .fillEqually
        stackView.alignment = .fill
        stackView.spacing = 4
        stackView.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(stackView)
        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            stackView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            stackView.topAnchor.constraint(equalTo: contentView.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])

        for (index, button) in dayButtons.enumerated() {
            button.tag = index
            button.addTarget(self, action: #selector(handleTap(_:)), for: .touchUpInside)
            stackView.addArrangedSubview(button)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(states: [DayState], onSelectDay: @escaping (Date) -> Void) {
        self.onSelectDay = onSelectDay
        self.dates = states.map(\.date)
        for (index, state) in states.prefix(7).enumerated() {
            dayButtons[index].configure(state: state)
        }
    }

    @objc private func handleTap(_ sender: WeekDayButtonView) {
        guard dates.indices.contains(sender.tag) else { return }
        onSelectDay?(dates[sender.tag])
    }
}

private final class WeekDayButtonView: UIControl {
    private let bgView = UIView()
    private let weekdayLabel = UILabel()
    private let dayLabel = UILabel()
    private let dotView = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)

        bgView.layer.cornerRadius = 12
        bgView.layer.cornerCurve = .continuous
        bgView.isUserInteractionEnabled = false
        bgView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bgView)

        weekdayLabel.font = .preferredFont(forTextStyle: .caption2)
        weekdayLabel.textAlignment = .center

        dayLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .regular)
        dayLabel.textAlignment = .center

        dotView.layer.cornerRadius = 2.5
        dotView.isUserInteractionEnabled = false
        dotView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            dotView.widthAnchor.constraint(equalToConstant: 5),
            dotView.heightAnchor.constraint(equalToConstant: 5)
        ])

        let stack = UIStackView(arrangedSubviews: [weekdayLabel, dayLabel, dotView])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 4
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            bgView.leadingAnchor.constraint(equalTo: leadingAnchor),
            bgView.trailingAnchor.constraint(equalTo: trailingAnchor),
            bgView.topAnchor.constraint(equalTo: topAnchor),
            bgView.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(state: WeekStripPageCell.DayState) {
        weekdayLabel.text = state.weekdayTitle
        dayLabel.text = state.dayNumber

        let tint: UIColor = tintColor
        let weight: UIFont.Weight = (state.isSelected || state.isToday) ? .semibold : .regular
        dayLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: weight)

        if state.isSelected {
            bgView.backgroundColor = tint
            weekdayLabel.textColor = UIColor.white.withAlphaComponent(0.9)
            dayLabel.textColor = .white
            dotView.backgroundColor = state.hasDot ? .white : .clear
        } else if state.isToday {
            bgView.backgroundColor = tint.withAlphaComponent(0.12)
            weekdayLabel.textColor = .secondaryLabel
            dayLabel.textColor = tint
            dotView.backgroundColor = state.hasDot ? tint : .clear
        } else {
            bgView.backgroundColor = .clear
            weekdayLabel.textColor = .secondaryLabel
            dayLabel.textColor = .label
            dotView.backgroundColor = state.hasDot ? tint : .clear
        }
    }
}

// MARK: - 原生 UITableView 双向无限多日时间线

private enum ScheduleDayStreamConstants {
    static let centerIndex = 2_000
    static let totalRows = 4_001
    static let cellReuseID = "ScheduleDayCell"
}

struct ScheduleDayStreamTableView<RowContent: View>: UIViewRepresentable {
    let anchorDate: Date
    let initialDayOffset: Int
    let today: Date
    let dataIndex: ScheduleDataIndex
    let dataVersion: Int
    let dayJumpRequest: ScheduleDayJumpRequest?
    let calendar: Calendar
    let canRefresh: Bool
    let onTopDayChanged: (Date) -> Void
    let onRefresh: () async -> Void
    @ViewBuilder let rowContent: (Date, ScheduleAggregator.DaySchedule) -> RowContent

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> DayStreamTableView {
        let tableView = DayStreamTableView(frame: .zero, style: .plain)
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.allowsSelection = false
        tableView.showsVerticalScrollIndicator = false
        tableView.sectionHeaderTopPadding = 0
        tableView.contentInset = UIEdgeInsets(top: 10, left: 0, bottom: 24, right: 0)
        tableView.estimatedRowHeight = 140
        tableView.rowHeight = UITableView.automaticDimension
        tableView.initialTargetRow = max(0, min(ScheduleDayStreamConstants.totalRows - 1, ScheduleDayStreamConstants.centerIndex + initialDayOffset))
        tableView.dataSource = context.coordinator
        tableView.delegate = context.coordinator
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: ScheduleDayStreamConstants.cellReuseID)
        context.coordinator.syncRefreshControl(on: tableView, enabled: canRefresh)
        return tableView
    }

    func updateUIView(_ uiView: DayStreamTableView, context: Context) {
        let coordinator = context.coordinator
        let oldDataVersion = coordinator.lastDataVersion
        let oldTodayStart = coordinator.lastTodayStart
        let oldMinuteBucket = coordinator.lastMinuteBucket
        let oldCanRefresh = coordinator.lastCanRefresh

        let newTodayStart = calendar.startOfDay(for: today)
        let newMinuteBucket = Int(today.timeIntervalSince1970 / 60)

        coordinator.parent = self
        coordinator.lastDataVersion = dataVersion
        coordinator.lastTodayStart = newTodayStart
        coordinator.lastMinuteBucket = newMinuteBucket
        coordinator.lastCanRefresh = canRefresh

        if oldCanRefresh != canRefresh {
            coordinator.syncRefreshControl(on: uiView, enabled: canRefresh)
        }

        if oldDataVersion != dataVersion || oldTodayStart != newTodayStart {
            coordinator.measuredHeights.removeAll(keepingCapacity: true)
            if uiView.didPerformInitialScroll {
                UIView.performWithoutAnimation {
                    uiView.reloadData()
                }
            }
        } else if oldMinuteBucket != newMinuteBucket {
            let todayOffset = coordinator.dayOffset(for: newTodayStart)
            let todayRow = ScheduleDayStreamConstants.centerIndex + todayOffset
            if (0..<ScheduleDayStreamConstants.totalRows).contains(todayRow) {
                let todayIndexPath = IndexPath(row: todayRow, section: 0)
                if uiView.indexPathsForVisibleRows?.contains(todayIndexPath) == true {
                    UIView.performWithoutAnimation {
                        uiView.reloadRows(at: [todayIndexPath], with: .none)
                    }
                }
            }
        }

        if let request = dayJumpRequest, request.id != coordinator.lastHandledJumpID {
            coordinator.lastHandledJumpID = request.id
            let targetRow = max(0, min(ScheduleDayStreamConstants.totalRows - 1, ScheduleDayStreamConstants.centerIndex + request.offset))
            let targetIndexPath = IndexPath(row: targetRow, section: 0)

            if !uiView.didPerformInitialScroll {
                uiView.initialTargetRow = targetRow
            } else {
                let currentRow = uiView.indexPathsForVisibleRows?.first?.row ?? targetRow
                let distance = abs(targetRow - currentRow)
                let shouldAnimate = request.animated && distance <= 30
                coordinator.lastReportedOffset = request.offset
                if shouldAnimate {
                    coordinator.beginProgrammaticScroll()
                    uiView.scrollToRow(at: targetIndexPath, at: .top, animated: true)
                } else {
                    coordinator.beginProgrammaticScroll(durationMs: 120)
                    uiView.scrollToRow(at: targetIndexPath, at: .top, animated: false)
                }
            }
        }
    }

    final class Coordinator: NSObject, UITableViewDataSource, UITableViewDelegate {
        var parent: ScheduleDayStreamTableView
        var lastDataVersion: Int
        var lastTodayStart: Date
        var lastMinuteBucket: Int
        var lastCanRefresh: Bool
        var lastHandledJumpID: UUID?
        var lastReportedOffset: Int
        var measuredHeights: [Int: CGFloat] = [:]

        private var isProgrammaticScroll = false
        private var programmaticResetTask: Task<Void, Never>?

        init(parent: ScheduleDayStreamTableView) {
            self.parent = parent
            self.lastDataVersion = parent.dataVersion
            self.lastTodayStart = parent.calendar.startOfDay(for: parent.today)
            self.lastMinuteBucket = Int(parent.today.timeIntervalSince1970 / 60)
            self.lastCanRefresh = parent.canRefresh
            self.lastReportedOffset = parent.initialDayOffset
        }

        func dayOffset(for date: Date) -> Int {
            parent.calendar.dateComponents(
                [.day],
                from: parent.anchorDate,
                to: parent.calendar.startOfDay(for: date)
            ).day ?? 0
        }

        func date(forDayOffset offset: Int) -> Date {
            parent.calendar.date(byAdding: .day, value: offset, to: parent.anchorDate) ?? parent.anchorDate
        }

        func syncRefreshControl(on tableView: UITableView, enabled: Bool) {
            if enabled {
                if tableView.refreshControl == nil {
                    let control = UIRefreshControl()
                    control.addTarget(self, action: #selector(handleRefresh(_:)), for: .valueChanged)
                    tableView.refreshControl = control
                }
            } else {
                tableView.refreshControl = nil
            }
        }

        @objc private func handleRefresh(_ sender: UIRefreshControl) {
            Task { @MainActor [weak self, weak sender] in
                await self?.parent.onRefresh()
                sender?.endRefreshing()
            }
        }

        func beginProgrammaticScroll(durationMs: Int = 450) {
            programmaticResetTask?.cancel()
            isProgrammaticScroll = true
            programmaticResetTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(durationMs))
                guard !Task.isCancelled else { return }
                self?.isProgrammaticScroll = false
            }
        }

        func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
            ScheduleDayStreamConstants.totalRows
        }

        func tableView(_ tableView: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
            let offset = indexPath.row - ScheduleDayStreamConstants.centerIndex
            if let cached = measuredHeights[offset] {
                return cached
            }
            let dayDate = date(forDayOffset: offset)
            return parent.dataIndex.estimatedRowHeight(for: dayDate, calendar: parent.calendar)
        }

        func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
            let cell = tableView.dequeueReusableCell(withIdentifier: ScheduleDayStreamConstants.cellReuseID, for: indexPath)
            cell.backgroundColor = .clear
            cell.contentView.backgroundColor = .clear
            cell.selectionStyle = .none

            let offset = indexPath.row - ScheduleDayStreamConstants.centerIndex
            let dayDate = date(forDayOffset: offset)
            let schedule = parent.dataIndex.daySchedule(for: dayDate, calendar: parent.calendar)

            cell.contentConfiguration = UIHostingConfiguration {
                parent.rowContent(dayDate, schedule)
            }
            .margins(.all, 0)
            .background(Color.clear)

            return cell
        }

        func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
            let offset = indexPath.row - ScheduleDayStreamConstants.centerIndex
            let height = cell.bounds.height
            if height > 0 {
                measuredHeights[offset] = height
            }
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            programmaticResetTask?.cancel()
            isProgrammaticScroll = false
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let tableView = scrollView as? DayStreamTableView,
                  tableView.didPerformInitialScroll,
                  !isProgrammaticScroll,
                  scrollView.isDragging || scrollView.isDecelerating else {
                return
            }

            let probeY = tableView.contentOffset.y + tableView.adjustedContentInset.top + 18
            let probePoint = CGPoint(x: 16, y: probeY)
            guard let topIndexPath = tableView.indexPathForRow(at: probePoint) ?? tableView.indexPathsForVisibleRows?.first else {
                return
            }

            let offset = topIndexPath.row - ScheduleDayStreamConstants.centerIndex
            guard offset != lastReportedOffset else { return }
            lastReportedOffset = offset
            parent.onTopDayChanged(date(forDayOffset: offset))
        }
    }
}

final class DayStreamTableView: UITableView {
    var initialTargetRow: Int = ScheduleDayStreamConstants.centerIndex
    var didPerformInitialScroll = false

    override func layoutSubviews() {
        super.layoutSubviews()
        if !didPerformInitialScroll && bounds.height > 0 && numberOfRows(inSection: 0) > initialTargetRow {
            didPerformInitialScroll = true
            scrollToRow(at: IndexPath(row: initialTargetRow, section: 0), at: .top, animated: false)
        }
    }
}
