import SwiftUI

struct WatchExamsTab: View {
    let snapshot: WatchSnapshot
    let now: Date

    var body: some View {
        let exams = snapshot.upcomingExams(at: now)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if exams.isEmpty {
                        WatchEmptyStateCard(
                            icon: "pencil.and.list.clipboard",
                            tint: WatchPalette.exam,
                            title: snapshot.isStandalone || snapshot.isGraduate ? "暂无考试安排" : (snapshot.examsUpdatedAt == nil ? "考试尚未同步" : "暂无考试安排"),
                            subtitle: snapshot.isStandalone || snapshot.isGraduate
                                ? "可在 iPhone 添加自定义考试或同步线上考试"
                                : "在 iPhone 加载考试安排后自动同步"
                        )
                    } else {
                        ForEach(exams) { exam in
                            examCard(exam)
                        }
                    }

                    WatchSyncFooter(
                        title: snapshot.isStandalone || snapshot.isGraduate ? "手机同步" : "考试更新",
                        date: snapshot.isStandalone || snapshot.isGraduate ? snapshot.generatedAt : snapshot.examsUpdatedAt
                    )
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
            }
            .navigationTitle("考试")
            .toolbarTitleDisplayMode(.inline)
            .watchAmbientBackground(WatchPalette.exam)
        }
    }

    private func examCard(_ exam: WatchSnapshot.Exam) -> some View {
        let days = WatchSnapshot.days(from: now, to: exam.start)
        let countdownText = days <= 0 ? "今天考试" : "还有 \(days) 天"
        let tint: Color = days <= 0 ? .red : WatchPalette.exam

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                WatchStatusPill(text: countdownText, tint: tint)
                if exam.isOnline == true {
                    WatchStatusPill(text: "线上", tint: .teal)
                } else if exam.isCustom == true {
                    WatchStatusPill(text: "自定义", tint: .blue)
                }
                Spacer(minLength: 0)
            }

            Text(exam.name)
                .font(.headline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 3) {
                Label(
                    WatchSnapshot.format(exam.start, "M月d日 EEE") + (exam.time.isEmpty ? "" : " · \(exam.time)"),
                    systemImage: "clock"
                )
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    Label(exam.displayRoom, systemImage: "location.fill")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let seat = exam.displaySeat {
                        Text("座位 \(seat)")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(tint)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(tint.opacity(0.18), in: Capsule())
                    }
                }

                if !exam.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(exam.note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .watchCard(tint: tint, cornerRadius: 16, emphasis: days <= 3 ? 0.24 : 0.16)
    }
}

struct WatchElectricityTab: View {
    let snapshot: WatchSnapshot

    var body: some View {
        let isLow = snapshot.isLowBalance
        let tint: Color = isLow ? .orange : Color(red: 0.92, green: 0.56, blue: 0.10)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 4) {
                            Image(systemName: "bolt.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(tint)
                            Text(snapshot.electricityBalanceLabel)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 4)
                            if isLow {
                                WatchStatusPill(text: "偏低", tint: .red, systemImage: "exclamationmark.triangle.fill")
                            }
                        }

                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(snapshot.balance ?? "—")
                                .font(.system(size: 40, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(isLow ? .orange : .primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                            Text(snapshot.resolvedBalanceUnit)
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(tint)
                        }

                        if let room = snapshot.roomName, !room.isEmpty {
                            Label(room, systemImage: "house.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        } else {
                            Text("请在手机端绑定宿舍")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(13)
                    .watchCard(tint: tint, cornerRadius: 16, emphasis: isLow ? 0.26 : 0.18)

                    WatchSyncFooter(title: "手机查询", date: snapshot.balanceUpdatedAt)

                    Text("余额由 iPhone 查询后同步")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
            }
            .navigationTitle("电费")
            .toolbarTitleDisplayMode(.inline)
            .watchAmbientBackground(tint)
        }
    }
}

struct WatchHolidayTab: View {
    let snapshot: WatchSnapshot
    let now: Date

    private var upcomingHolidays: [WatchSnapshot.Holiday] {
        let today = WatchSnapshot.campusCalendar.startOfDay(for: now)
        return snapshot.holidays.filter { $0.date >= today }.sorted { $0.date < $1.date }
    }

    private func iconName(for title: String) -> String {
        if title.contains("寒假") { return "snowflake" }
        if title.contains("暑假") { return "sun.max.fill" }
        return "calendar"
    }

    var body: some View {
        let list = upcomingHolidays

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let primary = list.first {
                        let days = WatchSnapshot.days(from: now, to: primary.date)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 5) {
                                Image(systemName: iconName(for: primary.title))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(WatchPalette.holiday)
                                Text(primary.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }

                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(days == 0 ? "今天" : "\(days)")
                                    .font(.system(size: 46, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.55)
                                if days > 0 {
                                    Text("天后")
                                        .font(.callout.weight(.semibold))
                                        .foregroundStyle(WatchPalette.holiday)
                                }
                            }

                            Text(WatchSnapshot.format(primary.date, "yyyy年M月d日"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(13)
                        .watchCard(tint: WatchPalette.holiday, cornerRadius: 16, emphasis: 0.22)

                        if list.count > 1 {
                            WatchSectionHeader(title: "后续节点", systemImage: "calendar", tint: WatchPalette.holiday)
                            ForEach(list.dropFirst().prefix(3)) { holiday in
                                let offset = WatchSnapshot.days(from: now, to: holiday.date)
                                HStack {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(holiday.title)
                                            .font(.caption.weight(.semibold))
                                        Text(WatchSnapshot.format(holiday.date, "M月d日"))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 4)
                                    Text("\(offset) 天")
                                        .font(.caption2.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(WatchPalette.holiday)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8)
                                .watchCard(cornerRadius: 14, emphasis: 0.08)
                            }
                        }
                    } else {
                        WatchEmptyStateCard(
                            icon: "calendar.badge.exclamationmark",
                            tint: WatchPalette.holiday,
                            title: "暂无假期日期",
                            subtitle: "请在手机端打开校历并更新"
                        )
                    }

                    WatchSyncFooter(title: "手机同步", date: snapshot.generatedAt)
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 8)
            }
            .navigationTitle("假期")
            .toolbarTitleDisplayMode(.inline)
            .watchAmbientBackground(WatchPalette.holiday)
        }
    }
}
