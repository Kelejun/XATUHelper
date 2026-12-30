import SwiftUI
import UIKit

struct ScheduleWeekJumpRequest: Equatable {
    let id = UUID()
    let offset: Int
    let animated: Bool
}

struct ScheduleDayJumpRequest: Equatable {
    let id = UUID()
    let targetDate: Date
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
        collectionView.clipsToBounds = true
        collectionView.contentInsetAdjustmentBehavior = .never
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
    private let dayBadgeContainer = UIView()
    private let dayCircleView = UIView()
    private let weekdayLabel = UILabel()
    private let dayLabel = UILabel()
    private let dotView = UIView()
    private var lastState: WeekStripPageCell.DayState?

    private static let weekdayMetrics = UIFontMetrics(forTextStyle: .caption2)
    private static let dayMetrics = UIFontMetrics(forTextStyle: .callout)

    override init(frame: CGRect) {
        super.init(frame: frame)

        let baseWeekdayFont = UIFont.systemFont(ofSize: 11, weight: .medium)
        weekdayLabel.font = Self.weekdayMetrics.scaledFont(for: baseWeekdayFont)
        weekdayLabel.adjustsFontForContentSizeCategory = true
        weekdayLabel.textAlignment = .center

        dayBadgeContainer.isUserInteractionEnabled = false
        dayBadgeContainer.translatesAutoresizingMaskIntoConstraints = false

        dayCircleView.layer.cornerRadius = 17
        dayCircleView.layer.cornerCurve = .continuous
        dayCircleView.isUserInteractionEnabled = false
        dayCircleView.translatesAutoresizingMaskIntoConstraints = false
        dayBadgeContainer.addSubview(dayCircleView)

        dayLabel.font = Self.dayMetrics.scaledFont(for: .monospacedDigitSystemFont(ofSize: 15, weight: .regular))
        dayLabel.adjustsFontForContentSizeCategory = true
        dayLabel.textAlignment = .center
        dayLabel.translatesAutoresizingMaskIntoConstraints = false
        dayBadgeContainer.addSubview(dayLabel)

        dotView.layer.cornerRadius = 2.25
        dotView.isUserInteractionEnabled = false
        dotView.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            dayBadgeContainer.widthAnchor.constraint(equalToConstant: 34),
            dayBadgeContainer.heightAnchor.constraint(equalToConstant: 34),
            dayCircleView.leadingAnchor.constraint(equalTo: dayBadgeContainer.leadingAnchor),
            dayCircleView.trailingAnchor.constraint(equalTo: dayBadgeContainer.trailingAnchor),
            dayCircleView.topAnchor.constraint(equalTo: dayBadgeContainer.topAnchor),
            dayCircleView.bottomAnchor.constraint(equalTo: dayBadgeContainer.bottomAnchor),
            dayLabel.centerXAnchor.constraint(equalTo: dayBadgeContainer.centerXAnchor),
            dayLabel.centerYAnchor.constraint(equalTo: dayBadgeContainer.centerYAnchor),
            dotView.widthAnchor.constraint(equalToConstant: 4.5),
            dotView.heightAnchor.constraint(equalToConstant: 4.5)
        ])

        let stack = UIStackView(arrangedSubviews: [weekdayLabel, dayBadgeContainer, dotView])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 4
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])

        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        if let lastState {
            applyAppearance(for: lastState)
        }
    }

    func configure(state: WeekStripPageCell.DayState) {
        lastState = state
        weekdayLabel.text = state.weekdayTitle
        dayLabel.text = state.dayNumber
        applyAppearance(for: state)

        accessibilityLabel = "周\(state.weekdayTitle) \(state.dayNumber)日\(state.isToday ? "，今天" : "")\(state.hasDot ? "，有安排" : "")"
        accessibilityTraits = state.isSelected ? [.button, .selected] : [.button]
    }

    private func applyAppearance(for state: WeekStripPageCell.DayState) {
        let tint: UIColor = tintColor
        let weight: UIFont.Weight = (state.isSelected || state.isToday) ? .semibold : .regular
        dayLabel.font = Self.dayMetrics.scaledFont(for: .monospacedDigitSystemFont(ofSize: 15, weight: weight))

        if state.isSelected {
            let isDark = traitCollection.userInterfaceStyle == .dark
            dayCircleView.backgroundColor = tint
            dayCircleView.layer.shadowColor = tint.cgColor
            dayCircleView.layer.shadowOpacity = isDark ? 0 : 0.28
            dayCircleView.layer.shadowRadius = 5
            dayCircleView.layer.shadowOffset = CGSize(width: 0, height: 2)
            weekdayLabel.textColor = state.isToday ? tint : .secondaryLabel
            dayLabel.textColor = .white
            dotView.backgroundColor = state.hasDot ? tint : .clear
        } else if state.isToday {
            dayCircleView.backgroundColor = tint.withAlphaComponent(0.14)
            dayCircleView.layer.shadowOpacity = 0
            weekdayLabel.textColor = tint
            dayLabel.textColor = tint
            dotView.backgroundColor = state.hasDot ? tint : .clear
        } else {
            dayCircleView.backgroundColor = .clear
            dayCircleView.layer.shadowOpacity = 0
            weekdayLabel.textColor = .secondaryLabel
            dayLabel.textColor = state.hasDot ? .label : .secondaryLabel
            dotView.backgroundColor = state.hasDot ? tint.withAlphaComponent(0.65) : .clear
        }
    }
}

