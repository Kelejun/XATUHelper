import SwiftUI

/// 双人同屏对比周网格：
/// 与 WeekGrid 保持完全一致的时间轴与日期表头；
/// 仅一人有课时独占整列，双方时段有交叠时自动左右 50% 分栏。
struct DualWeekGrid: View {
    let first: TimetableParticipant
    let second: TimetableParticipant
    let unitCount: Int
    var periodSchedule: PeriodScheduleConfig = PeriodSchedule.current
    var monday: Date?
    var showWeekend: Bool = true
    let visibleHeight: CGFloat
    var onSelect: (DualSlotSelection) -> Void

    @Environment(\.campusNavigation) private var navigate
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .caption) private var minimumRowHeight: CGFloat = 52

    private var headerHeight: CGFloat { navigate == nil ? 40 : 56 }
    private let maxRowHeight: CGFloat = 84
    private let dayLabels = ["一", "二", "三", "四", "五", "六", "日"]

    private var dayCount: Int { showWeekend ? 7 : 5 }

    private var items: [DualGridItem] {
        MultiTimetablePlanner.dualLayoutItems(first: first, second: second, dayCount: dayCount)
    }

    private var periods: Int {
        let latest = items.map(\.endPeriod).max() ?? 0
        return max(latest, navigate == nil ? 4 : max(unitCount, 4))
    }

    var body: some View {
        GeometryReader { proxy in
            let axisWidth: CGFloat = proxy.size.width >= 600 ? 76 : 56
            let gridWidth = max(0, proxy.size.width - axisWidth)
            let dayWidth = gridWidth / CGFloat(dayCount)
            let available = max(visibleHeight - headerHeight, 0)
            let minimum = max(minimumRowHeight, navigate == nil ? 44 : 56)
            let fitted = available / CGFloat(periods)
            let rowHeight = max(minimum, navigate == nil ? min(maxRowHeight, fitted) : fitted)
            let courseHeight = CGFloat(periods) * rowHeight
            let bottomExtension = max(proxy.size.height - visibleHeight, 0)
            let gridHeight = bottomExtension > 0 ? max(courseHeight, available) + bottomExtension : courseHeight
            let drawnPeriods = Int(ceil(gridHeight / rowHeight))
            let labeledPeriods = min(drawnPeriods, max(periods, unitCount))

            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    TimetableHeaderCorner(monday: monday, isPadLayout: navigate != nil)
                        .frame(width: axisWidth, height: headerHeight)
                    MultiGridHeaderRow(
                        dayLabels: dayLabels,
                        dayCount: dayCount,
                        dayWidth: dayWidth,
                        headerHeight: headerHeight,
                        monday: monday,
                        isPadLayout: navigate != nil
                    )
                }
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Color(.separator).opacity(0.35))
                        .frame(height: 0.5)
                }

                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        MultiGridTimeAxis(width: axisWidth, rowHeight: rowHeight, height: gridHeight, count: labeledPeriods, periodSchedule: periodSchedule)
                        ZStack(alignment: .topLeading) {
                            MultiGridLines(
                                dayCount: dayCount,
                                dayWidth: dayWidth,
                                rowHeight: rowHeight,
                                height: gridHeight,
                                count: drawnPeriods,
                                monday: monday
                            )
                            dualBlockLayer(dayWidth: dayWidth, rowHeight: rowHeight)
                        }
                        .frame(width: gridWidth, height: gridHeight, alignment: .topLeading)
                        .clipped()
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private func dualBlockLayer(dayWidth: CGFloat, rowHeight: CGFloat) -> some View {
        ForEach(items) { item in
            let horizontalInset: CGFloat = 1.5
            let innerGap: CGFloat = 1.5
            let totalWidth = max(4, dayWidth - horizontalInset * 2)
            let width = item.columnCount == 2 ? max(4, (totalWidth - innerGap) / 2) : totalWidth
            let xOffset = CGFloat(item.day - 1) * dayWidth + horizontalInset
                + (item.columnCount == 2 && item.columnIndex == 1 ? width + innerGap : 0)
            let yOffset = CGFloat(item.startPeriod - 1) * rowHeight + 1
            let height = max(20, rowHeight * CGFloat(item.span) - 2)

            dualItemCard(item, width: width, height: height)
                .offset(x: xOffset, y: yOffset)
        }
    }

    private func dualItemCard(_ item: DualGridItem, width: CGFloat, height: CGFloat) -> some View {
        let tint = PeerPalette.color(for: item.participant.colorIndex)
        let isDark = colorScheme == .dark
        let isSplit = item.columnCount == 2
        let primaryBlock = item.blocks.first
        let splitShape = RoundedRectangle(cornerRadius: navigate == nil ? 6 : 8, style: .continuous)
        let fullShape = RoundedRectangle(cornerRadius: navigate == nil ? 8 : 11, style: .continuous)

        return Button {
            let firstOverlap = first.blocks.filter {
                $0.day == item.day && $0.startPeriod <= item.endPeriod && $0.endPeriod >= item.startPeriod
            }
            let secondOverlap = second.blocks.filter {
                $0.day == item.day && $0.startPeriod <= item.endPeriod && $0.endPeriod >= item.startPeriod
            }
            onSelect(DualSlotSelection(
                day: item.day,
                startPeriod: item.startPeriod,
                endPeriod: item.endPeriod,
                first: first,
                second: second,
                firstBlocks: firstOverlap,
                secondBlocks: secondOverlap
            ))
        } label: {
            if isSplit {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 2) {
                        Text(item.participant.badge)
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 14, height: 14)
                            .background(tint, in: RoundedRectangle(cornerRadius: 4))
                        Spacer(minLength: 0)
                    }

                    if item.blocks.count > 1 {
                        Text("\(item.blocks.count)门")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(tint)
                            .lineLimit(2)
                    } else if let block = primaryBlock {
                        Text(block.name)
                            .font(.system(size: width >= 46 ? 10 : 9, weight: .semibold))
                            .foregroundStyle(tint)
                            .lineLimit(nil)
                            .minimumScaleFactor(0.75)

                        Spacer(minLength: 0)

                        if item.span >= 2, !block.room.isEmpty {
                            if WeekGrid.shouldWrapRoom(block.shortRoom, columnWidth: width) {
                                Text(verbatim: WeekGrid.wrappableText(block.shortRoom))
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(tint.opacity(0.85))
                                    .lineLimit(item.span >= 3 ? 3 : 2)
                                    .multilineTextAlignment(.leading)
                                    .minimumScaleFactor(0.8)
                                    .accessibilityLabel(Text(verbatim: block.shortRoom))
                            } else {
                                Text(verbatim: block.shortRoom)
                                    .font(.system(size: 8.5))
                                    .foregroundStyle(tint.opacity(0.85))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                            }
                        }
                    }
                }
                .padding(.horizontal, 2.5)
                .padding(.vertical, 3)
                .frame(width: width, height: height, alignment: .topLeading)
                .background {
                    splitShape.fill(
                        LinearGradient(
                            colors: [
                                tint.opacity(isDark ? 0.27 : 0.18),
                                tint.opacity(isDark ? 0.17 : 0.11)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                .overlay {
                    splitShape.strokeBorder(tint.opacity(isDark ? 0.34 : 0.26), lineWidth: 0.5)
                }
            } else {
                HStack(alignment: .top, spacing: 3) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(tint)
                        .frame(width: 2.5)
                        .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .top, spacing: 2) {
                            Text(item.blocks.count > 1 ? "\(item.blocks.count) 门课冲突" : (primaryBlock?.name ?? "有课"))
                                .font(width >= 90 ? .subheadline.weight(.semibold) : .caption2.weight(.semibold))
                                .lineLimit(nil)
                                .minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                            Text(item.participant.badge)
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 15, height: 15)
                                .background(tint, in: RoundedRectangle(cornerRadius: 4))
                        }

                        Spacer(minLength: 0)

                        if item.blocks.count == 1, let block = primaryBlock {
                            if !block.teacher.isEmpty {
                                Text(block.teacher)
                                    .font(.system(size: width >= 90 ? 11 : 9))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .foregroundStyle(.secondary)
                            }
                            if item.span >= 2, !block.room.isEmpty {
                                if WeekGrid.shouldWrapRoom(block.shortRoom, columnWidth: width) {
                                    Text(verbatim: WeekGrid.wrappableText(block.shortRoom))
                                        .font(.system(size: width >= 90 ? 11 : 9))
                                        .lineLimit(width >= 90 && item.span >= 3 ? 3 : 2)
                                        .multilineTextAlignment(.leading)
                                        .minimumScaleFactor(0.8)
                                        .accessibilityLabel(Text(verbatim: block.shortRoom))
                                } else {
                                    Text(verbatim: block.shortRoom)
                                        .font(.system(size: width >= 90 ? 11 : 9))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.72)
                                }
                            }
                        }
                    }
                    .padding(.vertical, width >= 90 ? 6 : 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.leading, 3)
                .padding(.trailing, 4)
                .foregroundStyle(tint)
                .frame(width: width, height: height, alignment: .topLeading)
                .background {
                    fullShape.fill(
                        LinearGradient(
                            colors: [
                                tint.opacity(isDark ? 0.26 : 0.17),
                                tint.opacity(isDark ? 0.16 : 0.10)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                .overlay {
                    fullShape.strokeBorder(tint.opacity(isDark ? 0.32 : 0.22), lineWidth: 0.5)
                }
            }
        }
        .buttonStyle(XCardPressStyle())
    }
}

