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

struct WhatsNewChangelogGroup: Identifiable, Equatable {
    let id: String
    let title: String
    let sections: [WhatsNewChangelogSection]
}

struct WhatsNewRelease: Equatable {
    let version: String
    let title: String
    let highlights: [WhatsNewHighlight]
    let changelogSections: [WhatsNewChangelogSection]
    let previousReleases: [WhatsNewChangelogGroup]

    static let current = WhatsNewRelease(
        version: "1.2.2",
        title: "XATune 1.2.2 新功能",
        highlights: [
            WhatsNewHighlight(
                id: "exam-fix-1.2.2",
                systemImage: "wrench.and.screwdriver.fill",
                color: .orange,
                title: "修复",
                detail: "初步修复 1.2.1 引入的线下考试信息丢失且刷新无法重新拉取，需要重新登录的问题。"
            ),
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
            ),
            WhatsNewHighlight(
                id: "external-schools",
                systemImage: "building.columns.fill",
                color: .indigo,
                title: "外校课表导入",
                detail: "无需 XATU 账号即可使用课表，支持 280+ 高校教务导入及 AI 识别导入。"
            ),
            WhatsNewHighlight(
                id: "graduate-support",
                systemImage: "graduationcap.fill",
                color: .purple,
                title: "研究生支持",
                detail: "现已支持研究生登录并适配相关功能，同时上线通知公告、图书馆、西工印迹与空教室。"
            )
        ],
        changelogSections: [
            WhatsNewChangelogSection(
                id: "1.2.2-fixed",
                title: "修复",
                badgeColor: .orange,
                systemImage: "wrench.and.screwdriver.fill",
                items: [
                    "初步修复 1.2.1 引入的线下考试信息丢失且刷新无法重新拉取，需要重新登录的问题。"
                ]
            )
        ],
        previousReleases: [
            WhatsNewChangelogGroup(
                id: "1.2.1",
                title: "1.2.1",
                sections: [
                    WhatsNewChangelogSection(
                        id: "1.2.1-added",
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
                        id: "1.2.1-improved",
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
                        id: "1.2.1-fixed",
                        title: "修复",
                        badgeColor: .orange,
                        systemImage: "wrench.and.screwdriver.fill",
                        items: [
                            "学期隔离与课表显示：首页课表隔离到当前登录学生学期并优化匹配逻辑；“回到现在”自动切回当前学期学生课表。"
                        ]
                    )
                ]
            ),
            WhatsNewChangelogGroup(
                id: "1.2.0",
                title: "1.2.0",
                sections: [
                    WhatsNewChangelogSection(
                        id: "1.2.0-added",
                        title: "新增",
                        badgeColor: .blue,
                        systemImage: "sparkles",
                        items: [
                            "现已支持研究生登录，并已适配相关功能，部分功能受限于本科生系统已隐藏。",
                            "外校学生无需 XATU 账号也能使用课表功能，支持通过各校教务系统登录页导入课表，已适配280+高校，未适配的高校亦支持 AI 识别导入。（教务适配基于 shiguang_warehouse 项目改进）",
                            "「通知公告」，聚合校内各学院与部门官网通知。",
                            "「图书馆」，可管理图书借阅情况，查图书信息等功能。",
                            "「西工印迹」，可快速查看二课项目、成绩。",
                            "「空教室」，可快速查询空闲教室。"
                        ]
                    ),
                    WhatsNewChangelogSection(
                        id: "1.2.0-improved",
                        title: "优化",
                        badgeColor: .green,
                        systemImage: "slider.horizontal.3",
                        items: [
                            "课表现在能显示月份。",
                            "课表二维码的分享逻辑。"
                        ]
                    )
                ]
            )
        ]
    )
}

enum WhatsNewStore {
    static let lastSeenCommitKey = "whatsNew.lastSeenCommit"

