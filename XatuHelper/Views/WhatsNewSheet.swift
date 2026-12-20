import SwiftUI

struct WhatsNewHighlight: Identifiable, Equatable {
    let id: String
    let systemImage: String
    let color: Color
    let title: String
    let detail: String
}

struct WhatsNewChangelogSection: Identifiable, Equatable {
    let id: String
    let title: String
    let badgeColor: Color
    let systemImage: String
    let items: [String]
}

struct WhatsNewRelease: Equatable {
    let version: String
    let title: String
    let highlights: [WhatsNewHighlight]
    let changelogSections: [WhatsNewChangelogSection]

    static let current = WhatsNewRelease(
        version: "1.2.1",
        title: "XATune 1.2.1 新功能",
        highlights: [
            WhatsNewHighlight(
                id: "schedule-todo",
                systemImage: "calendar.badge.clock",
                color: .blue,
                title: "每日日程与待办看板",
                detail: "新增每日日程时间轴与待办看板，支持将待办写入提醒事项、日程写入系统日历。"
            ),
            WhatsNewHighlight(
                id: "reminders-widgets",
                systemImage: "bell.badge.fill",
                color: .orange,
                title: "通知提醒与桌面小组件",
                detail: "新增日程/待办通知提醒与待办桌面小组件，重要安排不再遗漏。"
            ),
            WhatsNewHighlight(
                id: "chaoxing-sync",
                systemImage: "arrow.triangle.2.circlepath",
                color: .teal,
                title: "超星学习通同步",
                detail: "支持同步学习通作业、考试、任务点、分组任务及讨论，并自动整合至日程/待办。"
            )
        ],
        changelogSections: [
            WhatsNewChangelogSection(
                id: "added",
                title: "新增",
                badgeColor: .blue,
                systemImage: "sparkles",
                items: [
                    "每日日程时间轴与待办看板并支持将待办写入提醒事项、日程写入系统日历。",
                    "日程/待办通知提醒与待办桌面小组件。",
                    "超星学习通同步，支持同步学习通作业、考试、任务点、分组任务及讨论，并自动整合至日程/待办。"
                ]
            ),
            WhatsNewChangelogSection(
                id: "improved",
                title: "优化",
                badgeColor: .green,
                systemImage: "slider.horizontal.3",
                items: [
                    "线上/手动考试管理：支持添加自定义考试与线上考试，并在考试页切换显示线上考试。",
                    "向独立课表（非本校）用户开放日程、待办及线上/手动考试功能。",
                    "在校园网页浏览页工具栏关闭按钮旁新增返回按钮。",
                    "重设计多个页面布局。"
                ]
            ),
            WhatsNewChangelogSection(
                id: "fixed",
                title: "修复",
                badgeColor: .orange,
                systemImage: "wrench.and.screwdriver.fill",
                items: [
                    "学期隔离与课表显示：首页课表隔离到当前登录学生学期并优化匹配逻辑；“回到现在”自动切回当前学期学生课表。"
                ]
            )
        ]
    )
}

enum WhatsNewStore {
    static let lastSeenVersionKey = "whatsNew.lastSeenVersion"

    static var currentAppVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    static func shouldPresent(
        currentVersion: String = currentAppVersion,
        lastSeenVersion: String? = UserDefaults.standard.string(forKey: lastSeenVersionKey),
        release: WhatsNewRelease = .current
    ) -> Bool {
        guard currentVersion == release.version else { return false }
        return lastSeenVersion != release.version
    }

    static func markSeen(version: String = WhatsNewRelease.current.version) {
        UserDefaults.standard.set(version, forKey: lastSeenVersionKey)
    }
}

struct WhatsNewSheet: View {
    let release: WhatsNewRelease
    var onContinue: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @State private var showsFullChangelog = false
    @State private var showsSupport = false

    init(release: WhatsNewRelease = .current, onContinue: @escaping () -> Void) {
        self.release = release
        self.onContinue = onContinue
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 36) {
                        Text(release.title)
                            .font(.largeTitle.bold())
                            .multilineTextAlignment(.center)
                            .padding(.top, 52)
                            .padding(.horizontal, 28)
                            .accessibilityAddTraits(.isHeader)

                        VStack(alignment: .leading, spacing: 26) {
                            ForEach(release.highlights) { item in
                                HStack(alignment: .top, spacing: 18) {
                                    Image(systemName: item.systemImage)
                                        .font(.system(size: 26, weight: .semibold))
                                        .foregroundStyle(item.color.gradient)
                                        .frame(width: 44, height: 44)
                                        .accessibilityHidden(true)

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.title)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        Text(item.detail)
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                        .padding(.horizontal, 28)
                        .frame(maxWidth: 520)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 32)
                }

                VStack(spacing: 14) {
                    HStack(spacing: 12) {
                        Button {
                            showsFullChangelog = true
                        } label: {
                            Label("完整日志", systemImage: "list.bullet.rectangle.portrait")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                        .tint(.blue)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        Button {
                            showsSupport = true
                        } label: {
                            Label("赞助支持", systemImage: "heart.fill")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                        .tint(.pink)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Button {
                        onContinue()
                        dismiss()
                    } label: {
                        Text("继续")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                    .controlSize(.large)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .padding(.horizontal, 24)
                .padding(.top, 14)
                .padding(.bottom, 22)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
                .background(
                    Color(colorScheme == .dark ? .secondarySystemBackground : .systemBackground)
                        .opacity(0.96)
                        .ignoresSafeArea(edges: .bottom)
                )
            }
            .background(Color(.systemBackground))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showsFullChangelog) {
                WhatsNewFullChangelogView(release: release)
            }
            .navigationDestination(isPresented: $showsSupport) {
                SupportView()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

struct WhatsNewFullChangelogView: View {
    let release: WhatsNewRelease

    var body: some View {
        List {
            ForEach(release.changelogSections) { section in
                Section {
                    ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .top, spacing: 10) {
                            Circle()
                                .fill(section.badgeColor)
                                .frame(width: 6, height: 6)
                                .padding(.top, 7)
                                .accessibilityHidden(true)

                            Text(item)
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    Label {
                        Text(section.title)
                    } icon: {
                        Image(systemName: section.systemImage)
                            .foregroundStyle(section.badgeColor)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("\(release.version) 完整日志")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("XATune 1.2.1 新功能") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            WhatsNewSheet(onContinue: {})
        }
}