/// 多人（≥3 人）查空课网格：
/// 连续同状态合并成块：全员空闲呈柔和绿块，有人有课显示有课人数与成员色点。
struct GroupWeekGrid: View {
    let participants: [TimetableParticipant]
    let unitCount: Int
    var periodSchedule: PeriodScheduleConfig = PeriodSchedule.current
    var monday: Date?
    var showWeekend: Bool = true
    let visibleHeight: CGFloat
    var onSelect: (GroupGridRun) -> Void

    @Environment(\.campusNavigation) private var navigate
    @ScaledMetric(relativeTo: .caption) private var minimumRowHeight: CGFloat = 52

    private var headerHeight: CGFloat { navigate == nil ? 40 : 56 }
    private let maxRowHeight: CGFloat = 84
    private let dayLabels = ["一", "二", "三", "四", "五", "六", "日"]

    private var dayCount: Int { showWeekend ? 7 : 5 }

    private var periods: Int {
        let latest = participants.flatMap(\.blocks).map(\.endPeriod).max() ?? 0
        return max(latest, max(unitCount, 8))
    }

    private var runs: [GroupGridRun] {
        MultiTimetablePlanner.groupGridRuns(
            participants: participants,
            dayCount: dayCount,
            periodCount: periods
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let axisWidth: CGFloat = proxy.size.width >= 600 ? 76 : 56
            let gridWidth = max(0, proxy.size.width - axisWidth)
            let dayWidth = gridWidth / CGFloat(dayCount)
            let available = max(visibleHeight - headerHeight, 0)
            let minimum = max(minimumRowHeight, navigate == nil ? 44 : 56)
            let fitted = available / CGFloat(periods)
            let rowHeight = max(minimum, navigate == nil ? min(maxRowHeight, fitted) : fitted)
            let courseHeight = CGFloat(periods) * rowHeight
            let bottomExtension = max(proxy.size.height - visibleHeight, 0)
            let gridHeight = bottomExtension > 0 ? max(courseHeight, available) + bottomExtension : courseHeight
            let drawnPeriods = Int(ceil(gridHeight / rowHeight))
            let labeledPeriods = min(drawnPeriods, max(periods, unitCount))

            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    TimetableHeaderCorner(monday: monday, isPadLayout: navigate != nil)
                        .frame(width: axisWidth, height: headerHeight)
                    MultiGridHeaderRow(
                        dayLabels: dayLabels,
                        dayCount: dayCount,
                        dayWidth: dayWidth,
                        headerHeight: headerHeight,
                        monday: monday,
                        isPadLayout: navigate != nil
                    )
                }
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Color(.separator).opacity(0.35))
                        .frame(height: 0.5)
                }

                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        MultiGridTimeAxis(width: axisWidth, rowHeight: rowHeight, height: gridHeight, count: labeledPeriods, periodSchedule: periodSchedule)
                        ZStack(alignment: .topLeading) {
                            MultiGridLines(
                                dayCount: dayCount,
                                dayWidth: dayWidth,
                                rowHeight: rowHeight,
                                height: gridHeight,
                                count: drawnPeriods,
                                monday: monday
                            )
                            groupRunLayer(dayWidth: dayWidth, rowHeight: rowHeight)
                        }
                        .frame(width: gridWidth, height: gridHeight, alignment: .topLeading)
                        .clipped()
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private func groupRunLayer(dayWidth: CGFloat, rowHeight: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: navigate == nil ? 8 : 11, style: .continuous)
        return ForEach(runs) { run in
            let width = max(4, dayWidth - 4)
            let height = max(20, rowHeight * CGFloat(run.span) - 3)
            let xOffset = CGFloat(run.day - 1) * dayWidth + 2
            let yOffset = CGFloat(run.startPeriod - 1) * rowHeight + 1.5

            Button {
                onSelect(run)
            } label: {
                if run.isAllFree {
                    shape
                        .fill(Color.green.opacity(0.075))
                        .overlay {
                            shape.strokeBorder(Color.green.opacity(0.18), lineWidth: 0.5)
                        }
                        .frame(width: width, height: height)
                        .contentShape(Rectangle())
                        .accessibilityLabel("周\(run.weekdayLabel) \(run.periodText) 全员空闲")
                } else {
                    let allBusy = run.freeParticipants.isEmpty
                    VStack(spacing: 4) {
                        Text(allBusy ? "全员有课" : "\(run.busyEntries.count)/\(run.totalCount) 忙")
                            .font(.system(size: width >= 62 ? 10.5 : 9.5, weight: .semibold))
                            .foregroundStyle(allBusy ? Color.secondary : Color.primary.opacity(0.82))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)

                        HStack(spacing: 3) {
                            ForEach(run.busyEntries.prefix(5)) { entry in
                                Circle()
                                    .fill(PeerPalette.color(for: entry.participant.colorIndex))
                                    .frame(width: 6.5, height: 6.5)
                            }
                            if run.busyEntries.count > 5 {
                                Text("+\(run.busyEntries.count - 5)")
                                    .font(.system(size: 8, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.horizontal, 3)
                    .frame(width: width, height: height)
                    .background(
                        Color(.secondarySystemFill).opacity(allBusy ? 0.78 : 0.48),
                        in: shape
                    )
                    .overlay {
                        shape.strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
                    }
                }
            }
            .buttonStyle(XCardPressStyle())
            .offset(x: xOffset, y: yOffset)
        }
    }
}

// MARK: - 复用网格基础设施（与 WeekGrid 视觉一致）

private struct MultiGridHeaderRow: View {
    let dayLabels: [String]
    let dayCount: Int
    let dayWidth: CGFloat
    let headerHeight: CGFloat
    let monday: Date?
    let isPadLayout: Bool

    var body: some View {
        let mondayMonth = monday.map { Calendar.current.component(.month, from: $0) }
        return HStack(spacing: 0) {
            ForEach(0..<dayCount, id: \.self) { index in
                let day = monday.flatMap { Calendar.current.date(byAdding: .day, value: index, to: $0) }
                let isToday = day.map { Calendar.current.isDateInToday($0) } ?? false

                VStack(spacing: 1) {
                    Text(dayLabels[index])
                        .font(.system(size: isPadLayout ? 13 : 11, weight: isToday ? .semibold : .regular))
                        .foregroundStyle(isToday ? Color.accentColor : Color.secondary)
                    if let day {
                        TimetableHeaderDateText(
                            day: day,
                            mondayMonth: mondayMonth,
                            isToday: isToday,
                            isPadLayout: isPadLayout
                        )
                    }
                }
                .frame(width: dayWidth, height: headerHeight)
            }
        }
    }
}

private struct MultiGridTimeAxis: View {
    let width: CGFloat
    let rowHeight: CGFloat
    let height: CGFloat
    let count: Int
    var periodSchedule: PeriodScheduleConfig = PeriodSchedule.current

    var body: some View {
        VStack(spacing: 0) {
            ForEach(1...max(1, count), id: \.self) { period in
                VStack(spacing: 4) {
                    let _ = periodSchedule
                    Text("\(period)").font(.caption.weight(.medium))
                    Text(width >= 70 ? PeriodSchedule.axisStartTime(period) : PeriodSchedule.axisStartTime(period).replacingOccurrences(of: "/", with: "/\n"))
                        .font(.system(size: width >= 70 ? 10 : 9)).monospacedDigit()
                        .lineLimit(width >= 70 ? 1 : 2)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)
                .frame(width: width, height: rowHeight, alignment: .top)
            }
        }
        .frame(height: height, alignment: .top)
        .clipped()
        .background(Color(.secondarySystemBackground).opacity(0.45))
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Color(.separator).opacity(0.3))
                .frame(width: 0.5)
        }
    }
}

