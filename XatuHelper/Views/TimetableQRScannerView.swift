@preconcurrency import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

/// 仿 iOS 系统代码扫描器风格与动效的课表二维码扫描页：
/// - 全屏实时预览 + 点按定点对焦
/// - 中央圆弧四角取景框（柔和呼吸动效）
/// - 识别瞬间四角框弹性吸附贴合到二维码真实坐标并变暖黄高亮，伴随触感反馈
/// - 毛玻璃手电筒与系统隐私图片选择器（PhotosPicker，不申请相册读取权限）
struct TimetableQRScannerView: View {
    var updatingPeerName: String? = nil
    let onDecoded: (TimetableShareCodec.Payload) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller = QRScannerSessionController()
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var isReadingPhoto = false
    @State private var breathing = false
    @State private var lockedRect: CGRect?
    @State private var isLocked = false
    @State private var lockPulse = false
    @State private var shakePhase: CGFloat = 0
    @State private var statusText: String
    @State private var statusKind: StatusKind = .normal
    @State private var focusIndicatorPoint: CGPoint?
    @State private var focusIndicatorOpacity: Double = 0
    @State private var resetFeedbackTask: Task<Void, Never>?
    @State private var lastRejectedCode = ""
    @State private var lastRejectedAt = Date.distantPast

    private var defaultStatusText: String {
        if let updatingPeerName, !updatingPeerName.isEmpty {
            return "扫描「\(updatingPeerName)」的新课表"
        }
        return "将课表二维码放入框内"
    }

    init(updatingPeerName: String? = nil, onDecoded: @escaping (TimetableShareCodec.Payload) -> Void) {
        self.updatingPeerName = updatingPeerName
        self.onDecoded = onDecoded
        if let updatingPeerName, !updatingPeerName.isEmpty {
            _statusText = State(initialValue: "扫描「\(updatingPeerName)」的新课表")
        } else {
            _statusText = State(initialValue: "将课表二维码放入框内")
        }
    }

    private enum StatusKind {
        case normal
        case locked
        case warning
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            GeometryReader { fullProxy in
                let fullSize = fullProxy.size
                let defaultRect = defaultReticleRect(in: fullSize)
                let breathingInset: CGFloat = isLocked ? 0 : (breathing ? -3.5 : 2.5)
                let activeRect = lockedRect ?? defaultRect.insetBy(dx: breathingInset, dy: breathingInset)

                ZStack {
                    if controller.authorizationState == .authorized && controller.isCameraAvailable {
                        QRCameraPreviewRepresentable(
                            controller: controller,
                            onTapFocus: { viewPoint, devicePoint in
                                controller.focus(at: devicePoint)
                                triggerFocusIndicator(at: viewPoint)
                            }
                        )

                        scannerMask(cutout: activeRect)
                            .allowsHitTesting(false)

                        reticleOverlay(rect: activeRect)
                            .allowsHitTesting(false)

                        if let point = focusIndicatorPoint {
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color(red: 1.0, green: 0.84, blue: 0.12), lineWidth: 1.5)
                                .frame(width: 68, height: 68)
                                .position(point)
                                .opacity(focusIndicatorOpacity)
                                .allowsHitTesting(false)
                        }
                    } else {
                        cameraUnavailableView
                    }
                }
                .onAppear {
                    controller.onDetect = { rawCode, bounds in
                        handleCameraDetection(rawCode: rawCode, rawBounds: bounds, in: fullSize)
                    }
                    controller.prepareAndStart()
                    withAnimation(.easeInOut(duration: 1.55).repeatForever(autoreverses: true)) {
                        breathing = true
                    }
                }
                .onDisappear {
                    resetFeedbackTask?.cancel()
                    controller.stop()
                }
            }
            .ignoresSafeArea()

