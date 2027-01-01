import SwiftUI

/// XATune iOS 视觉规范圆角档位
enum XRadius {
    static let badge: CGFloat = 8
    static let inner: CGFloat = 12
    static let callout: CGFloat = 14
    static let card: CGFloat = 20
}

/// 统一卡片容器：浅色模式下带克制的环境阴影与顶边受光高光；
/// 深色模式下不加投影，改用细描边与微弱语义色洗层区分层级。
struct XCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    var tint: Color?
    var tintStrength: Double
    var cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isDark = colorScheme == .dark

        content
            .background {
                ZStack(alignment: .top) {
                    if isDark {
                        shape.fill(Color(.secondarySystemGroupedBackground))
                    } else {
                        shape
                            .fill(Color(.secondarySystemGroupedBackground))
                            .shadow(color: .black.opacity(0.04), radius: 12, x: 0, y: 4)
                            .shadow(color: .black.opacity(0.025), radius: 1.5, x: 0, y: 1)
                    }

                    if let tint {
                        shape.fill(
                            RadialGradient(
                                stops: [
                                    .init(color: tint.opacity(isDark ? tintStrength * 1.1 : tintStrength * 0.52), location: 0),
                                    .init(color: tint.opacity(0), location: 1)
                                ],
                                center: .topLeading,
                                startRadius: 0,
                                endRadius: 150
                            )
                        )
                    }
                }
            }
            .overlay {
                if isDark {
                    shape.strokeBorder(
                        LinearGradient(
                            stops: [
                                .init(
                                    color: (tint ?? .white).opacity(tint == nil ? 0.15 : 0.24),
                                    location: 0
                                ),
                                .init(color: Color.white.opacity(0.04), location: 1)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.5
                    )
                } else {
                    shape.strokeBorder(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.95), location: 0),
                                .init(color: Color.black.opacity(0.02), location: 0.45),
                                .init(color: Color.black.opacity(0.055), location: 1)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.5
                    )
                }
            }
    }
}

extension View {
    func xCard(
        tint: Color? = nil,
        tintStrength: Double = 0.09,
        cornerRadius: CGFloat = XRadius.card
    ) -> some View {
        modifier(XCardModifier(tint: tint, tintStrength: tintStrength, cornerRadius: cornerRadius))
    }
}

/// 统一按压与回弹弹性物理参数：保留初速与非线性惯性
enum XPressPhysics {
    static let pressDown: Animation = .spring(duration: 0.18, bounce: 0.12)
    static let releaseBounce: Animation = .spring(duration: 0.44, bounce: 0.34)
    static let tapReboundDelayMs = 65
    static let cardPressedScale: CGFloat = 0.948
    static let rowPressedScale: CGFloat = 0.974
}

/// 卡片按压反馈，遵守系统「减少动态效果」设置；快速轻点时最短保持 65ms 可见压缩态
struct XCardPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        XCardPressStyleBody(isPressed: configuration.isPressed) {
            configuration.label
        }
    }
}

private struct XCardPressStyleBody<Content: View>: View {
    let isPressed: Bool
    @ViewBuilder let content: () -> Content

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visuallyPressed = false
    @State private var pressedAt: Date?
    @State private var releaseTask: Task<Void, Never>?

    var body: some View {
        content()
            .scaleEffect(visuallyPressed && !reduceMotion ? XPressPhysics.cardPressedScale : 1.0)
            .offset(y: visuallyPressed && !reduceMotion ? 1 : 0)
            .opacity(visuallyPressed ? 0.91 : 1.0)
            .brightness(visuallyPressed ? (colorScheme == .dark ? 0.04 : -0.025) : 0)
            .animation(
                visuallyPressed ? XPressPhysics.pressDown : XPressPhysics.releaseBounce,
                value: visuallyPressed
            )
            .onChange(of: isPressed) { _, pressed in
                if pressed {
                    releaseTask?.cancel()
                    releaseTask = nil
                    pressedAt = Date()
                    visuallyPressed = true
                } else {
                    let elapsed = pressedAt.map { Date().timeIntervalSince($0) } ?? 1
                    let minHold = Double(XPressPhysics.tapReboundDelayMs) / 1000.0
                    let remaining = max(0, minHold - elapsed)
                    if remaining <= 0.005 {
                        visuallyPressed = false
                    } else {
                        releaseTask?.cancel()
                        releaseTask = Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(Int(remaining * 1000)))
                            guard !Task.isCancelled else { return }
                            visuallyPressed = false
                        }
                    }
                }
            }
            .onDisappear {
                releaseTask?.cancel()
                releaseTask = nil
                visuallyPressed = false
            }
    }
}

