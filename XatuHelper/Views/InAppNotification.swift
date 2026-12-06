import SwiftUI
import UIKit

private extension InAppNoticeKind {
    var symbol: String {
        switch self {
        case .exam: return "calendar.badge.clock"
        case .grade: return "chart.bar.doc.horizontal.fill"
        case .loginFailure: return "exclamationmark.shield.fill"
        case .sessionExpired: return "clock.badge.exclamationmark.fill"
        case .academicUnsupported: return "graduationcap.fill"
        case .tipThankYou: return "heart.fill"
        }
    }

    var accent: Color {
        switch self {
        case .exam: return .blue
        case .grade: return .teal
        case .loginFailure: return .orange
        case .sessionExpired: return .orange
        case .academicUnsupported: return .indigo
        case .tipThankYou: return .pink
        }
    }

    var opensDetail: Bool {
        switch self {
        case .exam, .grade: return true
        case .loginFailure, .sessionExpired, .academicUnsupported, .tipThankYou: return false
        }
    }
}

enum InAppNoticeDismissStyle: Equatable {
    case automatic
    case swipeUp
    case swipeHorizontal(direction: CGFloat)
}

@MainActor
final class InAppNotificationOverlayModel: ObservableObject {
    @Published var displayedNotice: InAppNotice?
    @Published var isPresented = false
    @Published var isDismissing = false
    @Published var dismissStyle: InAppNoticeDismissStyle?
    @Published var dragOffset: CGSize = .zero
    @Published var isDragging = false

    var bannerFrame: CGRect = .zero
    var containerSize: CGSize = .zero
}

struct InAppNotificationBanner: View {
    var notice: InAppNotice
    var onTap: () -> Void
    var onClose: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title2) private var iconSize = 44

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: notice.kind.symbol)
                .font(.system(size: 22, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(notice.kind.accent)
                .frame(width: iconSize, height: iconSize)
                .background {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(notice.kind.accent.opacity(colorScheme == .dark ? 0.20 : 0.10).gradient)
                }
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(notice.kind.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    if notice.kind.opensDetail {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
                Text(notice.message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 3)
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: shape)
        .overlay {
            shape.strokeBorder(
                Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.06), lineWidth: 0.5
            )
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.24 : 0.10), radius: 20, y: 8)
        .contentShape(shape)
        .onTapGesture {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onTap()
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(notice.kind.opensDetail ? "查看详情" : "关闭通知")
        .accessibilityAction(.escape, onClose)
    }
}

