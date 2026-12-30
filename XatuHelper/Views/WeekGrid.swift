import SwiftUI

/// 周课表：所有窗口保留节次时间轴，并按窗口宽度调整列宽。
struct WeekGrid: View {
    let blocks: [CourseBlock]
    let unitCount: Int
    var periodSchedule: PeriodScheduleConfig = PeriodSchedule.current
    /// 这一周的周一，非当前学期传 nil，表头就只显示星期
    var monday: Date?
    /// 只显示周一到周五
    var showWeekend: Bool = true
    let visibleHeight: CGFloat
    var onSelect: ([CourseBlock]) -> Void

    @Environment(\.campusNavigation) private var navigate
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .caption) private var minimumRowHeight: CGFloat = 52

    private var headerHeight: CGFloat { navigate == nil ? 40 : 56 }
    private let maxRowHeight: CGFloat = 84
    private let dayLabels = ["一", "二", "三", "四", "五", "六", "日"]

    /// iPad 展示完整作息轴；手机只画到这一周最后一节课。
    private var periods: Int {
        let latest = blocks.map(\.endPeriod).max() ?? 0
        return max(latest, navigate == nil ? 4 : max(unitCount, 4))
    }

    private var dayCount: Int { showWeekend ? 7 : 5 }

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
                    if axisWidth > 0 {
                        TimetableHeaderCorner(monday: monday, isPadLayout: navigate != nil)
                            .frame(width: axisWidth, height: headerHeight)
                    }
                    headerRow(dayWidth: dayWidth)
                }
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Color(.separator).opacity(0.35))
                        .frame(height: 0.5)
                }

                ScrollView(.vertical) {
                    let placement = computePlacement(rowHeight: rowHeight, maxPeriod: labeledPeriods)
                    VStack(spacing: 0) {
                        HStack(alignment: .top, spacing: 0) {
                            if axisWidth > 0 {
                                timeAxis(width: axisWidth, rowHeight: rowHeight, height: gridHeight, count: labeledPeriods)
                            }
                            ZStack(alignment: .topLeading) {
                                gridLines(dayWidth: dayWidth, rowHeight: rowHeight, height: gridHeight, count: drawnPeriods)
                                blockLayer(groups: placement.groups, dayWidth: dayWidth, rowHeight: rowHeight)
                                currentTimeIndicator(dayWidth: dayWidth, rowHeight: rowHeight, count: drawnPeriods)
                            }
                            .frame(width: gridWidth, height: gridHeight, alignment: .topLeading)
                            .clipped()
                        }

                        if !placement.offGridBlocks.isEmpty {
                            offGridSection(placement.offGridBlocks)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private func timeAxis(width: CGFloat, rowHeight: CGFloat, height: CGFloat, count: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(1...count, id: \.self) { period in
                VStack(spacing: 4) {
                    let _ = periodSchedule
                    Text("\(period)").font(.caption.weight(.medium))
                    Text(width >= 70 ? PeriodSchedule.axisStartTime(period) : PeriodSchedule.axisStartTime(period).replacingOccurrences(of: "/", with: "/\n"))
                        .font(.system(size: width >= 70 ? 10 : 9)).monospacedDigit()
                        .lineLimit(width >= 70 ? 1 : 2)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(PeriodSchedule.axisStartTime(period))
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

    // MARK: - 表头

    private func headerRow(dayWidth: CGFloat) -> some View {
        let mondayMonth = monday.map { Calendar.current.component(.month, from: $0) }
        return HStack(spacing: 0) {
            ForEach(0..<dayCount, id: \.self) { index in
                let day = date(at: index)
                let isToday = day.map { Calendar.current.isDateInToday($0) } ?? false

                VStack(spacing: 1) {
                    Text(dayLabels[index])
                        .font(.system(size: navigate == nil ? 11 : 13, weight: isToday ? .semibold : .regular))
                        .foregroundStyle(isToday ? Color.accentColor : Color.secondary)
                    if let day {
                        TimetableHeaderDateText(
                            day: day,
                            mondayMonth: mondayMonth,
                            isToday: isToday,
                            isPadLayout: navigate != nil
                        )
                    }
                }
                .frame(width: dayWidth, height: headerHeight)
            }
        }
    }

    private func date(at index: Int) -> Date? {
        guard let monday else { return nil }
        return Calendar.current.date(byAdding: .day, value: index, to: monday)
    }

    // MARK: - 网格

    private func gridLines(dayWidth: CGFloat, rowHeight: CGFloat, height: CGFloat, count: Int) -> some View {
        let isDark = colorScheme == .dark
        return ZStack(alignment: .topLeading) {
            ForEach(0..<dayCount, id: \.self) { index in
                let today = date(at: index).map { Calendar.current.isDateInToday($0) } ?? false
                Rectangle()
                    .fill(today ? Color.accentColor.opacity(isDark ? 0.06 : 0.035) : (index >= 5 ? Color(.secondarySystemBackground).opacity(isDark ? 0.35 : 0.42) : Color.clear))
                    .frame(width: dayWidth, height: height)
                    .offset(x: CGFloat(index) * dayWidth)
            }
            ForEach(0...count, id: \.self) { row in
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

    // MARK: - 课程块

    private struct PlacedBlock {
        var block: CourseBlock
        var topY: CGFloat
        var bottomY: CGFloat
        var startMinutes: Int
        var endMinutes: Int
    }

    private struct BlockGroup: Identifiable {
        var blocks: [CourseBlock]
        var day: Int
        var minTopY: CGFloat
        var maxBottomY: CGFloat
        var maxEndMinutes: Int
        var id: String { blocks[0].id }
    }

    private func computePlacement(rowHeight: CGFloat, maxPeriod: Int) -> (groups: [BlockGroup], offGridBlocks: [CourseBlock]) {
        var gridBlocks: [PlacedBlock] = []
        var offGrid: [CourseBlock] = []
        let maxY = CGFloat(maxPeriod) * rowHeight

        for block in blocks where block.day <= dayCount {
            let sMin = periodSchedule.startMinutes(of: block)
            let eMin = periodSchedule.endMinutes(of: block)
            if !block.hasCustomTime {
                let topY = CGFloat(block.startPeriod - 1) * rowHeight
                let bottomY = CGFloat(block.endPeriod) * rowHeight
                gridBlocks.append(PlacedBlock(block: block, topY: topY, bottomY: bottomY, startMinutes: sMin, endMinutes: eMin))
            } else {
                let rawTop = periodSchedule.gridYPosition(forMinutes: sMin, rowHeight: rowHeight, maxPeriod: maxPeriod)
                let rawBottom = periodSchedule.gridYPosition(forMinutes: eMin, rowHeight: rowHeight, maxPeriod: maxPeriod)
                if rawBottom - rawTop < rowHeight * 0.35 {
                    offGrid.append(block)
                } else {
                    let minVisualHeight = max(rowHeight * 0.65, 34)
                    let clampedBottom = max(rawBottom, min(maxY, rawTop + minVisualHeight))
                    let adjustedTop = clampedBottom - rawTop < minVisualHeight
                        ? max(0, clampedBottom - minVisualHeight)
                        : rawTop
                    gridBlocks.append(PlacedBlock(block: block, topY: adjustedTop, bottomY: clampedBottom, startMinutes: sMin, endMinutes: eMin))
                }
            }
        }

        gridBlocks.sort {
            ($0.block.day, $0.startMinutes, $0.endMinutes, $0.block.id)
                < ($1.block.day, $1.startMinutes, $1.endMinutes, $1.block.id)
        }

        var groups: [BlockGroup] = []
        for placed in gridBlocks {
            if let last = groups.last, last.day == placed.block.day, placed.startMinutes < last.maxEndMinutes {
                groups[groups.count - 1].blocks.append(placed.block)
                groups[groups.count - 1].minTopY = min(last.minTopY, placed.topY)
                groups[groups.count - 1].maxBottomY = max(last.maxBottomY, placed.bottomY)
                groups[groups.count - 1].maxEndMinutes = max(last.maxEndMinutes, placed.endMinutes)
            } else {
                groups.append(BlockGroup(
                    blocks: [placed.block],
                    day: placed.block.day,
                    minTopY: placed.topY,
                    maxBottomY: placed.bottomY,
                    maxEndMinutes: placed.endMinutes
                ))
            }
        }

        offGrid.sort {
            ($0.day, periodSchedule.startMinutes(of: $0), $0.id)
                < ($1.day, periodSchedule.startMinutes(of: $1), $1.id)
        }
        return (groups, offGrid)
    }

    private func blockLayer(groups: [BlockGroup], dayWidth: CGFloat, rowHeight: CGFloat) -> some View {
        ForEach(groups) { group in
            let height = max(group.maxBottomY - group.minTopY - 2, 34)
            Group {
                if group.blocks.count == 1, let block = group.blocks.first {
                    blockView(block, dayWidth: dayWidth, rowHeight: rowHeight, height: height)
                } else {
                    let conflictShape = RoundedRectangle(cornerRadius: navigate == nil ? 8 : 11, style: .continuous)
                    let isDark = colorScheme == .dark
                    Button { onSelect(group.blocks) } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text("\(group.blocks.count) 门课冲突")
                                .lineLimit(2)
                                .minimumScaleFactor(0.7)
                        }
                        .font(.caption2.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.primary)
                        .frame(width: dayWidth - 3, height: height)
                        .background {
                            conflictShape.fill(
                                LinearGradient(
                                    colors: [
                                        Color.orange.opacity(isDark ? 0.32 : 0.24),
                                        Color.orange.opacity(isDark ? 0.20 : 0.14)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        }
                        .overlay {
                            conflictShape.strokeBorder(Color.orange.opacity(isDark ? 0.42 : 0.32), lineWidth: 0.5)
                        }
                    }
                    .buttonStyle(XCardPressStyle())
                }
            }
            .offset(x: CGFloat(group.day - 1) * dayWidth + 1.5,
                    y: group.minTopY + 1)
        }
    }

    private func blockView(_ block: CourseBlock, dayWidth: CGFloat, rowHeight: CGFloat, height: CGFloat) -> some View {
        let tint = color(for: block)
        let isDark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: navigate == nil ? 8 : 11, style: .continuous)

        return Button {
            onSelect([block])
        } label: {
            HStack(alignment: .top, spacing: 3) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(tint)
                    .frame(width: 2.5)
                    .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 1) {
                    courseTitle(block.name)
                        .font(dayWidth >= 90 ? .subheadline.weight(.semibold) : .caption2.weight(.semibold))

                    if let customStart = block.customStartTime, !customStart.isEmpty,
                       let customEnd = block.customEndTime, !customEnd.isEmpty {
                        customTimeLabel(
                            start: customStart,
                            end: customEnd,
                            dayWidth: dayWidth,
                            rowHeight: rowHeight,
                            height: height,
                            tint: tint
                        )
                        .padding(.top, 1)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 0)

                    if !block.teacher.isEmpty && height >= rowHeight * 1.1 {
                        Text(block.teacher)
                            .font(.system(size: dayWidth >= 90 ? 11 : 9))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .foregroundStyle(.secondary)
                            .layoutPriority(1)
                    }
                    if height >= rowHeight * 1.25, !block.room.isEmpty {
                        if Self.shouldWrapRoom(block.shortRoom, columnWidth: dayWidth) {
                            Text(verbatim: Self.wrappableText(block.shortRoom))
                                .font(.system(size: dayWidth >= 90 ? 11 : 9))
                                .lineLimit(height >= rowHeight * 2.2 ? 3 : 2)
                                .multilineTextAlignment(.leading)
                                .minimumScaleFactor(0.8)
                                .fixedSize(horizontal: false, vertical: true)
                                .layoutPriority(1)
                                .accessibilityLabel(Text(verbatim: block.shortRoom))
                        } else {
                            Text(verbatim: block.shortRoom)
                                .font(.system(size: dayWidth >= 90 ? 11 : 9))
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                                .layoutPriority(1)
                        }
                    }
                }
                .padding(.vertical, dayWidth >= 90 ? 7 : 3)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 3)
            .padding(.trailing, 4)
            .foregroundStyle(tint)
            .frame(width: dayWidth - 3, height: height, alignment: .topLeading)
            .background {
                shape.fill(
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
                shape.strokeBorder(tint.opacity(isDark ? 0.32 : 0.22), lineWidth: 0.5)
            }
        }
        .buttonStyle(XCardPressStyle())
    }

    private func offGridSection(_ offGridBlocks: [CourseBlock]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("课外 / 非校内时段")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(offGridBlocks) { block in
                        let tint = color(for: block)
                        Button {
                            onSelect([block])
                        } label: {
                            HStack(spacing: 8) {
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill(tint)
                                    .frame(width: 3, height: 30)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(block.name)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    let subtitle = [
                                        "周\(block.weekdayLabel) \(block.displayTimeText)",
                                        block.room.isEmpty ? nil : block.shortRoom
                                    ].compactMap { $0 }.joined(separator: " · ")
                                    Text(subtitle)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(XCardPressStyle())
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground).opacity(0.6))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color(.separator).opacity(0.35))
                .frame(height: 0.5)
        }
    }

    private func currentTimeIndicator(dayWidth: CGFloat, rowHeight: CGFloat, count: Int) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if let todayIndex = (0..<dayCount).first(where: { index in
                date(at: index).map { Calendar.current.isDate($0, inSameDayAs: context.date) } ?? false
            }),
               let yOffset = currentTimeYOffset(for: context.date, rowHeight: rowHeight, maxPeriod: count) {
                HStack(spacing: 0) {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                        .overlay {
                            Circle().stroke(Color(.systemBackground), lineWidth: 1)
                        }
                    Rectangle()
                        .fill(Color.accentColor)
                        .frame(height: 1.5)
                }
                .frame(width: dayWidth, alignment: .leading)
                .offset(x: CGFloat(todayIndex) * dayWidth, y: yOffset - 3)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    private func currentTimeYOffset(for now: Date, rowHeight: CGFloat, maxPeriod: Int) -> CGFloat? {
        let slots = periodSchedule.slots.prefix(maxPeriod)
        guard let firstSlot = slots.first,
              let firstStart = PeriodScheduleConfig.parseMinutes(firstSlot.start) else {
            return nil
        }

        let comps = Calendar.current.dateComponents([.hour, .minute], from: now)
        let nowMinutes = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        guard nowMinutes >= firstStart else { return nil }

        for (index, slot) in slots.enumerated() {
            guard let startMin = PeriodScheduleConfig.parseMinutes(slot.start),
                  let endMin = PeriodScheduleConfig.parseMinutes(slot.end),
                  endMin > startMin else {
                continue
            }
            if nowMinutes < startMin {
                return CGFloat(index) * rowHeight
            }
            if nowMinutes <= endMin {
                let progress = CGFloat(nowMinutes - startMin) / CGFloat(endMin - startMin)
                return (CGFloat(index) + progress) * rowHeight
            }
        }
        return nil
    }

    @ViewBuilder
    private func customTimeLabel(
        start: String,
        end: String,
        dayWidth: CGFloat,
        rowHeight: CGFloat,
        height: CGFloat,
        tint: Color
    ) -> some View {
        if dayWidth >= 90 {
            Text("\(start)-\(end)")
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(tint.opacity(0.92))
        } else if height >= rowHeight * 1.1 {
            VStack(alignment: .leading, spacing: 0) {
                Text(start)
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(tint.opacity(0.95))
                Text("-\(end)")
                    .font(.system(size: 9.5, weight: .medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(tint.opacity(0.8))
            }
        } else {
            Text(start)
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(tint.opacity(0.95))
        }
    }

    static func shouldWrapRoom(_ raw: String, columnWidth: CGFloat) -> Bool {
        let weightedWidth = raw.unicodeScalars.reduce(0) { $0 + ($1.isASCII ? 1 : 2) }
        return weightedWidth > (columnWidth >= 90 ? 14 : 8)
    }

    static func wrappableText(_ raw: String) -> String {
        raw.replacingOccurrences(
            of: #"(?<=\p{Han})(?=\p{Han})|(?<=\p{Han})(?=[0-9A-Za-z])|(?<=[-/])"#,
            with: "\u{200B}",
            options: .regularExpression
        )
    }

    @ViewBuilder
    private func courseTitle(_ name: String) -> some View {
        if name.count == 4, name.unicodeScalars.allSatisfy({ $0.properties.isIdeographic }) {
            ViewThatFits(in: .horizontal) {
                Text(verbatim: name).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                Text(verbatim: "\(name.prefix(2))\n\(name.suffix(2))")
            }
            .accessibilityLabel(Text(verbatim: name))
        } else {
            let displayName = name.replacingOccurrences(
                of: #"(?<=\p{Han})(?=\p{Han})"#, with: "\u{200B}", options: .regularExpression
            )
            Text(verbatim: displayName)
                .lineLimit(nil)
                .minimumScaleFactor(0.8)
                .accessibilityLabel(Text(verbatim: name))
        }
    }

    private func color(for block: CourseBlock) -> Color {
        CoursePalette.color(for: block)
    }
}

struct TimetableHeaderCorner: View {
    let monday: Date?
    let isPadLayout: Bool

    var body: some View {
        if let monday {
            let month = Calendar.current.component(.month, from: monday)
            HStack(alignment: .lastTextBaseline, spacing: 1) {
                Text("\(month)")
                    .font(.system(size: isPadLayout ? 20 : 16, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                Text("月")
                    .font(.system(size: isPadLayout ? 12 : 10, weight: .regular))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(month)月")
        } else {
            Text("节次")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

struct TimetableHeaderDateText: View {
    let day: Date
    let mondayMonth: Int?
    let isToday: Bool
    let isPadLayout: Bool

    var body: some View {
        let dayNumber = Calendar.current.component(.day, from: day)
        let month = Calendar.current.component(.month, from: day)
        let isCrossMonthFirstDay = dayNumber == 1 && mondayMonth != nil && month != mondayMonth
        let label = Text(isCrossMonthFirstDay ? "\(month)月" : "\(dayNumber)")
            .font(.system(
                size: isCrossMonthFirstDay ? (isPadLayout ? 14 : 11) : (isPadLayout ? 18 : 13),
                weight: isToday ? .bold : (isCrossMonthFirstDay ? .semibold : .regular)
            ))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityLabel(isCrossMonthFirstDay ? "\(month)月1日" : "\(dayNumber)日")

        if isToday {
            label
                .foregroundStyle(.white)
                .padding(.horizontal, isCrossMonthFirstDay ? 5 : 0)
                .frame(minWidth: isPadLayout ? 28 : 22, minHeight: isPadLayout ? 28 : 22)
                .background(Color.accentColor, in: Capsule())
        } else {
            label
                .foregroundStyle(Color.primary)
        }
    }
}