/// 独立卡片轻点脉冲按钮：即使在 ScrollView 中快速轻点，也会先完成一次弹性按压反馈再执行动作
struct XCardPulseButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHeld = false
    @State private var wasHeldDuringPress = false
    @State private var isPulsing = false
    @State private var isHandlingTap = false

    private var active: Bool {
        isHeld || isPulsing
    }

    var body: some View {
        Button {
            handleTap()
        } label: {
            label()
                .scaleEffect(active && !reduceMotion ? XPressPhysics.cardPressedScale : 1.0)
                .offset(y: active && !reduceMotion ? 1 : 0)
                .opacity(active ? 0.91 : 1.0)
                .brightness(active ? (colorScheme == .dark ? 0.04 : -0.025) : 0)
                .animation(
                    active ? XPressPhysics.pressDown : XPressPhysics.releaseBounce,
                    value: active
                )
        }
        .buttonStyle(XCardRawPressStyle(onPressedChange: { pressed in
            if pressed {
                wasHeldDuringPress = true
            }
            isHeld = pressed
        }))
        .onDisappear {
            isHeld = false
            isPulsing = false
            isHandlingTap = false
            wasHeldDuringPress = false
        }
    }

    private func handleTap() {
        let alreadyHeld = wasHeldDuringPress
        wasHeldDuringPress = false

        if reduceMotion || alreadyHeld {
            isHeld = false
            action()
            return
        }
        guard !isHandlingTap else { return }
        isHandlingTap = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(XPressPhysics.pressDown) {
            isPulsing = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(XPressPhysics.tapReboundDelayMs))
            withAnimation(XPressPhysics.releaseBounce) {
                isPulsing = false
            }
            isHandlingTap = false
            action()
        }
    }
}

/// 独立列表行轻点脉冲按钮：仅对当前行产生弹性微缩与柔和高亮，不联动外层卡片
struct XRowPulseButton<Label: View>: View {
    var cornerRadius: CGFloat = 0
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHeld = false
    @State private var wasHeldDuringPress = false
    @State private var isPulsing = false
    @State private var isHandlingTap = false

    private var active: Bool {
        isHeld || isPulsing
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Button {
            handleTap()
        } label: {
            label()
                .background {
                    shape.fill(
                        Color.primary.opacity(active ? (colorScheme == .dark ? 0.09 : 0.06) : 0)
                    )
                }
                .scaleEffect(active && !reduceMotion ? XPressPhysics.rowPressedScale : 1.0)
                .animation(
                    active ? XPressPhysics.pressDown : XPressPhysics.releaseBounce,
                    value: active
                )
        }
        .buttonStyle(XCardRawPressStyle(onPressedChange: { pressed in
            if pressed {
                wasHeldDuringPress = true
            }
            isHeld = pressed
        }))
        .onDisappear {
            isHeld = false
            isPulsing = false
            isHandlingTap = false
            wasHeldDuringPress = false
        }
    }

    private func handleTap() {
        let alreadyHeld = wasHeldDuringPress
        wasHeldDuringPress = false

        if reduceMotion || alreadyHeld {
            isHeld = false
            action()
            return
        }
        guard !isHandlingTap else { return }
        isHandlingTap = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(XPressPhysics.pressDown) {
            isPulsing = true
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(XPressPhysics.tapReboundDelayMs))
            withAnimation(XPressPhysics.releaseBounce) {
                isPulsing = false
            }
            isHandlingTap = false
            action()
        }
    }
}

private struct XCardRawPressStyle: ButtonStyle {
    let onPressedChange: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in
                onPressedChange(pressed)
            }
    }
}

/// 列表行按压反馈：非线性弹性按下与回弹，遵守系统「减少动态效果」设置
struct XRowPressStyle: ButtonStyle {
    var cornerRadius: CGFloat = XRadius.inner

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        configuration.label
            .background {
                if configuration.isPressed {
                    shape.fill(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.055))
                }
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? XPressPhysics.rowPressedScale : 1.0)
            .animation(
                configuration.isPressed ? XPressPhysics.pressDown : XPressPhysics.releaseBounce,
                value: configuration.isPressed
            )
    }
}

private struct XCardPressTriggerKey: EnvironmentKey {
    static let defaultValue: ((Bool) -> Void)? = nil
}

private struct XCardTapPulseKey: EnvironmentKey {
    static let defaultValue: ((@escaping () -> Void) -> Void)? = nil
}