            overlayControls
        }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            selectedPhoto = nil
            Task { await handlePickedPhoto(item) }
        }
        .statusBarHidden(false)
        .preferredColorScheme(.dark)
    }

    // MARK: - 取景框与遮罩

    private func defaultReticleRect(in size: CGSize) -> CGRect {
        let side = min(size.width * 0.66, size.height * 0.34, 264)
        let x = (size.width - side) / 2
        let y = (size.height - side) / 2 - 20
        return CGRect(x: x, y: y, width: side, height: side)
    }

    private func clampedLockedRect(_ raw: CGRect, in size: CGSize) -> CGRect {
        let padded = raw.insetBy(dx: -12, dy: -12)
        let minSide: CGFloat = 92
        let maxW = size.width - 36
        let maxH = size.height - 200
        let width = min(max(padded.width, minSide), maxW)
        let height = min(max(padded.height, minSide), maxH)
        let midX = min(max(padded.midX, width / 2 + 18), size.width - width / 2 - 18)
        let midY = min(max(padded.midY, height / 2 + 110), size.height - height / 2 - 130)
        return CGRect(x: midX - width / 2, y: midY - height / 2, width: width, height: height)
    }

    private func scannerMask(cutout: CGRect) -> some View {
        ScannerDimMaskShape(cutout: cutout, cornerRadius: isLocked ? 14 : 24)
            .fill(Color.black.opacity(isLocked ? 0.22 : 0.44), style: FillStyle(eoFill: true))
            .animation(
                isLocked ? .spring(response: 0.34, dampingFraction: 0.74) : .easeInOut(duration: 1.55),
                value: cutout
            )
            .animation(.easeOut(duration: 0.22), value: isLocked)
    }

    private func reticleOverlay(rect: CGRect) -> some View {
        let bracketColor: Color = {
            switch statusKind {
            case .normal: return .white
            case .locked: return Color(red: 1.0, green: 0.84, blue: 0.12)
            case .warning: return Color(red: 1.0, green: 0.42, blue: 0.32)
            }
        }()

        let lockScale: CGFloat = (isLocked && lockPulse) ? 1.04 : 1.0

        return ZStack {
            if isLocked {
                RoundedRectangle(cornerRadius: 14)
                    .fill(bracketColor.opacity(lockPulse ? 0.20 : 0.06))
                    .frame(width: rect.width, height: rect.height)
            }

            ScannerCornerBracketsShape(
                cornerRadius: isLocked ? 14 : 24,
                armLength: min(34, min(rect.width, rect.height) * 0.26)
            )
            .stroke(
                bracketColor,
                style: StrokeStyle(lineWidth: isLocked ? 4.5 : 3.8, lineCap: .round, lineJoin: .round)
            )
            .frame(width: rect.width, height: rect.height)
            .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
        }
        .scaleEffect(lockScale)
        .modifier(HorizontalShakeEffect(animatableData: shakePhase))
        .position(x: rect.midX, y: rect.midY)
        .animation(
            isLocked ? .spring(response: 0.34, dampingFraction: 0.74) : .easeInOut(duration: 1.55),
            value: rect
        )
        .animation(.easeInOut(duration: 0.20), value: statusKind)
    }

    // MARK: - 顶部与底部悬浮控件

    private var overlayControls: some View {
        VStack {
            HStack(spacing: 12) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("关闭")

                Spacer(minLength: 0)

                HStack(spacing: 6) {
                    if isReadingPhoto {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(.white)
                    } else if statusKind == .locked {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.12))
                    } else if statusKind == .warning {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.35))
                    }
                    Text(statusText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.ultraThinMaterial, in: Capsule())
                .animation(.easeInOut(duration: 0.2), value: statusText)

                Spacer(minLength: 0)

                Color.clear.frame(width: 40, height: 40)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            Spacer()

            VStack(spacing: 16) {
                Text("对方需更新至 iOS 1.1.10 / Android 1.1.14 或以上版本才能生成课表二维码")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.76))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)

                HStack(spacing: 28) {
                    if controller.hasTorch && controller.authorizationState == .authorized {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            controller.toggleTorch()
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: controller.isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(controller.isTorchOn ? .black : .white)
                                    .frame(width: 56, height: 56)
                                    .background(
                                        controller.isTorchOn
                                            ? AnyShapeStyle(Color(red: 1.0, green: 0.84, blue: 0.12))
                                            : AnyShapeStyle(.ultraThinMaterial),
                                        in: Circle()
                                    )
                                Text(controller.isTorchOn ? "已开启" : "手电筒")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.9))
                                    .lineLimit(1)
                            }
                            .frame(width: 80)
                        }
                        .buttonStyle(.plain)
                        .animation(.easeInOut(duration: 0.18), value: controller.isTorchOn)
                    }

                    PhotosPicker(selection: $selectedPhoto, matching: .images, photoLibrary: .shared()) {
                        VStack(spacing: 6) {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 56, height: 56)
                                .background(.ultraThinMaterial, in: Circle())
                            Text("从相册识别")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.white.opacity(0.9))
                                .lineLimit(1)
                        }
                        .frame(width: 80)
                    }
                    .buttonStyle(.plain)
                    .disabled(isReadingPhoto || isLocked)
                }
            }
            .padding(.bottom, 24)
        }
    }

    // MARK: - 无相机/权限引导

    private var cameraUnavailableView: some View {
        VStack(spacing: 18) {
            Image(systemName: controller.isCameraAvailable ? "camera.fill" : "qrcode.viewfinder")
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(.white.opacity(0.8))

            Text(controller.isCameraAvailable ? "需要相机权限以扫描课表二维码" : "当前设备无法使用相机")
                .font(.headline)
                .foregroundStyle(.white)

            Text("你也可以直接点下方「从相册识别」，选取好友发来的课表二维码图片。")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 36)

            if controller.isCameraAvailable && controller.authorizationState == .denied {
                Button("前往设置开启相机") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 1.0, green: 0.84, blue: 0.12))
                .foregroundStyle(.black)
            }
        }
        .padding(.bottom, 50)
    }

    // MARK: - 识别与反馈

    private func handleCameraDetection(rawCode: String, rawBounds: CGRect?, in size: CGSize) {
        guard !isLocked else { return }
        do {
            let payload = try TimetableShareCodec.decode(rawCode)
            triggerSuccessLock(payload: payload, rawBounds: rawBounds, in: size)
        } catch {
            let now = Date()
            if rawCode == lastRejectedCode, now.timeIntervalSince(lastRejectedAt) < 1.8 {
                return
            }
            lastRejectedCode = rawCode
            lastRejectedAt = now
            showTransientWarning(error.localizedDescription)
        }
    }

    private func triggerSuccessLock(payload: TimetableShareCodec.Payload, rawBounds: CGRect?, in size: CGSize) {
        resetFeedbackTask?.cancel()
        controller.pauseDetection()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        withAnimation(.spring(response: 0.34, dampingFraction: 0.72)) {
            isLocked = true
            statusKind = .locked
            statusText = "已识别 \(payload.nickname) 的课表"
            if let rawBounds, rawBounds.width > 10, rawBounds.height > 10 {
                lockedRect = clampedLockedRect(rawBounds, in: size)
            }
            lockPulse = true
        }

        Task {
            try? await Task.sleep(for: .milliseconds(160))
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.18)) {
                    lockPulse = false
                }
            }
            try? await Task.sleep(for: .milliseconds(220))
            await MainActor.run {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onDecoded(payload)
            }
        }
    }

    private func handlePickedPhoto(_ item: PhotosPickerItem) async {
        isReadingPhoto = true
        statusKind = .normal
        statusText = "正在识别图片…"
        defer { isReadingPhoto = false }

        guard let data = try? await item.loadTransferable(type: Data.self) else {
            showTransientWarning("未能读取所选图片")
            return
        }

        let strings = await TimetableQRCodeService.detectQRCodeStrings(in: data)
        guard !strings.isEmpty else {
            showTransientWarning("图片中未识别到二维码")
            return
        }

        let prioritized = strings.sorted { lhs, rhs in
            let lMatch = lhs.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(TimetableShareCodec.prefix)
            let rMatch = rhs.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(TimetableShareCodec.prefix)
            return lMatch && !rMatch
        }

        var lastError: Error = TimetableShareCodec.ShareError.notXATuneCode
        for candidate in prioritized {
            do {
                let payload = try TimetableShareCodec.decode(candidate)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onDecoded(payload)
                return
            } catch {
                lastError = error
            }
        }
        showTransientWarning(lastError.localizedDescription)
    }

    private func showTransientWarning(_ message: String) {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        statusKind = .warning
        statusText = message
        withAnimation(.easeInOut(duration: 0.36)) {
            shakePhase += 1
        }
        resetFeedbackTask?.cancel()
        resetFeedbackTask = Task {
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard !isLocked else { return }
                statusKind = .normal
                statusText = defaultStatusText
            }
        }
    }

    private func triggerFocusIndicator(at point: CGPoint) {
        focusIndicatorPoint = point
        focusIndicatorOpacity = 1
        withAnimation(.easeOut(duration: 0.7).delay(0.25)) {
            focusIndicatorOpacity = 0
        }
    }
}