// MARK: - 原生 UITableView 仅显示有日程日的连续时间线

private enum ScheduleDayStreamConstants {
    static let cellReuseID = "ScheduleDayCell"
}

struct ScheduleDayStreamTableView<RowContent: View>: UIViewRepresentable {
    let selectedDate: Date
    let today: Date
    let dataIndex: ScheduleDataIndex
    let dataVersion: Int
    let dayJumpRequest: ScheduleDayJumpRequest?
    let bottomSafeInset: CGFloat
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
        tableView.clipsToBounds = true
        tableView.separatorStyle = .none
        tableView.allowsSelection = false
        tableView.showsVerticalScrollIndicator = false
        tableView.sectionHeaderTopPadding = 0
        tableView.externalBottomSafeInset = bottomSafeInset
        let initialBottom = max(0, bottomSafeInset) + 20
        tableView.contentInset = UIEdgeInsets(top: 8, left: 0, bottom: initialBottom, right: 0)
        tableView.verticalScrollIndicatorInsets = UIEdgeInsets(top: 8, left: 0, bottom: initialBottom, right: 0)
        tableView.estimatedRowHeight = 140
        tableView.rowHeight = UITableView.automaticDimension
        tableView.initialTargetRow = dataIndex.targetRowIndex(for: selectedDate, calendar: calendar) ?? 0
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

        uiView.externalBottomSafeInset = bottomSafeInset
        uiView.syncBottomContentInset()

        if oldCanRefresh != canRefresh {
            coordinator.syncRefreshControl(on: uiView, enabled: canRefresh)
        }

        let pendingJumpID = dayJumpRequest?.id
        let hasPendingJump = pendingJumpID != nil && pendingJumpID != coordinator.lastHandledJumpID