/// 在统一顶部通知窗口中展示，支持手势划掉和 6 秒自动收回。
struct InAppNotificationLayer: View {
    static let enterAnimation = Animation.spring(response: 0.42, dampingFraction: 0.84)
    static let automaticDismissAnimation = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.32)
    static let switchDismissAnimation = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.20)
    static let swipeDismissAnimation = Animation.timingCurve(0.18, 0.88, 0.25, 1, duration: 0.26)
    static let snapBackAnimation = Animation.spring(response: 0.34, dampingFraction: 0.82)

    private enum DragAxis {
        case vertical
        case horizontal
    }

    private struct AutoDismissKey: Equatable {
        let noticeID: UUID
        let isActive: Bool
    }

    var notice: InAppNotice
    @ObservedObject var model: InAppNotificationOverlayModel
    var onTap: () -> Void
    var onAutoDismiss: () -> Void
    var onSwipeDismiss: (InAppNoticeDismissStyle) -> Void
    var onFrameChange: (CGRect) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isGestureActive = false
    @State private var dragAxis: DragAxis?

    private var offscreenTopDistance: CGFloat {
        max(model.bannerFrame.maxY, 140) + 28
    }

    private var offscreenHorizontalDistance: CGFloat {
        max(model.containerSize.width, 390) + 40
    }

    private var visualOffset: CGSize {
        if model.isPresented {
            return model.dragOffset
        }
        switch model.dismissStyle {
        case .swipeUp:
            return CGSize(width: 0, height: -offscreenTopDistance)
        case .swipeHorizontal(let direction):
            return CGSize(width: direction * offscreenHorizontalDistance, height: 0)
        case .automatic, nil:
            return reduceMotion ? .zero : CGSize(width: 0, height: -offscreenTopDistance)
        }
    }

    private var visualScale: CGFloat {
        guard !reduceMotion else { return 1 }
        if model.isPresented {
            return 1
        }
        switch model.dismissStyle {
        case .swipeUp, .swipeHorizontal:
            return 1
        case .automatic, nil:
            return 0.94
        }
    }

    private var visualOpacity: Double {
        guard model.isPresented else { return 0 }
        let verticalFade = model.dragOffset.height < 0
            ? min(Double(-model.dragOffset.height) / 180.0, 0.45)
            : 0
        let horizontalFade = min(Double(abs(model.dragOffset.width)) / 240.0, 0.55)
        return 1 - max(verticalFade, horizontalFade)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($isGestureActive) { _, active, _ in
                active = true
            }
            .onChanged { value in
                guard model.isPresented, !model.isDismissing else { return }
                if !model.isDragging {
                    model.isDragging = true
                }

                let translation = value.translation
                let axis: DragAxis
                if let locked = dragAxis {
                    axis = locked
                } else {
                    axis = abs(translation.width) > abs(translation.height) * 1.5
                        ? .horizontal
                        : .vertical
                    dragAxis = axis
                }

                switch axis {
                case .vertical:
                    if translation.height < 0 {
                        model.dragOffset = CGSize(width: 0, height: translation.height)
                    } else {
                        model.dragOffset = CGSize(width: 0, height: Self.rubberBand(translation.height, limit: 22))
                    }
                case .horizontal:
                    model.dragOffset = CGSize(width: translation.width, height: 0)
                }
            }
            .onEnded { value in
                guard model.isPresented, !model.isDismissing else {
                    resetDragState(animated: false)
                    return
                }

                let axis = dragAxis ?? (
                    abs(value.translation.width) > abs(value.translation.height) * 1.5
                        ? .horizontal
                        : .vertical
                )
                let translation = value.translation
                let predicted = value.predictedEndTranslation

                switch axis {
                case .vertical:
                    if translation.height < -28 || predicted.height < -75 {
                        dragAxis = nil
                        onSwipeDismiss(.swipeUp)
                    } else {
                        resetDragState(animated: true)
                    }
                case .horizontal:
                    let threshold = min(max(model.containerSize.width * 0.24, 75), 110)
                    if abs(translation.width) > threshold || abs(predicted.width) > 180 {
                        let basis = predicted.width != 0 ? predicted.width : translation.width
                        let direction: CGFloat = basis < 0 ? -1 : 1
                        dragAxis = nil
                        onSwipeDismiss(.swipeHorizontal(direction: direction))
                    } else {
                        resetDragState(animated: true)
                    }
                }
            }
    }

    var body: some View {
        InAppNotificationBanner(notice: notice, onTap: onTap, onClose: onAutoDismiss)
            .frame(maxWidth: 560)
            .highPriorityGesture(dragGesture)
            .offset(x: visualOffset.width, y: visualOffset.height)
            .scaleEffect(visualScale, anchor: .top)
            .opacity(visualOpacity)
            .background {
                GeometryReader { geometry in
                    Color.clear
                        .onAppear {
                            onFrameChange(geometry.frame(in: .global))
                        }
                        .onChange(of: geometry.frame(in: .global)) { _, frame in
                            onFrameChange(frame)
                        }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .allowsHitTesting(!model.isDismissing)
            .onChange(of: isGestureActive) { _, active in
                if !active, model.isDragging, !model.isDismissing {
                    resetDragState(animated: true)
                }
            }
            .task(id: AutoDismissKey(noticeID: notice.id, isActive: model.isPresented && !model.isDragging && !model.isDismissing)) {
                guard model.isPresented, !model.isDragging, !model.isDismissing else { return }
                try? await Task.sleep(nanoseconds: 6 * 1_000_000_000)
                guard !Task.isCancelled else { return }
                onAutoDismiss()
            }
    }

    private func resetDragState(animated: Bool) {
        dragAxis = nil
        model.isDragging = false
        let animation: Animation? = animated
            ? (reduceMotion ? .easeOut(duration: 0.16) : Self.snapBackAnimation)
            : nil
        withAnimation(animation) {
            model.dragOffset = .zero
        }
    }

    private static func rubberBand(_ distance: CGFloat, limit: CGFloat) -> CGFloat {
        guard distance > 0, limit > 0 else { return 0 }
        return limit * (1 - exp(-distance / (limit * 2.2)))
    }
}

#Preview("通知 · 浅色") {
    notificationPreview.preferredColorScheme(.light)
}

#Preview("通知 · 深色大字号") {
    notificationPreview
        .preferredColorScheme(.dark)
        .environment(\.dynamicTypeSize, .accessibility1)
}

private var notificationPreview: some View {
    ScrollView {
        VStack(spacing: 18) {
            InAppNotificationBanner(
                notice: .init(kind: .exam, message: "高等数学、大学英语 等 3 门"),
                onTap: {}, onClose: {}
            )
            InAppNotificationBanner(
                notice: .init(kind: .grade, message: "大学物理 92、线性代数 88"),
                onTap: {}, onClose: {}
            )
            InAppNotificationBanner(
                notice: .init(kind: .loginFailure, message: "可能是因为密码错误、触发验证码等原因"),
                onTap: {}, onClose: {}
            )
            InAppNotificationBanner(
                notice: .init(kind: .sessionExpired, message: "自动重新登录未成功，请手动重新登录"),
                onTap: {}, onClose: {}
            )
            InAppNotificationBanner(
                notice: .init(kind: .tipThankYou, message: "收到你请的一杯奶茶🥤啦，谢谢你的鼓励与支持！"),
                onTap: {}, onClose: {}
            )
        }
        .padding(16)
    }
    .background(Color(uiColor: .systemGroupedBackground))
}