private struct MultiGridLines: View {
    let dayCount: Int
    let dayWidth: CGFloat
    let rowHeight: CGFloat
    let height: CGFloat
    let count: Int
    let monday: Date?

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        return ZStack(alignment: .topLeading) {
            ForEach(0..<dayCount, id: \.self) { index in
                let day = monday.flatMap { Calendar.current.date(byAdding: .day, value: index, to: $0) }
                let today = day.map { Calendar.current.isDateInToday($0) } ?? false
                Rectangle()
                    .fill(today ? Color.accentColor.opacity(isDark ? 0.06 : 0.035) : (index >= 5 ? Color(.secondarySystemBackground).opacity(isDark ? 0.35 : 0.42) : Color.clear))
                    .frame(width: dayWidth, height: height)
                    .offset(x: CGFloat(index) * dayWidth)
            }
            ForEach(0...max(1, count), id: \.self) { row in
                Rectangle()
                    .fill(Color(.separator).opacity(isDark ? 0.36 : 0.28))
                    .frame(width: dayWidth * CGFloat(dayCount), height: 0.5)
                    .offset(y: CGFloat(row) * rowHeight)
            }
            ForEach(1..<dayCount, id: \.self) { column in
                Rectangle()
                    .fill(Color(.separator).opacity(isDark ? 0.28 : 0.20))
                    .frame(width: 0.5, height: height)
                    .offset(x: CGFloat(column) * dayWidth)
            }
        }
    }
}

// MARK: - 弹窗选择模型

struct DualSlotSelection: Identifiable {
    let id = UUID()
    let day: Int
    let startPeriod: Int
    let endPeriod: Int
    let first: TimetableParticipant
    let second: TimetableParticipant
    let firstBlocks: [CourseBlock]
    let secondBlocks: [CourseBlock]

    var weekdayLabel: String {
        let labels = ["一", "二", "三", "四", "五", "六", "日"]
        return labels[max(0, min(6, day - 1))]
    }

    var periodText: String {
        startPeriod == endPeriod ? "第 \(startPeriod) 节" : "第 \(startPeriod)-\(endPeriod) 节"
    }
}