extension EnvironmentValues {
    var xCardPressTrigger: ((Bool) -> Void)? {
        get { self[XCardPressTriggerKey.self] }
        set { self[XCardPressTriggerKey.self] = newValue }
    }

    var xCardTapPulse: ((@escaping () -> Void) -> Void)? {
        get { self[XCardTapPulseKey.self] }
        set { self[XCardTapPulseKey.self] = newValue }
    }
}

/// 整卡联动按压容器：配合 `XCardChildButton` / `XCardChildPressStyle` 使用，
/// 点击卡片内任意按钮（含快速轻点）时缩放整张卡片
struct XCardPressContainerModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPressed = false
    @State private var isPulsing = false
    @State private var wasHeld = false
    @State private var isHandlingTap = false

    private var active: Bool {
        isPressed || isPulsing
    }

    func body(content: Content) -> some View {
        content
            .environment(\.xCardPressTrigger) { pressed in
                if pressed {
                    wasHeld = true
                }
                isPressed = pressed
            }
            .environment(\.xCardTapPulse) { action in
                let alreadyHeld = wasHeld
                wasHeld = false
                if reduceMotion || alreadyHeld {
                    isPressed = false
                    action()
                    return
                }
                guard !isHandlingTap else { return }
                isHandlingTap = true
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(XPressPhysics.pressDown) {
                    isPulsing = true
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(XPressPhysics.tapReboundDelayMs))
                    withAnimation(XPressPhysics.releaseBounce) {
                        isPulsing = false
                    }
                    isHandlingTap = false
                    action()
                }
            }
            .scaleEffect(active && !reduceMotion ? XPressPhysics.cardPressedScale : 1.0)
            .offset(y: active && !reduceMotion ? 1 : 0)
            .opacity(active ? 0.91 : 1.0)
            .brightness(active ? (colorScheme == .dark ? 0.04 : -0.025) : 0)
            .animation(
                active ? XPressPhysics.pressDown : XPressPhysics.releaseBounce,
                value: active
            )
            .onDisappear {
                isPressed = false
                isPulsing = false
                wasHeld = false
                isHandlingTap = false
            }
    }
}

extension View {
    func xCardPressContainer() -> some View {
        modifier(XCardPressContainerModifier())
    }
}

/// 配合 `.xCardPressContainer()` 使用的子按钮：轻点或按住时驱动整张父卡片按压回弹
struct XCardChildButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    @Environment(\.xCardTapPulse) private var pulseAndRun

    var body: some View {
        Button {
            if let pulseAndRun {
                pulseAndRun(action)
            } else {
                action()
            }
        } label: {
            label()
        }
        .buttonStyle(XCardChildPressStyle())
    }
}

/// 配合 `.xCardPressContainer()` 使用：按压时驱动整张父卡片微缩反馈，子控件本身不单独缩放
struct XCardChildPressStyle: ButtonStyle {
    @Environment(\.xCardPressTrigger) private var setCardPressed

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in
                setCardPressed?(pressed)
            }
            .onDisappear {
                setCardPressed?(false)
            }
    }
}

private struct ActiveMainTabIndexKey: EnvironmentKey {
    static let defaultValue: Int? = nil
}

extension EnvironmentValues {
    var activeMainTabIndex: Int? {
        get { self[ActiveMainTabIndexKey.self] }
        set { self[ActiveMainTabIndexKey.self] = newValue }
    }
}

private struct XTabSlideTrigger: Equatable {
    var count: Int = 0
    var direction: CGFloat = 1
}

private struct XTabSlideKeyframeValues {
    var offsetX: CGFloat = 0
    var scale: CGFloat = 1
    var opacity: Double = 1
}

/// 基于关键帧的非线性弹性左右滑动切入动效：解耦位移惯性、轻微缩放与快速淡入
struct XTabHorizontalSlideModifier: ViewModifier {
    let activeIndex: Int?
    let tabIndex: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var slideTrigger = XTabSlideTrigger()

