import SwiftUI
import UIKit

/// 独立于页面与 sheet 的全屏穿透特效窗口，层级位于 App 内通知横幅之下。
@MainActor
final class HeartCelebrationController {
    static let shared = HeartCelebrationController()

    private var window: PassthroughCelebrationWindow?
    private var dismissTask: Task<Void, Never>?

    private init() {}

    func trigger() {
        guard let scene = activeWindowScene() else { return }

        dismissTask?.cancel()
        playHaptics()

        if window?.windowScene !== scene {
            tearDown()
            let overlayWindow = PassthroughCelebrationWindow(windowScene: scene)
            overlayWindow.frame = scene.coordinateSpace.bounds
            overlayWindow.backgroundColor = .clear
            overlayWindow.windowLevel = .alert
            overlayWindow.isUserInteractionEnabled = false
            self.window = overlayWindow
        }

        let triggerID = UUID()
        let host = UIHostingController(rootView: HeartCelebrationOverlay(triggerID: triggerID))
        host.view.backgroundColor = .clear
        host.view.isUserInteractionEnabled = false

        window?.rootViewController = host
        window?.isHidden = false

        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_600_000_000)
            guard !Task.isCancelled else { return }
            self?.tearDown()
        }
    }

    private func tearDown() {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    private func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    private func playHaptics() {
        let success = UINotificationFeedbackGenerator()
        success.prepare()
        success.notificationOccurred(.success)

        Task {
            try? await Task.sleep(nanoseconds: 170_000_000)
            let beat1 = UIImpactFeedbackGenerator(style: .medium)
            beat1.impactOccurred(intensity: 0.8)
            try? await Task.sleep(nanoseconds: 160_000_000)
            let beat2 = UIImpactFeedbackGenerator(style: .soft)
            beat2.impactOccurred(intensity: 0.9)
        }
    }
}

private final class PassthroughCelebrationWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        nil
    }
}

struct HeartCelebrationOverlay: View {
    let triggerID: UUID

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startDate = Date()
    @State private var particles: [HeartParticle] = []
    @State private var burstParticles: [BurstHeart] = []

    private static let totalDuration: TimeInterval = 3.4

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            let elapsed = max(0, timeline.date.timeIntervalSince(startDate))
            ZStack {
                if !reduceMotion {
                    fullScreenHeartsCanvas(elapsed: elapsed)
                    centerBurstCanvas(elapsed: elapsed)
                }
                heroHeartView(elapsed: elapsed)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
        .onAppear {
            startDate = Date()
            particles = HeartParticle.makeFullScreenSet(count: 54)
            burstParticles = BurstHeart.makeRing(count: 14)
        }
        .onChange(of: triggerID) { _, _ in
            startDate = Date()
            particles = HeartParticle.makeFullScreenSet(count: 54)
            burstParticles = BurstHeart.makeRing(count: 14)
        }
    }

