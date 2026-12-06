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
                .background(Color(.systemBackground))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Color(.separator).opacity(0.6))
                        .frame(height: 0.5)
                }

                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        if axisWidth > 0 {
                            timeAxis(width: axisWidth, rowHeight: rowHeight, height: gridHeight, count: labeledPeriods)
                        }
                        ZStack(alignment: .topLeading) {
                            gridLines(dayWidth: dayWidth, rowHeight: rowHeight, height: gridHeight, count: drawnPeriods)
                            blockLayer(dayWidth: dayWidth, rowHeight: rowHeight)
                        }
                        .frame(width: gridWidth, height: gridHeight, alignment: .topLeading)
                        .clipped()
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(Color(.systemBackground))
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
        .background(Color(.secondarySystemBackground).opacity(0.55))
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
        ZStack(alignment: .topLeading) {
            ForEach(0..<dayCount, id: \.self) { index in
                let today = date(at: index).map { Calendar.current.isDateInToday($0) } ?? false
                Rectangle()
                    .fill(today ? Color.accentColor.opacity(0.04) : (index >= 5 ? Color(.secondarySystemBackground).opacity(0.4) : Color.clear))
                    .frame(width: dayWidth, height: height)
                    .offset(x: CGFloat(index) * dayWidth)
            }
            ForEach(0...count, id: \.self) { row in
                Rectangle()
                    .fill(Color(.separator).opacity(0.5))
                    .frame(width: dayWidth * CGFloat(dayCount), height: 0.5)
                    .offset(y: CGFloat(row) * rowHeight)
            }
            ForEach(1..<dayCount, id: \.self) { column in
                Rectangle()
                    .fill(Color(.separator).opacity(0.5))
                    .frame(width: 0.5, height: height)
                    .offset(x: CGFloat(column) * dayWidth)
            }
        }
    }

    // MARK: - 课程块

    private struct BlockGroup: Identifiable {
        var blocks: [CourseBlock]
        var id: String { blocks[0].id }
        var day: Int { blocks[0].day }
        var start: Int { blocks[0].startPeriod }
        var end: Int { blocks.map(\.endPeriod).max() ?? start }
    }

    private var blockGroups: [BlockGroup] {
        var groups: [BlockGroup] = []
        for block in blocks.sorted(by: { ($0.day, $0.startPeriod) < ($1.day, $1.startPeriod) })
            where block.day <= dayCount {
            if let last = groups.last, last.day == block.day, block.startPeriod <= last.end {
                groups[groups.count - 1].blocks.append(block)
            } else {
                groups.append(BlockGroup(blocks: [block]))
            }
        }
        return groups
    }

    private func blockLayer(dayWidth: CGFloat, rowHeight: CGFloat) -> some View {
        ForEach(blockGroups) { group in
            Group {
                if group.blocks.count == 1, let block = group.blocks.first {
                    blockView(block, dayWidth: dayWidth, rowHeight: rowHeight)
                } else {
                    Button { onSelect(group.blocks) } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text("\(group.blocks.count) 门课冲突")
                                .lineLimit(2)
                                .minimumScaleFactor(0.7)
                        }
                        .font(.caption2.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color.primary)
                        .frame(width: dayWidth - 3, height: rowHeight * CGFloat(group.end - group.start + 1) - 2)
                        .background(Color.orange.opacity(0.26), in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
            }
            .offset(x: CGFloat(group.day - 1) * dayWidth + 1.5,
                    y: CGFloat(group.start - 1) * rowHeight + 1)
        }
    }

    private func blockView(_ block: CourseBlock, dayWidth: CGFloat, rowHeight: CGFloat) -> some View {
        let tint = color(for: block)
        let height = rowHeight * CGFloat(block.span) - 2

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

                    Spacer(minLength: 0)

                    if !block.teacher.isEmpty {
                        Text(block.teacher)
                            .font(.system(size: dayWidth >= 90 ? 11 : 9))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .foregroundStyle(.secondary)
                            .layoutPriority(1)
                    }
                    if block.span >= 2, !block.room.isEmpty {
                        Text(block.shortRoom)
                            .font(.system(size: dayWidth >= 90 ? 11 : 9))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .layoutPriority(1)
                    }
                }
                .padding(.vertical, dayWidth >= 90 ? 7 : 3)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 3)
            .padding(.trailing, 4)
            .foregroundStyle(tint)
            .frame(width: dayWidth - 3, height: height, alignment: .topLeading)
            .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: navigate == nil ? 6 : 10))
        }
        .buttonStyle(.plain)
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

        Text(isCrossMonthFirstDay ? "\(month)月" : "\(dayNumber)")
            .font(.system(
                size: isCrossMonthFirstDay ? (isPadLayout ? 16 : 12) : (isPadLayout ? 20 : 15),
                weight: isToday ? .bold : (isCrossMonthFirstDay ? .semibold : .regular)
            ))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(isToday ? Color.accentColor : Color.primary)
            .accessibilityLabel(isCrossMonthFirstDay ? "\(month)月1日" : "\(dayNumber)日")
    }
}
