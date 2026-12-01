import SwiftUI

/// 通用的点选式教学周网格选择器，供个人课表添加/修改/移除与外校手动课表共用。
struct WeekGridSelector: View {
    @Binding var selectedWeeks: Set<Int>
    /// nil 表示自由选择 1...30 周（默认展示 1...20 周可展开）；非 nil 表示仅展示并允许选择这些上课周
    var availableWeeks: [Int]? = nil
    /// 用于「仅第 N 周」「本周及后续」快捷预设的参考周
    var referenceWeek: Int = 1

    @State private var showExtendedWeeks = false

    private var displayedWeeks: [Int] {
        if let availableWeeks {
            return Array(Set(availableWeeks.filter { TimetableDates.weeks.contains($0) })).sorted()
        }
        let maxWeek = (showExtendedWeeks || (selectedWeeks.max() ?? 0) > 20) ? 30 : 20
        return Array(1...maxWeek)
    }

    private var clampedReferenceWeek: Int {
        min(max(referenceWeek, TimetableDates.weeks.lowerBound), TimetableDates.weeks.upperBound)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            presetBar

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(displayedWeeks, id: \.self) { week in
                    let on = selectedWeeks.contains(week)
                    Button {
                        if on {
                            selectedWeeks.remove(week)
                        } else {
                            selectedWeeks.insert(week)
                        }
                    } label: {
                        Text("\(week)")
                            .font(.subheadline.monospacedDigit().weight(on ? .semibold : .regular))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                on ? Color.accentColor : Color(.tertiarySystemFill),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .foregroundStyle(on ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("第 \(week) 周")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)

            if availableWeeks == nil && !showExtendedWeeks && (selectedWeeks.max() ?? 0) <= 20 {
                Button("展开至第 30 周") {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showExtendedWeeks = true
                    }
                }
                .font(.footnote)
            }
        }
    }

    @ViewBuilder
    private var presetBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let available = availableWeeks {
                    let sorted = Array(Set(available.filter { TimetableDates.weeks.contains($0) })).sorted()
                    let upcoming = sorted.filter { $0 >= clampedReferenceWeek }
                    if sorted.contains(clampedReferenceWeek) {
                        presetChip("仅第\(clampedReferenceWeek)周") {
                            selectedWeeks = [clampedReferenceWeek]
                        }
                    }
                    if upcoming.count > 1 {
                        presetChip("本周及后续") {
                            selectedWeeks = Set(upcoming)
                        }
                    }
                    if sorted.count > 1 {
                        presetChip("全部上课周") {
                            selectedWeeks = Set(sorted)
                        }
                        presetChip("单周") {
                            selectedWeeks = Set(sorted.filter { $0 % 2 == 1 })
                        }
                        presetChip("双周") {
                            selectedWeeks = Set(sorted.filter { $0 % 2 == 0 })
                        }
                    }
                    if !selectedWeeks.isEmpty {
                        presetChip("清空") {
                            selectedWeeks = []
                        }
                    }
                } else {
                    presetChip("1-16周") { selectedWeeks = Set(1...16) }
                    presetChip("1-18周") { selectedWeeks = Set(1...18) }
                    presetChip("单周") { selectedWeeks = Set(stride(from: 1, through: 16, by: 2)) }
                    presetChip("双周") { selectedWeeks = Set(stride(from: 2, through: 16, by: 2)) }
                    presetChip("仅第\(clampedReferenceWeek)周") { selectedWeeks = [clampedReferenceWeek] }
                    presetChip("清空") { selectedWeeks = [] }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func presetChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(.tertiarySystemFill), in: Capsule())
            .buttonStyle(.plain)
    }
}
