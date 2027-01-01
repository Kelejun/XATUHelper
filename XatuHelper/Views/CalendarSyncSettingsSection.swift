import SwiftUI
import UIKit

struct CalendarSyncSettingsSection: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @AppStorage(CalendarSyncSettings.enabledKey) private var enabled = false
    @AppStorage(CalendarSyncSettings.layoutKey) private var layoutRaw = CalendarSyncLayout.combined.rawValue
    @AppStorage(CalendarSyncSettings.includeCoursesKey) private var includeCourses = true
    @AppStorage(CalendarSyncSettings.includeExamsKey) private var includeExams = true
    @AppStorage(CalendarSyncSettings.includeScheduleItemsKey) private var includeScheduleItems = true

    @State private var authStatus = CalendarSyncService.authorizationStatus()
    @State private var busy = false
    @State private var showsPermissionAlert = false
    @State private var showsDisableConfirm = false
    @State private var removalError: String?

    private var layout: CalendarSyncLayout {
        CalendarSyncLayout(rawValue: layoutRaw) ?? .combined
    }

    private var isTimetableEnabled: Bool {
        enabled && (includeCourses || includeExams)
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { isTimetableEnabled },
            set: { target in
                guard target != isTimetableEnabled, !busy else { return }
                if target {
                    enableSync()
                } else {
                    requestDisableTimetable()
                }
            }
        )
    }

    private var layoutBinding: Binding<CalendarSyncLayout> {
        Binding(
            get: { layout },
            set: { newValue in
                guard newValue.rawValue != layoutRaw else { return }
                layoutRaw = newValue.rawValue
                Task { await app.syncCalendarIfNeeded() }
            }
        )
    }

    private var coursesBinding: Binding<Bool> {
        Binding(
            get: { includeCourses },
            set: { newValue in
                guard newValue != includeCourses, !busy else { return }
                if !newValue && !includeExams {
                    requestDisableTimetable()
                    return
                }
                includeCourses = newValue
                Task { await app.syncCalendarIfNeeded() }
            }
        )
    }

    private var examsBinding: Binding<Bool> {
        Binding(
            get: { includeExams },
            set: { newValue in
                guard newValue != includeExams, !busy else { return }
                if !newValue && !includeCourses {
                    requestDisableTimetable()
                    return
                }
                includeExams = newValue
                Task { await app.syncCalendarIfNeeded() }
            }
        )
    }

    var asCard = false

    @ViewBuilder
    private var innerContent: some View {
        Toggle("把课程与考试写入系统日历日程", isOn: enabledBinding)
            .disabled(busy)
        if isTimetableEnabled {
            HStack(spacing: 12) {
                Text("日历方式")
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 8)
                Menu {
                    Picker("日历方式", selection: layoutBinding) {
                        ForEach(CalendarSyncLayout.allCases, id: \.self) { option in
                            Text(option.label).tag(option)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(layout.label)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .allowsTightening(true)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(Color.accentColor)
                    .fixedSize(horizontal: true, vertical: false)
                }
                .accessibilityLabel("日历方式")
                .accessibilityValue(layout.label)
            }
            .disabled(busy || app.calendarSyncing)

            Toggle("写入课程", isOn: coursesBinding)
                .disabled(busy || app.calendarSyncing)
            Toggle("写入考试", isOn: examsBinding)
                .disabled(busy || app.calendarSyncing)

            if authStatus != .fullAccess {
                Button("前往系统设置开启日历权限") {
                    openSystemSettings()
                }
            } else {
                Button {
                    Task { await app.syncCalendarIfNeeded() }
                } label: {
                    HStack {
                        Text("立即更新日历")
                        Spacer()
                        if app.calendarSyncing {
                            ProgressView()
                        }
                    }
                }
                .disabled(busy || app.calendarSyncing)
            }
        }
    }

    var body: some View {
        Group {
            if asCard {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(systemName: "calendar.badge.plus", tint: .blue, title: "把课程与考试写入系统日历日程", showsChevron: false)
                        innerContent
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(tint: .blue, tintStrength: 0.06, cornerRadius: XRadius.card)
                    if let footerText {
                        Text(footerText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                    }
                }
            } else {
                Section {
                    innerContent
                } header: {
                    Text("把课程与考试写入系统日历日程")
                } footer: {
                    if let footerText {
                        Text(footerText)
                    }
                }
            }
        }
        .onAppear {
            refreshAuthorization(syncIfRecovered: false)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshAuthorization(syncIfRecovered: true)
            }
        }
        .alert("需要系统日历权限", isPresented: $showsPermissionAlert) {
            Button("前往设置") { openSystemSettings() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("请在系统设置中允许 XATune 完全访问日历，以便写入和自动更新课程、考试与日程安排。")
        }
        .alert("关闭写入系统日历日程", isPresented: $showsDisableConfirm) {
            Button("移除日历并关闭", role: .destructive) {
                disableSync(removeCalendars: true)
            }
            Button("保留日历并关闭") {
                disableSync(removeCalendars: false)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("是否同时移除 XATune 创建的日历和日程？")
        }
        .alert("移除日历失败", isPresented: Binding(
            get: { removalError != nil },
            set: { if !$0 { removalError = nil } }
        )) {
            Button("好", role: .cancel) { removalError = nil }
        } message: {
            Text(removalError ?? "")
        }
    }

    private var footerText: String? {
        guard isTimetableEnabled else { return nil }
        if authStatus != .fullAccess {
            return "未获得系统日历的完全访问权限，开启后才会同步。"
        }
        if let error = app.calendarSyncError, !error.isEmpty {
            return error
        }
        if let syncedAt = app.calendarLastSyncedAt {
            return "上次更新：\(syncedAt.formatted(date: .abbreviated, time: .shortened))"
        }
        return nil
    }

    private func enableSync() {
        busy = true
        Task {
            let status = CalendarSyncService.authorizationStatus()
            let allowed: Bool
            switch status {
            case .fullAccess:
                allowed = true
            case .notDetermined:
                allowed = await CalendarSyncService.requestFullAccess()
            case .denied:
                allowed = false
            }
            authStatus = CalendarSyncService.authorizationStatus()
            if allowed {
                if !enabled {
                    includeScheduleItems = false
                }
                if !includeCourses && !includeExams {
                    includeCourses = true
                    includeExams = true
                }
                enabled = true
                busy = false
                await app.syncCalendarIfNeeded()
            } else {
                busy = false
                showsPermissionAlert = true
            }
        }
    }

    private func requestDisableTimetable() {
        if includeScheduleItems && enabled {
            includeCourses = false
            includeExams = false
            Task { await app.syncCalendarIfNeeded() }
            return
        }
        busy = true
        Task {
            let hasCalendars = await CalendarSyncService.hasManagedCalendars()
            busy = false
            if hasCalendars {
                showsDisableConfirm = true
            } else {
                enabled = false
            }
        }
    }

    private func disableSync(removeCalendars: Bool) {
        enabled = false
        guard removeCalendars else { return }
        busy = true
        Task {
            let error = await app.removeManagedCalendars()
            busy = false
            if let error {
                removalError = error
            }
        }
    }

    private func refreshAuthorization(syncIfRecovered: Bool) {
        let previous = authStatus
        let current = CalendarSyncService.authorizationStatus()
        authStatus = current
        if syncIfRecovered, enabled, previous != .fullAccess, current == .fullAccess {
            Task { await app.syncCalendarIfNeeded() }
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

struct ScheduleCalendarSyncSettingsSection: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @AppStorage(CalendarSyncSettings.enabledKey) private var enabled = false
    @AppStorage(CalendarSyncSettings.includeCoursesKey) private var includeCourses = true
    @AppStorage(CalendarSyncSettings.includeExamsKey) private var includeExams = true
    @AppStorage(CalendarSyncSettings.includeScheduleItemsKey) private var includeScheduleItems = true

    @State private var authStatus = CalendarSyncService.authorizationStatus()
    @State private var busy = false
    @State private var showsPermissionAlert = false
    @State private var showsDisableConfirm = false
    @State private var removalError: String?

    private var isScheduleSyncEnabled: Bool {
        enabled && includeScheduleItems
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { isScheduleSyncEnabled },
            set: { target in
                guard target != isScheduleSyncEnabled, !busy else { return }
                if target {
                    enableSync()
                } else {
                    requestDisable()
                }
            }
        )
    }

    var asCard = false

    @ViewBuilder
    private var innerContent: some View {
        Toggle("把日程写入系统日历日程", isOn: enabledBinding)
            .disabled(busy)
        if isScheduleSyncEnabled {
            if authStatus != .fullAccess {
                Button("前往系统设置开启日历权限") {
                    openSystemSettings()
                }
            } else {
                Button {
                    Task { await app.syncCalendarIfNeeded() }
                } label: {
                    HStack {
                        Text("立即更新日历")
                        Spacer()
                        if app.calendarSyncing {
                            ProgressView()
                        }
                    }
                }
                .disabled(busy || app.calendarSyncing)
            }
        }
    }

    var body: some View {
        Group {
            if asCard {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(systemName: "calendar.badge.plus", tint: .teal, title: "把日程写入系统日历日程", showsChevron: false)
                        innerContent
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(tint: .teal, tintStrength: 0.06, cornerRadius: XRadius.card)
                    if let footerText {
                        Text(footerText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                    }
                }
            } else {
                Section {
                    innerContent
                } header: {
                    Text("把日程写入系统日历日程")
                } footer: {
                    if let footerText {
                        Text(footerText)
                    }
                }
            }
        }
        .onAppear {
            refreshAuthorization(syncIfRecovered: false)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshAuthorization(syncIfRecovered: true)
            }
        }
        .alert("需要系统日历权限", isPresented: $showsPermissionAlert) {
            Button("前往设置") { openSystemSettings() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("请在系统设置中允许 XATune 完全访问日历，以便写入和自动更新日程安排。")
        }
        .alert("关闭写入系统日历日程", isPresented: $showsDisableConfirm) {
            Button("移除日历并关闭", role: .destructive) {
                disableSync(removeCalendars: true)
            }
            Button("保留日历并关闭") {
                disableSync(removeCalendars: false)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("是否同时移除 XATune 创建的日历和日程？")
        }
        .alert("移除日历失败", isPresented: Binding(
            get: { removalError != nil },
            set: { if !$0 { removalError = nil } }
        )) {
            Button("好", role: .cancel) { removalError = nil }
        } message: {
            Text(removalError ?? "")
        }
    }

    private var footerText: String? {
        guard isScheduleSyncEnabled else { return nil }
        if authStatus != .fullAccess {
            return "未获得系统日历的完全访问权限，开启后才会同步。"
        }
        if let error = app.calendarSyncError, !error.isEmpty {
            return error
        }
        if let syncedAt = app.calendarLastSyncedAt {
            return "上次更新：\(syncedAt.formatted(date: .abbreviated, time: .shortened))"
        }
        return nil
    }

    private func enableSync() {
        busy = true
        Task {
            let status = CalendarSyncService.authorizationStatus()
            let allowed: Bool
            switch status {
            case .fullAccess:
                allowed = true
            case .notDetermined:
                allowed = await CalendarSyncService.requestFullAccess()
            case .denied:
                allowed = false
            }
            authStatus = CalendarSyncService.authorizationStatus()
            if allowed {
                if !enabled {
                    includeCourses = false
                    includeExams = false
                }
                includeScheduleItems = true
                enabled = true
                busy = false
                await app.syncCalendarIfNeeded()
            } else {
                busy = false
                showsPermissionAlert = true
            }
        }
    }

    private func requestDisable() {
        if enabled && (includeCourses || includeExams) {
            includeScheduleItems = false
            Task { await app.syncCalendarIfNeeded() }
            return
        }
        busy = true
        Task {
            let hasCalendars = await CalendarSyncService.hasManagedCalendars()
            busy = false
            if hasCalendars {
                showsDisableConfirm = true
            } else {
                enabled = false
            }
        }
    }

    private func disableSync(removeCalendars: Bool) {
        enabled = false
        guard removeCalendars else { return }
        busy = true
        Task {
            let error = await app.removeManagedCalendars()
            busy = false
            if let error {
                removalError = error
            }
        }
    }

    private func refreshAuthorization(syncIfRecovered: Bool) {
        let previous = authStatus
        let current = CalendarSyncService.authorizationStatus()
        authStatus = current
        if syncIfRecovered, enabled, previous != .fullAccess, current == .fullAccess {
            Task { await app.syncCalendarIfNeeded() }
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

struct ReminderSyncSettingsSection: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @AppStorage(ReminderSyncSettings.enabledKey) private var enabled = false

    @State private var authStatus = ReminderSyncService.authorizationStatus()
    @State private var busy = false
    @State private var showsPermissionAlert = false
    @State private var showsDisableConfirm = false
    @State private var removalError: String?

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { enabled },
            set: { target in
                guard target != enabled, !busy else { return }
                if target {
                    enableSync()
                } else {
                    requestDisable()
                }
            }
        )
    }

    var asCard = false

    @ViewBuilder
    private var innerContent: some View {
        Toggle("待办写入系统提醒事项", isOn: enabledBinding)
            .disabled(busy)
        if enabled {
            if authStatus != .fullAccess {
                Button("前往系统设置开启提醒事项权限") {
                    openSystemSettings()
                }
            } else {
                Button {
                    Task { await app.syncRemindersIfNeeded() }
                } label: {
                    HStack {
                        Text("立即更新提醒事项")
                        Spacer()
                        if app.reminderSyncing {
                            ProgressView()
                        }
                    }
                }
                .disabled(busy || app.reminderSyncing)
            }
        }
    }

    var body: some View {
        Group {
            if asCard {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 12) {
                        XCardHeader(systemName: "checklist", tint: .orange, title: "写入系统提醒事项", showsChevron: false)
                        innerContent
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .xCard(tint: .orange, tintStrength: 0.06, cornerRadius: XRadius.card)
                    Text(footerText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                }
            } else {
                Section {
                    innerContent
                } header: {
                    Text("写入系统提醒事项")
                } footer: {
                    Text(footerText)
                }
            }
        }
        .onAppear {
            refreshAuthorization(syncIfRecovered: false)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refreshAuthorization(syncIfRecovered: true)
            }
        }
        .alert("需要系统提醒事项权限", isPresented: $showsPermissionAlert) {
            Button("前往设置") { openSystemSettings() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("请在系统设置中允许 XATune 完全访问提醒事项，以便写入和自动同步待办。")
        }
        .alert("关闭写入系统提醒事项", isPresented: $showsDisableConfirm) {
            Button("移除清单并关闭", role: .destructive) {
                disableSync(removeList: true)
            }
            Button("保留清单并关闭") {
                disableSync(removeList: false)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("是否同时移除 XATune 创建的提醒事项清单和待办？")
        }
        .alert("移除清单失败", isPresented: Binding(
            get: { removalError != nil },
            set: { if !$0 { removalError = nil } }
        )) {
            Button("好", role: .cancel) { removalError = nil }
        } message: {
            Text(removalError ?? "")
        }
    }

    private var footerText: String {
        guard enabled else {
            return "将作业、线上考试和学习任务等待办写入系统「提醒事项」中的 XATune 待办 清单，完成状态自动同步。"
        }
        if authStatus != .fullAccess {
            return "未获得系统提醒事项的完全访问权限，开启后才会同步。"
        }
        if let error = app.reminderSyncError, !error.isEmpty {
            return error
        }
        if let syncedAt = app.reminderLastSyncedAt {
            return "上次更新：\(syncedAt.formatted(date: .abbreviated, time: .shortened))"
        }
        return "将作业、线上考试和学习任务等待办写入系统「提醒事项」中的 XATune 待办 清单。"
    }

    private func enableSync() {
        busy = true
        Task {
            let status = ReminderSyncService.authorizationStatus()
            let allowed: Bool
            switch status {
            case .fullAccess:
                allowed = true
            case .notDetermined:
                allowed = await ReminderSyncService.requestFullAccess()
            case .denied:
                allowed = false
            }
            authStatus = ReminderSyncService.authorizationStatus()
            if allowed {
                enabled = true
                busy = false
                await app.syncRemindersIfNeeded()
            } else {
                busy = false
                showsPermissionAlert = true
            }
        }
    }

    private func requestDisable() {
        busy = true
        Task {
            let hasList = await ReminderSyncService.hasManagedList()
            busy = false
            if hasList {
                showsDisableConfirm = true
            } else {
                enabled = false
            }
        }
    }

    private func disableSync(removeList: Bool) {
        enabled = false
        guard removeList else { return }
        busy = true
        Task {
            let error = await app.removeManagedReminders()
            busy = false
            if let error {
                removalError = error
            }
        }
    }

    private func refreshAuthorization(syncIfRecovered: Bool) {
        let previous = authStatus
        let current = ReminderSyncService.authorizationStatus()
        authStatus = current
        if syncIfRecovered, enabled, previous != .fullAccess, current == .fullAccess {
            Task { await app.syncRemindersIfNeeded() }
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}
