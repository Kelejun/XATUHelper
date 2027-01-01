import SwiftUI
import UIKit

/// 带符号弹跳、外圈扩散光环与触觉反馈的 DDL 完成勾选按钮。
struct DeadlineCheckButton: View {
    let isCompleted: Bool
    var tint: Color
    var uncheckedTint: Color = .secondary
    var size: CGFloat = 22
    var hitTarget: CGFloat = 32
    let onToggle: () -> Void

    @State private var ringScale: CGFloat = 0.55
    @State private var ringOpacity: Double = 0
    @State private var bounceTrigger = 0

    var body: some View {
        Button {
            let becomingCompleted = !isCompleted
            let feedback = UIImpactFeedbackGenerator(style: becomingCompleted ? .medium : .light)
            feedback.impactOccurred()

            if becomingCompleted {
                bounceTrigger += 1
                ringScale = 0.55
                ringOpacity = 0.65
                withAnimation(.easeOut(duration: 0.38)) {
                    ringScale = 1.65
                    ringOpacity = 0
                }
            }
            onToggle()
        } label: {
            ZStack {
                Circle()
                    .stroke(tint, lineWidth: 2)
                    .frame(width: size, height: size)
                    .scaleEffect(ringScale)
                    .opacity(ringOpacity)
                    .allowsHitTesting(false)

                Image(systemName: isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(isCompleted ? tint : uncheckedTint)
                    .contentTransition(.symbolEffect(.replace.downUp))
                    .symbolEffect(.bounce.up, value: bounceTrigger)
                    .scaleEffect(isCompleted ? 1.04 : 1.0)
                    .animation(.spring(response: 0.28, dampingFraction: 0.6), value: isCompleted)
            }
            .frame(width: hitTarget, height: hitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isCompleted ? "标记为未完成" : "标记为已完成")
    }
}

/// 自动换行的流式标签布局，用于多行课程选择和快捷截止时间胶囊。
struct ScheduleFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 8

    struct CacheData {
        var rows: [[LayoutSubview]] = []
        var rowHeights: [CGFloat] = []
        var totalHeight: CGFloat = 0
        var lastWidth: CGFloat = -1
    }

    func makeCache(subviews: Subviews) -> CacheData {
        CacheData()
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout CacheData
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let layout = computeRows(maxWidth: maxWidth, subviews: subviews)
        cache = layout
        let width: CGFloat
        if let proposed = proposal.width, proposed.isFinite {
            width = proposed
        } else {
            width = layout.rows.map { row in
                let itemsWidth = row.reduce(CGFloat(0)) { $0 + $1.sizeThatFits(.unspecified).width }
                let spaces = CGFloat(max(0, row.count - 1)) * horizontalSpacing
                return itemsWidth + spaces
            }.max() ?? 0
        }
        return CGSize(width: width, height: layout.totalHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout CacheData
    ) {
        let layout = abs(cache.lastWidth - bounds.width) < 0.5
            ? cache
            : computeRows(maxWidth: bounds.width, subviews: subviews)

        var y = bounds.minY
        for (rowIndex, row) in layout.rows.enumerated() {
            let rowHeight = layout.rowHeights[rowIndex]
            var x = bounds.minX
            for subview in row {
                let itemSize = subview.sizeThatFits(
                    ProposedViewSize(width: bounds.width, height: rowHeight)
                )
                let yOffset = (rowHeight - itemSize.height) / 2
                subview.place(
                    at: CGPoint(x: x, y: y + yOffset),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: itemSize.width, height: itemSize.height)
                )
                x += itemSize.width + horizontalSpacing
            }
            y += rowHeight + verticalSpacing
        }
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> CacheData {
        var rows: [[LayoutSubview]] = []
        var rowHeights: [CGFloat] = []
        var currentRow: [LayoutSubview] = []
        var currentWidth: CGFloat = 0
        var currentRowHeight: CGFloat = 0

        for subview in subviews {
            let itemSize = subview.sizeThatFits(.unspecified)
            let itemWidth = min(itemSize.width, maxWidth)
            let neededWidth = currentRow.isEmpty ? itemWidth : currentWidth + horizontalSpacing + itemWidth

            if !currentRow.isEmpty && neededWidth > maxWidth {
                rows.append(currentRow)
                rowHeights.append(currentRowHeight)
                currentRow = [subview]
                currentWidth = itemWidth
                currentRowHeight = itemSize.height
            } else {
                currentRow.append(subview)
                currentWidth = neededWidth
                currentRowHeight = max(currentRowHeight, itemSize.height)
            }
        }

        if !currentRow.isEmpty {
            rows.append(currentRow)
            rowHeights.append(currentRowHeight)
        }

        let totalHeight = rowHeights.reduce(0, +) + CGFloat(max(0, rowHeights.count - 1)) * verticalSpacing
        return CacheData(rows: rows, rowHeights: rowHeights, totalHeight: totalHeight, lastWidth: maxWidth)
    }
}

/// 首页近期待办、课表页与日程页共用的快捷添加菜单项
struct CampusQuickAddMenuContent: View {
    let canEditTimetable: Bool
    let onAddHomework: () -> Void
    let onAddEvent: () -> Void
    let onAddManualCourse: () -> Void
    let onAIImportCourses: () -> Void

    var body: some View {
        Button(action: onAddHomework) {
            Label("添加作业 / 待办", systemImage: "checklist")
        }
        Button(action: onAddEvent) {
            Label("添加日程", systemImage: "calendar.badge.plus")
        }
        if canEditTimetable {
            Button(action: onAddManualCourse) {
                Label("手动添加课程", systemImage: "book.closed")
            }
            Button(action: onAIImportCourses) {
                Label("AI 批量导入课程", systemImage: "sparkles")
            }
        }
    }
}
