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
                    shape.fill(Color(.secondarySystemGroupedBackground))

                    if let tint {
                        shape.fill(
                            LinearGradient(
                                stops: [
                                    .init(color: tint.opacity(isDark ? tintStrength * 1.15 : tintStrength), location: 0),
                                    .init(color: tint.opacity(0), location: 0.62)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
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
                                    color: (tint ?? .white).opacity(tint == nil ? 0.14 : 0.28),
                                    location: 0
                                ),
                                .init(color: Color.white.opacity(0.03), location: 1)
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
                                .init(color: Color.white.opacity(0.8), location: 0),
                                .init(color: Color.clear, location: 0.35)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.5
                    )
                }
            }
            .shadow(
                color: isDark ? .clear : (tint ?? .black).opacity(tint == nil ? 0.05 : 0.08),
                radius: 14,
                x: 0,
                y: 6
            )
            .shadow(
                color: isDark ? .clear : .black.opacity(0.03),
                radius: 2,
                x: 0,
                y: 1
            )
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.982 : 1.0)
            .opacity(configuration.isPressed ? 0.94 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.82), value: configuration.isPressed)
    }
}

/// 实心渐变圆角方形图标徽章（贴近系统「设置」的原生质感）
struct XIconBadge: View {
    let systemName: String
    let tint: Color
    var size: CGFloat = 26

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
        Image(systemName: systemName)
            .font(.system(size: size * 0.50, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                LinearGradient(
                    colors: [tint.opacity(0.82), tint],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                in: shape
            )
            .accessibilityHidden(true)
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
    }
}