// MARK: - 动效与形状

private struct ScannerDimMaskShape: Shape {
    var cutout: CGRect
    var cornerRadius: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(
                AnimatablePair(cutout.origin.x, cutout.origin.y),
                AnimatablePair(cutout.size.width, cutout.size.height)
            )
        }
        set {
            cutout = CGRect(
                x: newValue.first.first,
                y: newValue.first.second,
                width: newValue.second.first,
                height: newValue.second.second
            )
        }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        path.addRoundedRect(in: cutout, cornerSize: CGSize(width: cornerRadius, height: cornerRadius))
        return path
    }
}

/// 仿 iOS 代码扫描器四角圆弧括号
private struct ScannerCornerBracketsShape: Shape {
    var cornerRadius: CGFloat
    var armLength: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(cornerRadius, min(rect.width, rect.height) / 3)
        let arm = max(armLength, r + 6)
        var path = Path()

        // 左上
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + arm))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + arm, y: rect.minY))

        // 右上
        path.move(to: CGPoint(x: rect.maxX - arm, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + arm))

        // 右下
        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - arm))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - arm, y: rect.maxY))

        // 左下
        path.move(to: CGPoint(x: rect.minX + arm, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - arm))

        return path
    }
}

private struct HorizontalShakeEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let offset = sin(animatableData * .pi * 4) * 8
        return ProjectionTransform(CGAffineTransform(translationX: offset, y: 0))
    }
}

