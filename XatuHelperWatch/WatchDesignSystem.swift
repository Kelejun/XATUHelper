import SwiftUI
import WatchKit

enum WatchPalette {
    static let brandBlue = Color(red: 0.16, green: 0.44, blue: 0.94)
    static let overdue = Color.red
    static let urgent = Color.orange
    static let holiday = Color.teal
    static let electricity = Color.orange
    static let exam = CampusFeatureColors.exam
}

extension WatchSnapshot.ScheduleKind {
    var tint: Color {
        switch self {
        case .event: return .blue
        case .homework: return .orange
        case .customExam, .onlineExam: return CampusFeatureColors.exam
        case .onlineStudy: return .teal
        }
    }

    var systemImage: String {
        switch self {
        case .event: return "calendar"
        case .homework: return "checklist"
        case .customExam: return "calendar.badge.clock"
        case .onlineExam: return "laptopcomputer"
        case .onlineStudy: return "play.rectangle"
        }
    }
}

extension WatchSnapshot.DeadlineUrgency {
    var tint: Color {
        switch self {
        case .overdue: return .red
        case .today, .withinThreeDays: return .orange
        case .withinSevenDays: return .blue
        case .later: return .secondary
        case .noDeadline: return .teal
        }
    }

    var systemImage: String {
        switch self {
        case .overdue: return "exclamationmark.circle.fill"
        case .today: return "clock.badge.exclamationmark.fill"
        case .withinThreeDays: return "calendar.badge.clock"
        case .withinSevenDays: return "calendar"
        case .later: return "tray.full"
        case .noDeadline: return "play.rectangle.fill"
        }
    }
}

/// OLED 友好的 watchOS 卡片容器：克制微透底 + 局部语义色洗层 + 顶边细描边。
struct WatchCardModifier: ViewModifier {
    var tint: Color?
    var cornerRadius: CGFloat
    var emphasis: Double

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(Color.white.opacity(0.085))
                    if let tint {
                        shape.fill(
                            LinearGradient(
                                stops: [
                                    .init(color: tint.opacity(emphasis), location: 0),
                                    .init(color: tint.opacity(emphasis * 0.25), location: 1)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: (tint ?? .white).opacity(tint == nil ? 0.18 : 0.34), location: 0),
                            .init(color: Color.white.opacity(0.06), location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.5
                )
            }
    }
}

extension View {
    func watchCard(
        tint: Color? = nil,
        cornerRadius: CGFloat = 16,
        emphasis: Double = 0.20
    ) -> some View {
        modifier(WatchCardModifier(tint: tint, cornerRadius: cornerRadius, emphasis: emphasis))
    }
}

struct WatchSectionHeader: View {
    let title: String
    let systemImage: String
    let tint: Color
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(tint)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }
}

struct WatchStatusPill: View {
    let text: String
    let tint: Color
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 3) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 9, weight: .semibold))
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(tint.opacity(0.20), in: Capsule())
    }
}

/// 待办勾选按钮：保证 >= 32pt 触控热区、原生触觉反馈与平滑图标过渡。
struct WatchTodoCheckButton: View {
    let isCompleted: Bool
    let tint: Color
    let onToggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            WKInterfaceDevice.current().play(isCompleted ? .click : .success)
            if reduceMotion {
                onToggle()
            } else {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                    onToggle()
                }
            }
        } label: {
            Image(systemName: isCompleted ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(isCompleted ? tint : .secondary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isCompleted ? "标记为未完成" : "标记为已完成")
    }
}

struct WatchEmptyStateCard: View {
    let icon: String
    let tint: Color
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
                .foregroundStyle(.primary)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .watchCard(tint: tint, cornerRadius: 16, emphasis: 0.14)
    }
}

struct WatchSyncFooter: View {
    let title: String
    let date: Date?
    var pendingSync: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if pendingSync {
                Label("有更改待同步到手机", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            Text(date.map { "\(title) \(WatchSnapshot.format($0, "M/d HH:mm"))" } ?? "\(title)：尚无数据")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }
}

struct WatchBackgroundModifier: ViewModifier {
    let tint: Color

    func body(content: Content) -> some View {
        content
            .containerBackground(tint.gradient, for: .navigation)
    }
}

extension View {
    func watchAmbientBackground(_ tint: Color) -> some View {
        modifier(WatchBackgroundModifier(tint: tint))
    }
}
