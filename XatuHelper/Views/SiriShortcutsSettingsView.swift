import AppIntents
import Intents
import SwiftUI
import UIKit

struct SiriShortcutsSettingsView: View {
    @EnvironmentObject private var app: AppState
    @StateObject private var voiceStore = SiriVoiceShortcutStore()
    @State private var addingAction: SiriVoiceAction?
    @State private var editingShortcut: INVoiceShortcut?
    @State private var previewDay: ScheduleDayOption = .tomorrow
    @State private var includeExams = true
    @State private var includeRemote = false
    @State private var expandedAutomations: Set<String> = []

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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                quickEntrySection
                voiceShortcutsCard
                builtInShortcutsCard
                pronunciationCard
                if app.isLoggedIn {
                    previewSection
                }
                automationsCard
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 28)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                XAmbientTopGlow(color: .indigo, secondaryColor: .blue, height: 180)
            }
        }
        .navigationTitle("Siri 与快捷指令")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            voiceStore.reload()
        }
        .sheet(item: $addingAction, onDismiss: { voiceStore.reload() }) { action in
            AddVoiceShortcutSheet(shortcut: action.makeINShortcut()) {
                addingAction = nil
                voiceStore.reload()
            }
        }
        .sheet(item: Binding(
            get: { editingShortcut.map(EditableVoiceShortcut.init) },
            set: { if $0 == nil { editingShortcut = nil } }
        ), onDismiss: { voiceStore.reload() }) { wrapper in
            EditVoiceShortcutSheet(voiceShortcut: wrapper.shortcut) {
                editingShortcut = nil
                voiceStore.reload()
            }
        }
    }

    private var availableVoiceActions: [SiriVoiceAction] {
        SiriVoiceAction.allCases.filter { !app.isStandaloneMode || !$0.requiresCampusAccount }
    }

    private var voiceShortcutsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 12) {
                XCardHeader(
                    systemName: "mic.badge.plus",
                    tint: .purple,
                    title: "免说 App 名 · 自定义 Siri 语音",
                    showsChevron: false
                )

                VStack(spacing: 0) {
                    ForEach(Array(availableVoiceActions.enumerated()), id: \.element.id) { index, action in
                        voiceActionRow(action)
                        if index < availableVoiceActions.count - 1 {
                            Divider()
                                .opacity(0.65)
                                .padding(.leading, 44)
                        }
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .xCard(tint: .purple, tintStrength: 0.06, cornerRadius: XRadius.card)

            Text("录制后可直接对 Siri 说你的自定义口令，无需再加「用 XATune」。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
        }
    }

    private func voiceActionRow(_ action: SiriVoiceAction) -> some View {
        let existing = voiceStore.shortcut(for: action)
        return HStack(spacing: 12) {
            XIconBadge(systemName: action.icon, tint: action.tint, size: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(action.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let phrase = existing?.invocationPhrase, !phrase.isEmpty {
                    Text("已添加：“\(phrase)”")
                        .font(.caption)
                        .foregroundStyle(.purple)
                        .lineLimit(1)
                } else {
                    Text("建议口令：“\(action.suggestedPhrase)”")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                if let existing {
                    editingShortcut = existing
                } else {
                    addingAction = action
                }
            } label: {
                Text(existing == nil ? "添加到 Siri" : "已添加")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .foregroundStyle(existing == nil ? .white : .purple)
                    .background(
                        existing == nil ? Color.purple : Color.purple.opacity(0.14),
                        in: Capsule()
                    )
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, 10)
    }

    private var quickEntrySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 12) {
                XCardHeader(
                    systemName: "square.stack.3d.up.fill",
                    tint: .indigo,
                    title: "快捷指令",
                    showsChevron: false
                )

                ShortcutsLink()
                    .shortcutsLinkStyle(.automatic)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Divider().opacity(0.65)

                Button {
                    if let url = URL(string: "shortcuts://") {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    HStack(spacing: 12) {
                        XIconBadge(systemName: "arrow.up.forward.app.fill", tint: .indigo, size: 30)
                        Text("打开「快捷指令」App")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(XRowPressStyle(cornerRadius: XRadius.inner))
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .xCard(tint: .indigo, tintStrength: 0.06, cornerRadius: XRadius.card)

            Text("在系统「快捷指令」App 中可查看所有 XATune 指令，或通过「自动化」按时间、专注模式与操作按钮自动触发。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
        }
    }

    private var builtInShortcutsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            XCardHeader(
                systemName: "sparkles",
                tint: .blue,
                title: "内置指令与 Siri 短语",
                showsChevron: false
            )

            VStack(alignment: .leading, spacing: 0) {
                shortcutRow(
                    icon: "calendar",
                    tint: .blue,
                    title: "获取课表概览",
                    subtitle: "支持今天、明天或指定日期，返回是否有课、最早开始时间、第一节课节次与教室。",
                    phrase: "“用 XATune 查明天课表”"
                )
                Divider().opacity(0.65).padding(.leading, 44).padding(.vertical, 10)

                shortcutRow(
                    icon: "clock",
                    tint: .teal,
                    title: "获取当前或下一节课",
                    subtitle: "返回正在上或接下来的一节课，含时间、教室、教师与倒计时分钟数。",
                    phrase: "“用 XATune 查下一节课”"
                )
                Divider().opacity(0.65).padding(.leading, 44).padding(.vertical, 10)

                shortcutRow(
                    icon: "calendar.badge.clock",
                    tint: CampusFeatureColors.exam,
                    title: "获取下一场考试",
                    subtitle: "返回最近一场未结束考试的时间、考场、座位号与倒计时天数。",
                    phrase: "“用 XATune 查下一场考试”"
                )

                if !app.isStandaloneMode {
                    Divider().opacity(0.65).padding(.leading, 44).padding(.vertical, 10)

                    shortcutRow(
                        icon: "bolt.fill",
                        tint: .orange,
                        title: "查询宿舍电费",
                        subtitle: "返回余额数值与单位，支持勾选「先联网刷新」在后台静默拉取最新电费。",
                        phrase: "“用 XATune 查宿舍电费”"
                    )
                    Divider().opacity(0.65).padding(.leading, 44).padding(.vertical, 10)

                    shortcutRow(
                        icon: "building.columns",
                        tint: .green,
                        title: "打开校园功能",
                        subtitle: "一键直达课程表、电费、考试、成绩、每日签到、请销假等页面。",
                        phrase: "“用 XATune 打开每日签到”"
                    )
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(cornerRadius: XRadius.card)
    }

    private var pronunciationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            XCardHeader(
                systemName: "waveform.circle.fill",
                tint: .purple,
                title: "Siri 唤醒读音与别名",
                showsChevron: false
            )

            Text("对 Siri 说话时可按下方读音或别名直接唤醒")
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("XATune")
                        .font(.title3.weight(.bold))
                    Spacer()
                    Text("X-A-Tune")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.purple.opacity(0.14), in: Capsule())
                        .foregroundStyle(.purple)
                }
                Text("/ˌeks eɪ tjuːn/")
                    .font(.subheadline.monospaced())
                    .foregroundStyle(.primary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.purple.opacity(0.08), in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))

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

                Divider().opacity(0.65)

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
            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous)
                    .strokeBorder(Color(.separator).opacity(0.35), lineWidth: 0.5)
            )
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(tint: .purple, tintStrength: 0.06, cornerRadius: XRadius.card)
    }

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 12) {
                XCardHeader(
                    systemName: "eye.fill",
                    tint: .teal,
                    title: "课表概览输出预览",
                    showsChevron: false
                )

                Picker("预览日期", selection: $previewDay) {
                    Text("今天").tag(ScheduleDayOption.today)
                    Text("明天").tag(ScheduleDayOption.tomorrow)
                }
                .pickerStyle(.segmented)

                Toggle("计入当天考试", isOn: $includeExams)
                Toggle("计入线上课程", isOn: $includeRemote)

                if let preview = previewSchedule {
                    Divider().opacity(0.65)

                    VStack(alignment: .leading, spacing: 10) {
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
                    }
                    .font(.subheadline)

                    Text(preview.summaryText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            Color.teal.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: XRadius.inner, style: .continuous)
                        )
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .xCard(tint: .teal, tintStrength: 0.05, cornerRadius: XRadius.card)

            Text(app.isStandaloneMode ? "已自动合并手动调课记录，并按当前作息时间计算。" : "已自动合并手动调课记录，并兼容教3楼 3-4 节 10:10 开课时间。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
        }
    }

    private var automationsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            XCardHeader(
                systemName: "wand.and.stars",
                tint: .orange,
                title: "推荐自动化玩法",
                showsChevron: false
            )

            VStack(alignment: .leading, spacing: 0) {
                automationRow(
                    id: "alarm",
                    icon: "alarm",
                    tint: .orange,
                    title: "按次日课表自动开关闹钟",
                    steps: [
                        "1. 先在系统时钟建好常用闹钟（如「早八 07:35」「教3早十 09:20」「早十 09:30」）。",
                        "2. 在快捷指令「自动化」新建每天 22:30 立即运行的触发器。",
                        "3. 添加「获取课表概览」，日期选「明天」，并关闭所有上课闹钟。",
                        "4. 若「是否有课」为是，按「最早开始时间文本」或「第一节课节次」开启对应闹钟。"
                    ]
                )

                if !app.isStandaloneMode {
                    Divider().opacity(0.65).padding(.leading, 44).padding(.vertical, 6)

                    automationRow(
                        id: "electricity",
                        icon: "bolt.badge.clock",
                        tint: .orange,
                        title: "每日定时查电费与低电量提醒",
                        steps: [
                            "1. 新建每天 21:00 立即运行的个人自动化。",
                            "2. 添加「查询宿舍电费」，打开「先联网刷新」。",
                            "3. 添加「如果」判断「余额」小于 20，触发系统通知或提醒事项。"
                        ]
                    )

                    Divider().opacity(0.65).padding(.leading, 44).padding(.vertical, 6)

                    automationRow(
                        id: "actionButton",
                        icon: "button.horizontal.top.press",
                        tint: .blue,
                        title: "操作按钮 / 控制中心一键速查",
                        steps: [
                            "在系统「设置 → 操作按钮」或控制中心绑定「获取当前或下一节课」或「获取下一场考试」，课间和考前无需打开 App 即可弹窗查看教室或座位号。"
                        ]
                    )
                } else {
                    Divider().opacity(0.65).padding(.leading, 44).padding(.vertical, 6)

                    automationRow(
                        id: "actionButton",
                        icon: "button.horizontal.top.press",
                        tint: .blue,
                        title: "操作按钮 / 控制中心一键速查",
                        steps: [
                            "在系统「设置 → 操作按钮」或控制中心绑定「获取当前或下一节课」或「获取下一场考试」，课间和考前无需打开 App 即可弹窗查看教室或考试安排。"
                        ]
                    )
                }
            }
            .clipped()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(cornerRadius: XRadius.card)
    }

    private func automationRow(
        id: String,
        icon: String,
        tint: Color,
        title: String,
        steps: [String]
    ) -> some View {
        let isExpanded = expandedAutomations.contains(id)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    if isExpanded {
                        expandedAutomations.remove(id)
                    } else {
                        expandedAutomations.insert(id)
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    XIconBadge(systemName: icon, tint: tint, size: 30)
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(XRowPressStyle(cornerRadius: XRadius.inner))
            .accessibilityValue(isExpanded ? "已展开" : "已折叠")

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(steps, id: \.self) { step in
                        Text(step)
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 46)
                .padding(.trailing, 8)
                .padding(.top, 4)
                .padding(.bottom, 8)
                .transition(.opacity)
            }
        }
    }

    private func shortcutRow(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        phrase: String
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            XIconBadge(systemName: icon, tint: tint, size: 32)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(phrase)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(tint)
            }
        }
    }
}