    static var currentAppVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    static var currentBuildIdentifier: String {
        let commit = BuildInfo.commit.trimmingCharacters(in: .whitespacesAndNewlines)
        if !commit.isEmpty && commit != "dev" {
            return commit
        }
        return currentAppVersion
    }

    static func shouldPresent(
        currentVersion: String = currentAppVersion,
        currentIdentifier: String = currentBuildIdentifier,
        lastSeenIdentifier: String? = UserDefaults.standard.string(forKey: lastSeenCommitKey),
        release: WhatsNewRelease = .current
    ) -> Bool {
        guard currentVersion == release.version else { return false }
        return lastSeenIdentifier != currentIdentifier
    }

    static func markSeen(identifier: String = currentBuildIdentifier) {
        UserDefaults.standard.set(identifier, forKey: lastSeenCommitKey)
    }
}

struct WhatsNewSheet: View {
    let release: WhatsNewRelease
    var onContinue: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showsFullChangelog = false
    @State private var showsSupport = false

    init(release: WhatsNewRelease = .current, onContinue: @escaping () -> Void) {
        self.release = release
        self.onContinue = onContinue
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    Text(release.title)
                        .font(.largeTitle.bold())
                        .multilineTextAlignment(.center)
                        .padding(.top, 10)
                        .padding(.horizontal, 28)
                        .accessibilityAddTraits(.isHeader)

                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(release.highlights) { item in
                            HStack(alignment: .top, spacing: 14) {
                                XIconBadge(systemName: item.systemImage, tint: item.color, size: 40)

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
                    .padding(18)
                    .xCard(cornerRadius: XRadius.card)
                    .padding(.horizontal, 20)
                    .frame(maxWidth: 520)
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 24)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            showsFullChangelog = true
                        } label: {
                            XGlassCapsule {
                                Label("完整日志", systemImage: "list.bullet.rectangle.portrait")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.blue)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                            }
                        }
                        .buttonStyle(XCardPressStyle())

                        Button {
                            showsSupport = true
                        } label: {
                            XGlassCapsule {
                                Label("赞助支持", systemImage: "heart.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.pink)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                            }
                        }
                        .buttonStyle(XCardPressStyle())
                    }

                    Button {
                        onContinue()
                        dismiss()
                    } label: {
                        Text("继续")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.08, green: 0.44, blue: 0.96),
                                        Color(red: 0.01, green: 0.33, blue: 0.84)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: Capsule()
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(XCardPressStyle())
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 16)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .background {
                ZStack {
                    Color(.systemGroupedBackground).ignoresSafeArea()
                    XAmbientTopGlow(color: .blue, secondaryColor: .indigo, height: 260)
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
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

    private func flatten(_ sections: [WhatsNewChangelogSection]) -> [(id: String, category: String, color: Color, text: String)] {
        sections.flatMap { section in
            section.items.enumerated().map { index, item in
                (id: "\(section.id)-\(index)", category: section.title, color: section.badgeColor, text: item)
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                changelogCard(title: release.version, sections: release.changelogSections, tint: .blue)

                ForEach(release.previousReleases) { group in
                    changelogCard(title: group.title, sections: group.sections, tint: .indigo)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 28)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground).ignoresSafeArea()
                XAmbientTopGlow(color: .blue, secondaryColor: .indigo, height: 180)
            }
        }
        .navigationTitle("完整日志")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func changelogCard(
        title: String,
        sections: [WhatsNewChangelogSection],
        tint: Color
    ) -> some View {
        let entries = flatten(sections)
        return VStack(alignment: .leading, spacing: 12) {
            XCardHeader(systemName: "tag.fill", tint: tint, title: title, showsChevron: false)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 {
                        Divider().opacity(0.65).padding(.vertical, 10)
                    }
                    Text("\(Text("\(entry.category)：").fontWeight(.semibold).foregroundStyle(entry.color))\(entry.text)")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(cornerRadius: XRadius.card)
    }
}

#Preview("XATune 1.2.2 新功能") {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            WhatsNewSheet(onContinue: {})
        }
}
