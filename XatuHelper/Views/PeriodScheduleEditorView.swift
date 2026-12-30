import SwiftUI

struct PeriodScheduleEditorView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var draft: PeriodScheduleConfig = PeriodScheduleConfig.standaloneDefault
    @State private var loaded = false

    @State private var firstStartDate = Self.timeDate(minutes: 8 * 60)
    @State private var classDuration = 45
    @State private var breakDuration = 10
    @State private var afternoonStartDate = Self.timeDate(minutes: 14 * 60)
    @State private var eveningStartDate = Self.timeDate(minutes: 19 * 60)
    @State private var generatorExpanded = false

    private static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "zh_CN")
        return cal
    }()

    private static func timeDate(minutes: Int) -> Date {
        let clamped = min(max(minutes, 0), 23 * 60 + 59)
        let today = calendar.startOfDay(for: Date())
        return calendar.date(byAdding: .minute, value: clamped, to: today) ?? today
    }

    private static func minutes(from date: Date) -> Int {
        let comp = calendar.dateComponents([.hour, .minute], from: date)
        return (comp.hour ?? 0) * 60 + (comp.minute ?? 0)
    }

    private func slotStartBinding(index: Int) -> Binding<Date> {
        Binding(
            get: {
                let hm = draft.slots[index].start
                return Self.timeDate(minutes: PeriodScheduleConfig.parseMinutes(hm) ?? 8 * 60)
            },
            set: { newDate in
                draft.slots[index].start = PeriodScheduleConfig.formatMinutes(Self.minutes(from: newDate))
            }
        )
    }

    private func slotEndBinding(index: Int) -> Binding<Date> {
        Binding(
            get: {
                let hm = draft.slots[index].end
                return Self.timeDate(minutes: PeriodScheduleConfig.parseMinutes(hm) ?? 8 * 60 + 45)
            },
            set: { newDate in
                draft.slots[index].end = PeriodScheduleConfig.formatMinutes(Self.minutes(from: newDate))
            }
        )
    }

    private var periodCountBinding: Binding<Int> {
        Binding(
            get: { draft.periodCount },
            set: { newCount in
                draft = draft.resized(to: newCount)
            }
        )
    }

    private var invalidSlots: [Int] {
        draft.slots.compactMap { slot in
            guard let start = PeriodScheduleConfig.parseMinutes(slot.start),
                  let end = PeriodScheduleConfig.parseMinutes(slot.end),
                  end > start else {
                return slot.period
            }
            return nil
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .blue, secondaryColor: .cyan, height: 160)

            Form {
            Section {
                Stepper(
                    "每天总节数：\(draft.periodCount) 节",
                    value: periodCountBinding,
                    in: PeriodScheduleConfig.minPeriodCount...PeriodScheduleConfig.maxPeriodCount
                )
            } footer: {
                Text("支持 6 至 16 节，修改后课表时间轴、小组件与提醒会自动对齐。")
            }

            Section {
                DisclosureGroup("按每节时长批量生成", isExpanded: $generatorExpanded) {
                    DatePicker("第 1 节开始", selection: $firstStartDate, displayedComponents: .hourAndMinute)
                    Stepper("每节时长：\(classDuration) 分钟", value: $classDuration, in: 30...60, step: 5)
                    Stepper("课间休息：\(breakDuration) 分钟", value: $breakDuration, in: 5...30, step: 5)
                    DatePicker("下午第 5 节起", selection: $afternoonStartDate, displayedComponents: .hourAndMinute)
                    DatePicker("晚上第 9 节起", selection: $eveningStartDate, displayedComponents: .hourAndMinute)
                    Button("按此规则生成 \(draft.periodCount) 节作息") {
                        draft = PeriodScheduleConfig.generated(
                            count: draft.periodCount,
                            firstStartMinutes: Self.minutes(from: firstStartDate),
                            classDuration: classDuration,
                            breakDuration: breakDuration,
                            lunchAfter: 4,
                            lunchStartMinutes: Self.minutes(from: afternoonStartDate),
                            eveningAfter: 8,
                            eveningStartMinutes: Self.minutes(from: eveningStartDate),
                            allowsJiaoSanEarly: false
                        )
                    }
                }
            } header: {
                Text("快速生成")
            }

            Section {
                ForEach(draft.slots.indices, id: \.self) { index in
                    let period = draft.slots[index].period
                    let isInvalid = invalidSlots.contains(period)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            Text("第 \(period) 节")
                                .font(.subheadline.weight(.medium))
                                .frame(width: 56, alignment: .leading)
                            Spacer(minLength: 4)
                            DatePicker(
                                "第 \(period) 节开始",
                                selection: slotStartBinding(index: index),
                                displayedComponents: .hourAndMinute
                            )
                            .labelsHidden()
                            Text("—")
                                .foregroundStyle(.secondary)
                            DatePicker(
                                "第 \(period) 节结束",
                                selection: slotEndBinding(index: index),
                                displayedComponents: .hourAndMinute
                            )
                            .labelsHidden()
                        }
                        if isInvalid {
                            Text("结束时间需晚于开始时间")
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("每节时间")
            } footer: {
                if !invalidSlots.isEmpty {
                    Text("第 \(invalidSlots.map(String.init).joined(separator: "、")) 节的时间范围无效，请调整后再保存。")
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button("恢复默认作息") {
                    draft = PeriodScheduleConfig.standaloneDefault
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        }
        .navigationTitle("作息时间")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    app.updateStandalonePeriodSchedule(draft)
                    dismiss()
                }
                .disabled(!draft.hasValidRanges)
            }
        }
        .onAppear {
            if !loaded {
                draft = app.periodSchedule
                loaded = true
            }
        }
    }
}
