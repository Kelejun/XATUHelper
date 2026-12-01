import SwiftUI
import UIKit

/// 独立于页面与 sheet 的单一横幅层；不抢键盘焦点，横幅之外的触摸穿透。
struct InAppNotificationPresenter: UIViewRepresentable {
    var notice: InAppNotice?
    var onTap: () -> Void
    var onClose: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> NotificationAnchorView {
        let view = NotificationAnchorView()
        view.onWindowChange = { [weak coordinator = context.coordinator] scene in
            coordinator?.attach(to: scene)
        }
        return view
    }

    func updateUIView(_ view: NotificationAnchorView, context: Context) {
        context.coordinator.update(notice: notice, onTap: onTap, onClose: onClose)
        context.coordinator.attach(to: view.window?.windowScene)
    }

    static func dismantleUIView(_ view: NotificationAnchorView, coordinator: Coordinator) {
        view.onWindowChange = nil
        coordinator.teardown()
    }

    @MainActor
    final class Coordinator {
        private let model = InAppNotificationOverlayModel()
        private var window: NotificationBannerWindow?
        private var host: UIHostingController<NotificationWindowContent>?
        private var targetNotice: InAppNotice?
        private var transitionToken = UUID()
        private var dismissFallbackTask: Task<Void, Never>?
        private var onTap: () -> Void = {}
        private var onClose: () -> Void = {}

        func update(notice: InAppNotice?, onTap: @escaping () -> Void, onClose: @escaping () -> Void) {
            self.targetNotice = notice
            self.onTap = onTap
            self.onClose = onClose
            reconcile()
        }

        func attach(to scene: UIWindowScene?) {
            guard let scene else { return }
            if window?.windowScene !== scene {
                teardown()
                let window = NotificationBannerWindow(windowScene: scene)
                window.frame = scene.coordinateSpace.bounds
                window.backgroundColor = .clear
                window.windowLevel = .alert + 1
                let rootView = NotificationWindowContent(
                    model: model,
                    onTap: { [weak self] in self?.handleTap() },
                    onAutoDismiss: { [weak self] in self?.beginDismiss(style: .automatic, notifyClose: true) },
                    onSwipeDismiss: { [weak self] style in self?.beginDismiss(style: style, notifyClose: true) },
                    onFrameChange: { [weak self] frame in self?.updateBannerFrame(frame) }
                )
                let host = UIHostingController(rootView: rootView)
                host.view.backgroundColor = .clear
                window.rootViewController = host
                window.isHidden = true
                self.window = window
                self.host = host
            }
            reconcile()
        }

        func teardown() {
            dismissFallbackTask?.cancel()
            dismissFallbackTask = nil
            transitionToken = UUID()
            model.displayedNotice = nil
            model.isPresented = false
            model.isDismissing = false
            model.dismissStyle = nil
            model.dragOffset = .zero
            model.isDragging = false
            model.bannerFrame = .zero
            window?.allowsBannerTouches = false
            window?.bannerFrame = .zero
            window?.isHidden = true
        }

        private func reconcile() {
            guard window != nil, host != nil else { return }
            guard !model.isDismissing else { return }

            if model.displayedNotice?.id == targetNotice?.id {
                return
            }

            if model.displayedNotice != nil {
                beginDismiss(style: .automatic, notifyClose: false)
            } else if let nextNotice = targetNotice {
                beginPresent(nextNotice)
            }
        }

        private func beginPresent(_ notice: InAppNotice) {
            guard let window else { return }
            dismissFallbackTask?.cancel()
            dismissFallbackTask = nil

            let token = UUID()
            transitionToken = token

            model.isDismissing = false
            model.dismissStyle = nil
            model.dragOffset = .zero
            model.isDragging = false
            model.isPresented = false
            model.displayedNotice = notice

            window.allowsBannerTouches = true
            // 不调用 makeKeyAndVisible，保持输入框与网页现有的焦点。
            window.isHidden = false
            host?.view.layoutIfNeeded()

            let reduceMotion = UIAccessibility.isReduceMotionEnabled
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      self.transitionToken == token,
                      !self.model.isDismissing,
                      self.model.displayedNotice?.id == notice.id else { return }
                let animation: Animation = reduceMotion
                    ? .easeOut(duration: 0.2)
                    : InAppNotificationLayer.enterAnimation
                withAnimation(animation) {
                    self.model.isPresented = true
                }
            }
        }

