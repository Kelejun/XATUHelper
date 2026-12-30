import SwiftUI

/// 每天一条的余额存档，新的在上面。
struct ElectricityHistoryView: View {
    @EnvironmentObject var app: AppState

    private var grouped: [(month: String, records: [ElectricityRecord])] {
        let sorted = app.electricityHistory.sorted { $0.day > $1.day }
        var result: [(month: String, records: [ElectricityRecord])] = []

        for record in sorted {
            let month = String(record.day.prefix(7))
            if let last = result.last, last.month == month {
                result[result.count - 1].records.append(record)
            } else {
                result.append((month: month, records: [record]))
            }
        }
        return result
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()
            XAmbientTopGlow(
                color: .orange,
                secondaryColor: Color.orange.opacity(0.4),
                height: 180
            )

            ScrollView {
                LazyVStack(spacing: 14) {
                    if app.electricityHistory.isEmpty {
                        VStack(spacing: 12) {
                            XIconBadge(systemName: "bolt.slash.fill", tint: .orange, size: 52)
                            Text("还没有记录")
                                .font(.title3.weight(.semibold))
                            Text("选好宿舍后每天查一次余额，这里就会攒起来")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 28)
                        .xCard(cornerRadius: XRadius.card)
                    } else {
                        ForEach(grouped, id: \.month) { group in
                            VStack(alignment: .leading, spacing: 12) {
                                XCardHeader(
                                    systemName: "calendar",
                                    tint: .orange,
                                    title: group.month,
                                    trailing: "\(group.records.count) 条",
                                    showsChevron: false
                                )

                                VStack(spacing: 0) {
                                    ForEach(Array(group.records.enumerated()), id: \.element.id) { idx, record in
                                        if idx > 0 {
                                            Divider()
                                                .opacity(0.65)
                                                .padding(.vertical, 10)
                                        }
                                        row(record)
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 18)
                            .xCard(cornerRadius: XRadius.card)
                        }
                    }
                }
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
        }
        .navigationTitle("历史余额")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ record: ElectricityRecord) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(record.shortLabel)
                .monospacedDigit()

            Spacer(minLength: 8)

            if let usage = app.electricityUsage(on: record) {
                Text(usage >= 0
                     ? String(format: "%@ %.2f %@", app.isAmountElectricity ? "花" : "用", usage, app.electricityUnit)
                     : String(format: "增 %.2f %@", -usage, app.electricityUnit))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text("\(record.amountText) \(app.electricityUnit)")
                .monospacedDigit()
                .foregroundStyle(record.balance < 10 ? .orange : .primary)
        }
    }
}

#Preview {
    NavigationStack {
        ElectricityHistoryView()
            .environmentObject(AppState())
    }
}