// MARK: - 相机与 AVFoundation 会话封装

@MainActor
final class QRScannerSessionController: ObservableObject {
    enum AuthorizationState {
        case undetermined
        case authorized
        case denied
    }

    @Published var authorizationState: AuthorizationState = .undetermined
    @Published var isCameraAvailable = true
    @Published var hasTorch = false
    @Published var isTorchOn = false

    var onDetect: ((String, CGRect?) -> Void)?

    private let worker = CameraCaptureWorker()
    weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var detectionPaused = false

    var session: AVCaptureSession { worker.session }

    init() {
        worker.onMetadataObject = { [weak self] codeObject, value in
            Task { @MainActor [weak self] in
                guard let self, !self.detectionPaused else { return }
                let transformed = self.previewLayer?.transformedMetadataObject(for: codeObject)
                self.onDetect?(value, transformed?.bounds)
            }
        }
    }

    func prepareAndStart() {
        detectionPaused = false
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            authorizationState = .authorized
            startWorker()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    self.authorizationState = granted ? .authorized : .denied
                    if granted { self.startWorker() }
                }
            }
        default:
            authorizationState = .denied
        }
    }

    func pauseDetection() {
        detectionPaused = true
    }

    func stop() {
        isTorchOn = false
        worker.stop()
    }

    func toggleTorch() {
        let next = !isTorchOn
        worker.setTorch(next) { [weak self] active in
            Task { @MainActor in
                self?.isTorchOn = active
            }
        }
    }

    func focus(at devicePoint: CGPoint) {
        worker.focus(at: devicePoint)
    }

    private func startWorker() {
        worker.configureAndStart { [weak self] available, torchAvailable in
            Task { @MainActor in
                guard let self else { return }
                self.isCameraAvailable = available
                self.hasTorch = torchAvailable
            }
        }
    }
}