    func body(content: Content) -> some View {
        let shouldReduceMotion = reduceMotion
        let slideDirection = slideTrigger.direction
        content
            .keyframeAnimator(
                initialValue: XTabSlideKeyframeValues(),
                trigger: slideTrigger
            ) { view, values in
                view
                    .offset(x: shouldReduceMotion ? 0 : values.offsetX)
                    .scaleEffect(shouldReduceMotion ? 1 : values.scale)
                    .opacity(values.opacity)
            } keyframes: { _ in
                KeyframeTrack(\.offsetX) {
                    MoveKeyframe(slideDirection * 38)
                    SpringKeyframe(
                        0,
                        duration: 0.52,
                        spring: .smooth(duration: 0.52, extraBounce: 0.08)
                    )
                }
                KeyframeTrack(\.scale) {
                    MoveKeyframe(0.986)
                    SpringKeyframe(
                        1.0,
                        duration: 0.46,
                        spring: .smooth(duration: 0.46, extraBounce: 0.04)
                    )
                }
                KeyframeTrack(\.opacity) {
                    MoveKeyframe(0.84)
                    CubicKeyframe(1.0, duration: 0.16)
                }
            }
            .onChange(of: activeIndex) { oldIndex, newIndex in
                guard let oldIndex, let newIndex,
                      newIndex == tabIndex, oldIndex != tabIndex else {
                    return
                }
                let direction: CGFloat = newIndex > oldIndex ? 1 : -1
                slideTrigger = XTabSlideTrigger(
                    count: slideTrigger.count + 1,
                    direction: direction
                )
            }
    }
}

extension View {
    func xTabHorizontalSlide(activeIndex: Int?, tabIndex: Int) -> some View {
        modifier(XTabHorizontalSlideModifier(activeIndex: activeIndex, tabIndex: tabIndex))
    }
}

/// 轻盈的语义色浅底圆角方形 SF Symbol 徽章
struct XIconBadge: View {
    @Environment(\.colorScheme) private var colorScheme

    let systemName: String
    let tint: Color
    var size: CGFloat = 26

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
        let isDark = colorScheme == .dark
        Image(systemName: systemName)
            .font(.system(size: size * 0.52, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(isDark ? 0.22 : 0.12), in: shape)
            .overlay {
                shape.strokeBorder(tint.opacity(isDark ? 0.24 : 0.14), lineWidth: 0.5)
            }
            .accessibilityHidden(true)
    }
}

/// 卡片统一标题行：行内纯语义色图标 + 次级标题 + 右侧辅助信息与箭头（苹果「健康」风格）
struct XCardHeader: View {
    let systemName: String
    let tint: Color
    let title: String
    var trailing: String? = nil
    var showsChevron: Bool = true

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

/// 悬浮胶囊：iOS 26+ 使用 Liquid Glass，iOS 17–25 回退至系统材质
struct XGlassCapsule<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            content()
                .glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content()
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        }
    }
}

/// 液态玻璃胶囊搜索栏：用于分段 Tab 下方的局部检索，避免导航栏搜索抽屉显隐导致 Tab 跳动
struct XGlassSearchBar: View {
    @Binding var text: String
    let prompt: String
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        XGlassCapsule {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                TextField(prompt, text: $text)
                    .textFieldStyle(.plain)
                    .submitLabel(.search)
                    .onSubmit {
                        onSubmit?()
                    }

                if !text.isEmpty {
                    Button {
                        text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除搜索")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }
}

/// 悬浮圆形控件：iOS 26+ 使用 Liquid Glass，iOS 17–25 回退至系统材质
struct XGlassCircle<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            content()
                .glassEffect(.regular.interactive(), in: Circle())
        } else {
            content()
                .background(.ultraThinMaterial, in: Circle())
                .overlay {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.06), radius: 8, x: 0, y: 3)
        }
    }
}

/// 页面顶部氛围光，按浅深色模式微调不透明度并自然溶入页面底色
struct XAmbientTopGlow: View {
    static let mainTabHeight: CGFloat = 240

    @Environment(\.colorScheme) private var colorScheme

    var color: Color = Color(red: 0.16, green: 0.44, blue: 0.94)
    var secondaryColor: Color = Color(red: 0.40, green: 0.66, blue: 0.98)
    var height: CGFloat = 340

    var body: some View {
        let isDark = colorScheme == .dark
        LinearGradient(
            stops: [
                .init(color: color.opacity(isDark ? 0.26 : 0.32), location: 0),
                .init(color: secondaryColor.opacity(isDark ? 0.10 : 0.15), location: 0.55),
                .init(color: Color(.systemGroupedBackground).opacity(0), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: height)
        .frame(maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// 滚动区域顶部渐隐遮罩，软化固定头部与滚动内容之间的边界
struct XTopScrollFadeModifier: ViewModifier {
    var height: CGFloat = 16

    func body(content: Content) -> some View {
        content.mask {
            VStack(spacing: 0) {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black.opacity(0.65), location: 0.55),
                        .init(color: .black, location: 1)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: height)
                Color.black
            }
            .ignoresSafeArea(edges: .bottom)
        }
    }
}

extension View {
    func xTopScrollFade(height: CGFloat = 16) -> some View {
        modifier(XTopScrollFadeModifier(height: height))
    }
}