        private func beginDismiss(style: InAppNoticeDismissStyle, notifyClose: Bool) {
            guard model.displayedNotice != nil, !model.isDismissing else { return }

            let token = UUID()
            transitionToken = token
            model.isDismissing = true
            model.isDragging = false
            window?.allowsBannerTouches = false

            if notifyClose {
                onClose()
            }

            let reduceMotion = UIAccessibility.isReduceMotionEnabled
            let isSwitchingNotice = targetNotice != nil && targetNotice?.id != model.displayedNotice?.id
            let animation: Animation
            if reduceMotion {
                animation = .easeOut(duration: 0.18)
            } else {
                switch style {
                case .automatic:
                    animation = isSwitchingNotice
                        ? InAppNotificationLayer.switchDismissAnimation
                        : InAppNotificationLayer.automaticDismissAnimation
                case .swipeUp, .swipeHorizontal:
                    animation = InAppNotificationLayer.swipeDismissAnimation
                }
            }

            withAnimation(animation, completionCriteria: .logicallyComplete) {
                model.dismissStyle = style
                model.dragOffset = .zero
                model.isPresented = false
            } completion: { [weak self] in
                Task { @MainActor in
                    self?.finishDismiss(token: token)
                }
            }

            dismissFallbackTask?.cancel()
            dismissFallbackTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 550_000_000)
                guard !Task.isCancelled else { return }
                self?.finishDismiss(token: token)
            }
        }

        private func finishDismiss(token: UUID) {
            guard transitionToken == token, model.isDismissing else { return }
            dismissFallbackTask?.cancel()
            dismissFallbackTask = nil

            model.isDismissing = false
            model.displayedNotice = nil
            model.dismissStyle = nil
            model.dragOffset = .zero
            model.isDragging = false
            model.bannerFrame = .zero

            if targetNotice == nil {
                window?.allowsBannerTouches = false
                window?.bannerFrame = .zero
                window?.isHidden = true
            } else {
                reconcile()
            }
        }

        private func handleTap() {
            guard !model.isDismissing, model.displayedNotice != nil else { return }
            onTap()
        }

        private func updateBannerFrame(_ frame: CGRect) {
            model.bannerFrame = frame
            window?.bannerFrame = frame
        }
    }
}

final class NotificationAnchorView: UIView {
    var onWindowChange: ((UIWindowScene?) -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onWindowChange?(window?.windowScene)
    }
}

final class NotificationBannerWindow: UIWindow {
    var bannerFrame = CGRect.zero
    var allowsBannerTouches = false

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard allowsBannerTouches, bannerFrame.contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }
}

private struct NotificationWindowContent: View {
    @ObservedObject var model: InAppNotificationOverlayModel
    let onTap: () -> Void
    let onAutoDismiss: () -> Void
    let onSwipeDismiss: (InAppNoticeDismissStyle) -> Void
    let onFrameChange: (CGRect) -> Void

    var body: some View {
        GeometryReader { container in
            VStack(spacing: 0) {
                if let notice = model.displayedNotice {
                    InAppNotificationLayer(
                        notice: notice,
                        model: model,
                        onTap: onTap,
                        onAutoDismiss: onAutoDismiss,
                        onSwipeDismiss: onSwipeDismiss,
                        onFrameChange: onFrameChange
                    )
                    .id(notice.id)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .onAppear {
                model.containerSize = container.size
            }
            .onChange(of: container.size) { _, newSize in
                model.containerSize = newSize
            }
        }
    }
}
