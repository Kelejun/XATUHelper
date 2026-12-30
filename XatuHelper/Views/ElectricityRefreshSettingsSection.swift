import SwiftUI
import UIKit

struct ElectricityRefreshSettingsSection: View {
    @EnvironmentObject var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(ElectricityRefreshSettings.automaticKey) private var automaticEnabled = true
    @AppStorage(ElectricityRefreshSettings.backgroundKey) private var backgroundEnabled = false
    @AppStorage(ElectricityRefreshSettings.exitReminderKey) private var exitReminderEnabled = false
    @AppStorage("showDiagnostics") private var showDiagnostics = false
    @State private var showsNotificationAlert = false
    @State private var backgroundUnavailable = false
    @State private var testingNotification = false
    @State private var notificationFeedback: String?
    var asCard = false

    @ViewBuilder
    private var innerContent: some View {
        Toggle("每日自动刷新电费余额", isOn: $automaticEnabled)
        if automaticEnabled {
            Toggle("后台自动刷新", isOn: $backgroundEnabled)
            if backgroundEnabled {
                Toggle("退出时提醒", isOn: $exitReminderEnabled)
                if showDiagnostics && exitReminderEnabled {
                    LabeledContent("最近退出回调", value: terminationCallbackText)
                        .font(.footnote)
                    if let status = BackgroundElectricityRefresh.lastExitNotificationStatus {
                        Text(status).font(.footnote).foregroundStyle(.secondary)
                    }
                    Button("发送测试通知（5 秒后）") {
                        Task { await testExitNotification() }
                    }
                    .disabled(testingNotification)
                    if let feedback = notificationFeedback {
                        Text(feedback).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let error = BackgroundElectricityRefresh.lastExitNotificationError {
                        Text("上次通知提交失败：\(error)")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if backgroundUnavailable {
                    Label("系统未允许后台 App 刷新", systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                    Button("打开系统设置") { openSystemSettings() }
                }
                if let error = app.backgroundElectricityScheduleError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var footerContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !automaticEnabled {
                Text("关闭后仅手动查询。")
            } else if backgroundEnabled {
                Text("每天零点后由系统择机后台刷新，失败后待下次打开 App 补查恢复；请勿上划关闭 App。")
                if exitReminderEnabled {
                    Text("退出提醒需通知权限，App 挂起后被划掉可能无法触发。")
                    if showDiagnostics {
                        Text("测试通知仅用于验证通知权限与投递。")
                    }
                }
            } else {
                Text("每天首次打开 App 时自动刷新并记录余额。")
            }
        }
    }

    var body: some View {
        Group {
            if asCard {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(systemName: "bolt.fill", tint: .orange, title: "电费", showsChevron: false)
                        innerContent
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(tint: .orange, tintStrength: 0.06, cornerRadius: XRadius.card)
                    footerContent
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                }
            } else {
                Section {
                    innerContent
                } header: {
                    Text("电费")
                } footer: {
                    footerContent
                }
            }
        }
        .onChange(of: automaticEnabled) { _, _ in updateSchedule() }
        .onChange(of: backgroundEnabled) { _, _ in updateSchedule() }
        .onChange(of: exitReminderEnabled) { _, enabled in
            if enabled {
                Task {
                    guard await NotificationService.requestAuthorization() else {
                        exitReminderEnabled = false
                        showsNotificationAlert = true
                        return
                    }
                }
            } else {
                BackgroundElectricityRefresh.clearExitReminder()
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            backgroundUnavailable = UIApplication.shared.backgroundRefreshStatus != .available
        }
        .alert("需要允许通知", isPresented: $showsNotificationAlert) {
            Button("打开系统设置") { openSystemSettings() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("请在系统设置中允许通知，以接收后台电费刷新退出提醒。")
        }
    }

    private var terminationCallbackText: String {
        guard let date = BackgroundElectricityRefresh.lastTerminationCallback else { return "未收到" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private func testExitNotification() async {
        testingNotification = true
        defer { testingNotification = false }
        guard await NotificationService.requestAuthorization() else {
            showsNotificationAlert = true
            return
        }
        guard ElectricityRefreshSettings.exitReminderEnabled else { return }
        do {
            try await BackgroundElectricityRefresh.scheduleTestNotification()
            notificationFeedback = "已安排，请切到后台等待 5 秒，确认是否收到通知。"
        } catch {
            notificationFeedback = "通知提交失败：\(error.localizedDescription)"
        }
    }

    private func updateSchedule() {
        app.scheduleBackgroundElectricityRefresh()
        if !ElectricityRefreshSettings.exitReminderEnabled {
            BackgroundElectricityRefresh.clearExitReminder()
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
