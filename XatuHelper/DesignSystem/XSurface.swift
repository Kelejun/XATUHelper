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

/// 卡片按压反馈，遵守系统「减少动态效果」设置
struct XCardPressStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.968 : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .brightness(configuration.isPressed ? (colorScheme == .dark ? 0.04 : -0.025) : 0)
            .animation(.spring(response: 0.20, dampingFraction: 0.78), value: configuration.isPressed)
    }
}

/// 列表行按压反馈：快按下、顺回弹，遵守系统「减少动态效果」设置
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
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.988 : 1.0)
            .animation(
                .easeOut(duration: configuration.isPressed ? 0.08 : 0.22),
                value: configuration.isPressed
            )
    }
}

private struct IsMainTabActiveKey: EnvironmentKey {
    static let defaultValue: Bool = true
}

extension EnvironmentValues {
    var isMainTabActive: Bool {
        get { self[IsMainTabActiveKey.self] }
        set { self[IsMainTabActiveKey.self] = newValue }
    }
}

/// 轻量 Tab 切入动效：仅在从非激活切换至激活时触发轻微淡入上移，不作用于导航栏外层
struct XTabContentTransitionModifier: ViewModifier {
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = true

    func body(content: Content) -> some View {
        content
            .opacity(revealed ? 1 : 0.35)
            .offset(y: (!reduceMotion && !revealed) ? 8 : 0)
            .onChange(of: isActive) { wasActive, nowActive in
                guard !wasActive, nowActive else { return }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    revealed = false
                }
                DispatchQueue.main.async {
                    withAnimation(.easeOut(duration: 0.22)) {
                        revealed = true
                    }
                }
            }
    }
}

extension View {
    func xTabContentTransition(isActive: Bool) -> some View {
        modifier(XTabContentTransitionModifier(isActive: isActive))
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
