import AppIntents
import SwiftUI
import UIKit

struct SiriShortcutsSettingsView: View {
    @EnvironmentObject private var app: AppState
    @State private var previewDay: ScheduleDayOption = .tomorrow
    @State private var includeExams = true
    @State private var includeRemote = false

    private var previewSchedule: ShortcutDaySchedule? {
        guard let input = app.shortcutScheduleInput else { return nil }
        let now = Date()
        guard let target = try? previewDay.resolveDate(customDate: nil, now: now) else { return nil }
        return ShortcutDataReader.daySchedule(
            on: target,
            in: input,
            at: now,
            includeExams: includeExams,
            includeRemote: includeRemote
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            XAmbientTopGlow(color: .indigo, secondaryColor: .blue, height: 160)

            Form {
            Section {
                ShortcutsLink()
                    .shortcutsLinkStyle(.automatic)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 2)

                Button {
                    if let url = URL(string: "shortcuts://") {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("打开「快捷指令」App", systemImage: "square.stack.3d.up")
                }
            } footer: {
                Text("在系统「快捷指令」App 中可查看所有 XATune 指令，或通过「自动化」按时间、专注模式与操作按钮自动触发。")
            }

            Section("内置指令与 Siri 短语") {
                shortcutRow(
                    icon: "calendar",
                    tint: .blue,
                    title: "获取课表概览",
                    subtitle: "支持今天、明天或指定日期，返回是否有课、最早开始时间、第一节课节次与教室。",
                    phrase: "“用 XATune 查明天课表”"
                )
                shortcutRow(
                    icon: "clock",
                    tint: .teal,
                    title: "获取当前或下一节课",
                    subtitle: "返回正在上或接下来的一节课，含时间、教室、教师与倒计时分钟数。",
                    phrase: "“用 XATune 查下一节课”"
                )
                shortcutRow(
                    icon: "calendar.badge.clock",
                    tint: CampusFeatureColors.exam,
                    title: "获取下一场考试",
                    subtitle: "返回最近一场未结束考试的时间、考场、座位号与倒计时天数。",
                    phrase: "“用 XATune 查下一场考试”"
                )
                if !app.isStandaloneMode {
                    shortcutRow(
                        icon: "bolt.fill",
                        tint: .orange,
                        title: "查询宿舍电费",
                        subtitle: "返回余额数值与单位，支持勾选「先联网刷新」在后台静默拉取最新电费。",
                        phrase: "“用 XATune 查宿舍电费”"
                    )
                    shortcutRow(
                        icon: "building.columns",
                        tint: .green,
                        title: "打开校园功能",
                        subtitle: "一键直达课程表、电费、考试、成绩、每日签到、请销假等页面。",
                        phrase: "“用 XATune 打开每日签到”"
                    )
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: "waveform.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Siri 唤醒读音与别名")
                                .font(.headline)
                            Text("对 Siri 说话时可按下方读音或别名直接唤醒")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("XATune")
                                .font(.title3.weight(.bold))
                            Spacer()
                            Text("X-A-Tune")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(.tint.opacity(0.14), in: Capsule())
                                .foregroundStyle(.tint)
                        }
                        Text("/ˌeks eɪ tjuːn/")
                            .font(.subheadline.monospaced())
                            .foregroundStyle(.primary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))

                    VStack(alignment: .leading, spacing: 8) {
                        Text("也可用以下别名唤醒")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            Text("仙宫小助手")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text("中文直呼")
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color(.tertiarySystemFill), in: Capsule())
                                .foregroundStyle(.secondary)
                        }

                        Divider()

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("XATUHelper")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("X-A-T-U-Helper")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color(.tertiarySystemFill), in: Capsule())
                                    .foregroundStyle(.primary)
                            }
                            Text("/ˌeks eɪ tiː juː ˈhelpər/")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous)
                            .strokeBorder(Color(.separator).opacity(0.35), lineWidth: 0.5)
                    )
                }
                .padding(.vertical, 6)
            }

            if app.isLoggedIn {
                Section {
                    Picker("预览日期", selection: $previewDay) {
                        Text("今天").tag(ScheduleDayOption.today)
                        Text("明天").tag(ScheduleDayOption.tomorrow)
                    }
                    .pickerStyle(.segmented)

                    Toggle("计入当天考试", isOn: $includeExams)
                    Toggle("计入线上课程", isOn: $includeRemote)

                    if let preview = previewSchedule {
                        LabeledContent("是否有课", value: preview.hasClass ? "是" : "否")
                        LabeledContent(
                            "课程 / 考试数",
                            value: "\(preview.courseCount) 节课 · \(preview.examCount) 场考"
                        )
                        if let timeText = preview.firstStartText {
                            LabeledContent("最早开始时间", value: timeText)
                        }
                        if let period = preview.firstPeriod {
                            LabeledContent("第一节课节次", value: "第 \(period) 节")
                        }
                        if let title = preview.firstTitle {
                            LabeledContent("最早日程", value: title)
                        }
                        if let location = preview.firstLocation, !location.isEmpty {
                            LabeledContent("地点", value: location)
                        }
                        Text(preview.summaryText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("课表概览输出预览")
                } footer: {
                    Text(app.isStandaloneMode ? "已自动合并手动调课记录，并按当前作息时间计算。" : "已自动合并手动调课记录，并兼容教3楼 3-4 节 10:10 开课时间。")
                }
            }

            Section("推荐自动化玩法") {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("1. 先在系统时钟建好常用闹钟（如「早八 07:35」「教3早十 09:20」「早十 09:30」）。")
                        Text("2. 在快捷指令「自动化」新建每天 22:30 立即运行的触发器。")
                        Text("3. 添加「获取课表概览」，日期选「明天」，并关闭所有上课闹钟。")
                        Text("4. 若「是否有课」为是，按「最早开始时间文本」或「第一节课节次」开启对应闹钟。")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
                } label: {
                    Label("按次日课表自动开关闹钟", systemImage: "alarm")
                }

                if !app.isStandaloneMode {
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("1. 新建每天 21:00 立即运行的个人自动化。")
                            Text("2. 添加「查询宿舍电费」，打开「先联网刷新」。")
                            Text("3. 添加「如果」判断「余额」小于 20，触发系统通知或提醒事项。")
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                    } label: {
                        Label("每日定时查电费与低电量提醒", systemImage: "bolt.badge.clock")
                    }

                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("在系统「设置 → 操作按钮」或控制中心绑定「获取当前或下一节课」或「获取下一场考试」，课间和考前无需打开 App 即可弹窗查看教室或座位号。")
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                    } label: {
                        Label("操作按钮 / 控制中心一键速查", systemImage: "button.horizontal.top.press")
                    }
                } else {
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("在系统「设置 → 操作按钮」或控制中心绑定「获取当前或下一节课」或「获取下一场考试」，课间和考前无需打开 App 即可弹窗查看教室或考试安排。")
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                    } label: {
                        Label("操作按钮 / 控制中心一键速查", systemImage: "button.horizontal.top.press")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        }
        .navigationTitle("Siri 与快捷指令")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func shortcutRow(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        phrase: String
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(tint, in: RoundedRectangle(cornerRadius: XRadius.badge, style: .continuous))
                .padding(.top, 2)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.body.weight(.medium))
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text(phrase)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.tint)
            }
        }
        .padding(.vertical, 2)
    }
}