    @ViewBuilder
    private func heroHeartView(elapsed: TimeInterval) -> some View {
        let appear = min(1.0, elapsed / 0.28)
        let fadeOut = elapsed > 1.75 ? max(0.0, 1.0 - (elapsed - 1.75) / 0.55) : 1.0
        let opacity = appear * fadeOut

        // 弹出后伴随一次轻盈的心跳律动
        let popScale: CGFloat = {
            if reduceMotion { return 1.0 }
            if elapsed < 0.24 {
                let t = elapsed / 0.24
                return 0.25 + 0.90 * easeOutBack(t)
            } else if elapsed < 0.42 {
                let t = (elapsed - 0.24) / 0.18
                return 1.15 - 0.15 * t
            } else if elapsed < 0.62 {
                let t = (elapsed - 0.42) / 0.20
                return 1.0 + 0.14 * sin(t * .pi)
            } else if elapsed < 0.84 {
                let t = (elapsed - 0.62) / 0.22
                return 1.0 + 0.09 * sin(t * .pi)
            } else {
                return 1.0 + 0.04 * (1.0 - fadeOut)
            }
        }()

        let ripple1Progress = min(1.0, max(0.0, (elapsed - 0.06) / 0.95))
        let ripple2Progress = min(1.0, max(0.0, (elapsed - 0.24) / 1.05))

        ZStack {
            if !reduceMotion {
                Circle()
                    .stroke(Color.pink.opacity(0.45 * (1.0 - ripple1Progress)), lineWidth: 3)
                    .frame(width: 112, height: 112)
                    .scaleEffect(0.75 + ripple1Progress * 1.95)

                Circle()
                    .stroke(Color(red: 1.0, green: 0.42, blue: 0.58).opacity(0.32 * (1.0 - ripple2Progress)), lineWidth: 2)
                    .frame(width: 112, height: 112)
                    .scaleEffect(0.75 + ripple2Progress * 2.35)
            }

            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.pink.opacity(0.34), Color.pink.opacity(0.0)],
                        center: .center,
                        startRadius: 12,
                        endRadius: 96
                    )
                )
                .frame(width: 192, height: 192)
                .scaleEffect(popScale)
                .opacity(opacity)

            Image(systemName: "heart.fill")
                .font(.system(size: 86, weight: .bold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            Color(red: 1.0, green: 0.40, blue: 0.58),
                            Color(red: 0.95, green: 0.18, blue: 0.42)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: Color.pink.opacity(0.42), radius: 18, y: 8)
                .scaleEffect(popScale)
                .opacity(opacity)
        }
    }

    private func centerBurstCanvas(elapsed: TimeInterval) -> some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            for item in burstParticles {
                let localT = elapsed - item.delay
                guard localT >= 0 && localT <= item.duration else { continue }
                let progress = localT / item.duration
                let eased = 1.0 - pow(1.0 - progress, 3)

                let distance = item.radius * eased
                let x = center.x + cos(item.angle) * distance
                let y = center.y + sin(item.angle) * distance - progress * 24
                let alpha = progress < 0.2 ? (progress / 0.2) : max(0, 1.0 - (progress - 0.2) / 0.8)
                let scale = (0.55 + 0.65 * sin(min(1.0, progress * 1.3) * .pi * 0.5)) * (1.0 - 0.25 * progress)

                guard let symbol = context.resolveSymbol(id: item.colorIndex) else { continue }
                context.drawLayer { layer in
                    layer.opacity = alpha * item.maxOpacity
                    layer.translateBy(x: x, y: y)
                    layer.rotate(by: .radians(item.rotation + progress * item.spin))
                    layer.scaleBy(x: scale * item.size / 28, y: scale * item.size / 28)
                    layer.draw(symbol, at: .zero)
                }
            }
        } symbols: {
            heartSymbols
        }
    }

    private func fullScreenHeartsCanvas(elapsed: TimeInterval) -> some View {
        Canvas { context, size in
            for p in particles {
                let localT = elapsed - p.delay
                guard localT >= 0 && localT <= p.duration else { continue }
                let progress = localT / p.duration

                let startY = p.startsFromBottom ? (size.height + p.size) : (size.height * p.startYFraction)
                let endY = -p.size * 1.8
                let y = startY + (endY - startY) * (0.25 * progress + 0.75 * easeOutQuad(progress))
                let sway = sin(progress * .pi * 2 * p.swayFrequency + p.swayPhase) * p.swayAmplitude
                let x = p.xFraction * size.width + sway

                let fadeIn = min(1.0, progress / 0.16)
                let fadeOut = progress > 0.72 ? max(0.0, 1.0 - (progress - 0.72) / 0.28) : 1.0
                let alpha = fadeIn * fadeOut * p.maxOpacity
                let scale = (0.65 + 0.35 * fadeIn) * (p.size / 28)

                guard let symbol = context.resolveSymbol(id: p.colorIndex) else { continue }
                context.drawLayer { layer in
                    layer.opacity = alpha
                    layer.translateBy(x: x, y: y)
                    layer.rotate(by: .radians(p.initialRotation + progress * p.rotationSpeed))
                    layer.scaleBy(x: scale, y: scale)
                    layer.draw(symbol, at: .zero)
                }
            }
        } symbols: {
            heartSymbols
        }
    }

    @ViewBuilder
    private var heartSymbols: some View {
        ForEach(Array(Self.palette.enumerated()), id: \.offset) { index, color in
            Image(systemName: "heart.fill")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(color.gradient)
                .tag(index)
        }
    }

    private static let palette: [Color] = [
        Color(red: 0.98, green: 0.24, blue: 0.45),
        Color(red: 1.00, green: 0.40, blue: 0.58),
        Color(red: 1.00, green: 0.56, blue: 0.68),
        Color(red: 0.94, green: 0.30, blue: 0.56),
        Color(red: 1.00, green: 0.46, blue: 0.44)
    ]

    private func easeOutBack(_ t: Double) -> CGFloat {
        let c1 = 1.70158
        let c3 = c1 + 1
        return CGFloat(1 + c3 * pow(t - 1, 3) + c1 * pow(t - 1, 2))
    }

    private func easeOutQuad(_ t: Double) -> CGFloat {
        CGFloat(1 - (1 - t) * (1 - t))
    }
}