private final class CameraCaptureWorker: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    var onMetadataObject: ((AVMetadataMachineReadableCodeObject, String) -> Void)?

    private let queue = DispatchQueue(label: "com.cell.xatuapp.qrscanner.session")
    private var isConfigured = false

    func configureAndStart(completion: @escaping @Sendable (Bool, Bool) -> Void) {
        queue.async {
            if !self.isConfigured {
                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                      let input = try? AVCaptureDeviceInput(device: device) else {
                    completion(false, false)
                    return
                }

                self.session.beginConfiguration()
                self.session.sessionPreset = .high
                if self.session.canAddInput(input) {
                    self.session.addInput(input)
                }

                let output = AVCaptureMetadataOutput()
                if self.session.canAddOutput(output) {
                    self.session.addOutput(output)
                    output.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
                    if output.availableMetadataObjectTypes.contains(.qr) {
                        output.metadataObjectTypes = [.qr]
                    }
                }
                self.session.commitConfiguration()

                do {
                    try device.lockForConfiguration()
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                    if device.isAutoFocusRangeRestrictionSupported {
                        device.autoFocusRangeRestriction = .near
                    }
                    device.unlockForConfiguration()
                } catch {
                    // 默认对焦配置即可
                }

                self.isConfigured = true
                completion(true, device.hasTorch)
            }

            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func stop() {
        queue.async {
            if let input = self.session.inputs.first as? AVCaptureDeviceInput, input.device.hasTorch {
                do {
                    try input.device.lockForConfiguration()
                    input.device.torchMode = .off
                    input.device.unlockForConfiguration()
                } catch {}
            }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func setTorch(_ enabled: Bool, completion: @escaping @Sendable (Bool) -> Void) {
        queue.async {
            guard let input = self.session.inputs.first as? AVCaptureDeviceInput else { return }
            let device = input.device
            guard device.hasTorch else { return }
            do {
                try device.lockForConfiguration()
                device.torchMode = enabled ? .on : .off
                device.unlockForConfiguration()
                completion(enabled)
            } catch {}
        }
    }

    func focus(at devicePoint: CGPoint) {
        queue.async {
            guard let input = self.session.inputs.first as? AVCaptureDeviceInput else { return }
            let device = input.device
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = devicePoint
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported {
                    device.exposurePointOfInterest = devicePoint
                    device.exposureMode = .continuousAutoExposure
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let codeObject = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = codeObject.stringValue,
              !value.isEmpty else { return }
        onMetadataObject?(codeObject, value)
    }
}

private struct QRCameraPreviewRepresentable: UIViewRepresentable {
    let controller: QRScannerSessionController
    let onTapFocus: (CGPoint, CGPoint) -> Void

    func makeUIView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView()
        view.previewLayer.session = controller.session
        view.previewLayer.videoGravity = .resizeAspectFill
        controller.previewLayer = view.previewLayer

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {
        controller.previewLayer = uiView.previewLayer
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onTapFocus: onTapFocus)
    }

    final class Coordinator: NSObject {
        let onTapFocus: (CGPoint, CGPoint) -> Void

        init(onTapFocus: @escaping (CGPoint, CGPoint) -> Void) {
            self.onTapFocus = onTapFocus
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? PreviewContainerView else { return }
            let point = recognizer.location(in: view)
            let devicePoint = view.previewLayer.captureDevicePointConverted(fromLayerPoint: point)
            onTapFocus(point, devicePoint)
        }
    }

    final class PreviewContainerView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