        if oldDataVersion != dataVersion || oldTodayStart != newTodayStart {
            let preservedDay: Date? = {
                guard uiView.didPerformInitialScroll, !hasPendingJump,
                      let topRow = uiView.indexPathsForVisibleRows?.first?.row,
                      coordinator.lastActiveDays.indices.contains(topRow) else {
                    return nil
                }
                return coordinator.lastActiveDays[topRow]
            }()

            coordinator.lastActiveDays = dataIndex.activeDays
            coordinator.measuredHeights.removeAll(keepingCapacity: true)

            UIView.performWithoutAnimation {
                uiView.reloadData()
            }

            if !uiView.didPerformInitialScroll {
                if let targetRow = dataIndex.targetRowIndex(for: selectedDate, calendar: calendar) {
                    uiView.initialTargetRow = targetRow
                    if uiView.bounds.height > 0 && uiView.numberOfRows(inSection: 0) > targetRow {
                        uiView.didPerformInitialScroll = true
                        coordinator.lastReportedDate = dataIndex.activeDays[targetRow]
                        uiView.scrollToRow(at: IndexPath(row: targetRow, section: 0), at: .top, animated: false)
                    }
                }
            } else if let preservedDay,
                      let restoredRow = dataIndex.targetRowIndex(for: preservedDay, calendar: calendar),
                      uiView.numberOfRows(inSection: 0) > restoredRow {
                coordinator.beginProgrammaticScroll(durationMs: 120)
                uiView.scrollToRow(at: IndexPath(row: restoredRow, section: 0), at: .top, animated: false)
            }
        } else if oldMinuteBucket != newMinuteBucket {
            if let todayRow = dataIndex.exactRowIndex(for: newTodayStart, calendar: calendar),
               todayRow < uiView.numberOfRows(inSection: 0) {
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
            guard let targetRow = dataIndex.targetRowIndex(for: request.targetDate, calendar: calendar) else {
                return
            }
            let targetIndexPath = IndexPath(row: targetRow, section: 0)

            if !uiView.didPerformInitialScroll {
                uiView.initialTargetRow = targetRow
                if uiView.bounds.height > 0 && uiView.numberOfRows(inSection: 0) > targetRow {
                    uiView.didPerformInitialScroll = true
                    coordinator.lastReportedDate = dataIndex.activeDays[targetRow]
                    uiView.scrollToRow(at: targetIndexPath, at: .top, animated: false)
                }
            } else {
                let currentRow = uiView.indexPathsForVisibleRows?.first?.row ?? targetRow
                let distance = abs(targetRow - currentRow)
                let shouldAnimate = request.animated && distance <= 30
                coordinator.lastReportedDate = dataIndex.activeDays[targetRow]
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
        var lastReportedDate: Date
        var lastActiveDays: [Date]
        var measuredHeights: [Date: CGFloat] = [:]

        private var isProgrammaticScroll = false
        private var programmaticResetTask: Task<Void, Never>?

        init(parent: ScheduleDayStreamTableView) {
            self.parent = parent
            self.lastDataVersion = parent.dataVersion
            self.lastTodayStart = parent.calendar.startOfDay(for: parent.today)
            self.lastMinuteBucket = Int(parent.today.timeIntervalSince1970 / 60)
            self.lastCanRefresh = parent.canRefresh
            self.lastReportedDate = parent.calendar.startOfDay(for: parent.selectedDate)
            self.lastActiveDays = parent.dataIndex.activeDays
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
            parent.dataIndex.activeDays.count
        }

        func tableView(_ tableView: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
            let activeDays = parent.dataIndex.activeDays
            guard activeDays.indices.contains(indexPath.row) else { return 140 }
            let dayDate = activeDays[indexPath.row]
            if let cached = measuredHeights[dayDate] {
                return cached
            }
            return parent.dataIndex.estimatedRowHeight(for: dayDate, calendar: parent.calendar)
        }

        func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
            let cell = tableView.dequeueReusableCell(withIdentifier: ScheduleDayStreamConstants.cellReuseID, for: indexPath)
            cell.backgroundColor = .clear
            cell.contentView.backgroundColor = .clear
            cell.selectionStyle = .none

            let activeDays = parent.dataIndex.activeDays
            guard activeDays.indices.contains(indexPath.row) else {
                cell.contentConfiguration = nil
                return cell
            }
            let dayDate = activeDays[indexPath.row]
            let schedule = parent.dataIndex.daySchedule(for: dayDate, calendar: parent.calendar)

            UIView.performWithoutAnimation {
                cell.contentConfiguration = UIHostingConfiguration {
                    parent.rowContent(dayDate, schedule)
                        .id(dayDate)
                }
                .margins(.all, 0)
                .background(Color.clear)
            }

            return cell
        }

        func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
            let activeDays = parent.dataIndex.activeDays
            guard activeDays.indices.contains(indexPath.row) else { return }
            let dayDate = activeDays[indexPath.row]
            let height = cell.bounds.height
            if height > 0 {
                measuredHeights[dayDate] = height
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

            let activeDays = parent.dataIndex.activeDays
            guard activeDays.indices.contains(topIndexPath.row) else { return }
            let visibleDay = activeDays[topIndexPath.row]
            guard visibleDay != lastReportedDate else { return }
            lastReportedDate = visibleDay
            parent.onTopDayChanged(visibleDay)
        }
    }
}

final class DayStreamTableView: UITableView {
    var initialTargetRow: Int = 0
    var didPerformInitialScroll = false
    var externalBottomSafeInset: CGFloat = 0

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        syncBottomContentInset()
    }

    func syncBottomContentInset() {
        let missingBottomInset = max(0, externalBottomSafeInset - safeAreaInsets.bottom)
        let desiredBottom = missingBottomInset + 20
        if abs(contentInset.bottom - desiredBottom) > 0.5 {
            contentInset.bottom = desiredBottom
            verticalScrollIndicatorInsets.bottom = desiredBottom
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        syncBottomContentInset()
        let rowCount = numberOfRows(inSection: 0)
        if !didPerformInitialScroll && bounds.height > 0 && rowCount > 0 && initialTargetRow < rowCount {
            didPerformInitialScroll = true
            scrollToRow(at: IndexPath(row: initialTargetRow, section: 0), at: .top, animated: false)
        }
    }
}