private struct HeartParticle {
    let xFraction: CGFloat
    let startYFraction: CGFloat
    let startsFromBottom: Bool
    let size: CGFloat
    let delay: TimeInterval
    let duration: TimeInterval
    let swayAmplitude: CGFloat
    let swayFrequency: CGFloat
    let swayPhase: CGFloat
    let initialRotation: Double
    let rotationSpeed: Double
    let maxOpacity: Double
    let colorIndex: Int

    static func makeFullScreenSet(count: Int) -> [HeartParticle] {
        (0..<count).map { index in
            let fromBottom = index % 3 != 0
            // 均匀覆盖整个屏幕横向区间并加入抖动，让满屏分布更饱满自然。
            let bucket = (CGFloat(index % 12) + CGFloat.random(in: 0.15...0.85)) / 12.0
            return HeartParticle(
                xFraction: min(0.96, max(0.04, bucket)),
                startYFraction: CGFloat.random(in: 0.35...1.02),
                startsFromBottom: fromBottom,
                size: CGFloat.random(in: 16...36),
                delay: TimeInterval.random(in: 0.0...0.95),
                duration: TimeInterval.random(in: 1.85...2.45),
                swayAmplitude: CGFloat.random(in: 12...36),
                swayFrequency: CGFloat.random(in: 1.0...2.2),
                swayPhase: CGFloat.random(in: 0...(.pi * 2)),
                initialRotation: Double.random(in: -0.35...0.35),
                rotationSpeed: Double.random(in: -1.1...1.1),
                maxOpacity: Double.random(in: 0.68...0.96),
                colorIndex: index % 5
            )
        }
    }
}

private struct BurstHeart {
    let angle: CGFloat
    let radius: CGFloat
    let size: CGFloat
    let delay: TimeInterval
    let duration: TimeInterval
    let rotation: Double
    let spin: Double
    let maxOpacity: Double
    let colorIndex: Int

    static func makeRing(count: Int) -> [BurstHeart] {
        (0..<count).map { index in
            let baseAngle = (CGFloat(index) / CGFloat(count)) * .pi * 2
            return BurstHeart(
                angle: baseAngle + CGFloat.random(in: -0.18...0.18),
                radius: CGFloat.random(in: 95...175),
                size: CGFloat.random(in: 16...28),
                delay: TimeInterval.random(in: 0.02...0.14),
                duration: TimeInterval.random(in: 0.95...1.35),
                rotation: Double.random(in: -0.5...0.5),
                spin: Double.random(in: -1.4...1.4),
                maxOpacity: Double.random(in: 0.8...1.0),
                colorIndex: index % 5
            )
        }
    }
}

#Preview("爱心特效") {
    ZStack {
        Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
        HeartCelebrationOverlay(triggerID: UUID())
    }
}
