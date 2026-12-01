import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision

/// 零三方依赖的二维码生成与图片识别服务：
/// 生成用 CoreImage，相册识图用 Vision。
enum TimetableQRCodeService {
    private static let ciContext = CIContext()

    /// 生成锐利高清二维码（带标准白边静区，ECC L 以获得最疏松的码面）
    static func generateQRImage(from text: String, dimension: CGFloat = 900) -> UIImage? {
        guard let data = text.data(using: .ascii) ?? text.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "L"

        guard let outputImage = filter.outputImage else { return nil }
        let extent = outputImage.extent.integral
        guard extent.width > 0, extent.height > 0 else { return nil }

        let quietModules: CGFloat = 2
        let totalModules = extent.width + quietModules * 2
        let modulePixels = max(1, floor(dimension / totalModules))
        let imageSide = Int(totalModules * modulePixels)
        let qrPixels = Int(extent.width * modulePixels)
        let marginPixels = (imageSide - qrPixels) / 2

        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: modulePixels, y: modulePixels))
        guard let cgQR = ciContext.createCGImage(scaled, from: scaled.extent) else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: imageSide, height: imageSide), format: format)
        return renderer.image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: imageSide, height: imageSide))
            ctx.cgContext.interpolationQuality = .none
            UIImage(cgImage: cgQR).draw(in: CGRect(x: marginPixels, y: marginPixels, width: qrPixels, height: qrPixels))
        }
    }

    /// 渲染可保存、可转发的课表二维码卡片图
    static func renderShareCard(
        qrImage: UIImage,
        nickname: String,
        semesterName: String,
        contentLabel: String
    ) -> UIImage {
        let cardWidth: CGFloat = 1080
        let cardHeight: CGFloat = 1360
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: cardWidth, height: cardHeight), format: format)

        return renderer.image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.96, green: 0.97, blue: 0.98, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: cardWidth, height: cardHeight))

            let cardRect = CGRect(x: 64, y: 64, width: cardWidth - 128, height: cardHeight - 128)
            let cardPath = UIBezierPath(roundedRect: cardRect, cornerRadius: 48)
            UIColor.white.setFill()
            cardPath.fill()

            let titleStyle = NSMutableParagraphStyle()
            titleStyle.alignment = .center
            titleStyle.lineBreakMode = .byTruncatingTail

            let displayName = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
            let titleText = (displayName.isEmpty ? "我的课表" : "\(displayName)的课表") as NSString
            titleText.draw(
                in: CGRect(x: 112, y: 122, width: cardWidth - 224, height: 64),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 48, weight: .bold),
                    .foregroundColor: UIColor(red: 0.10, green: 0.12, blue: 0.16, alpha: 1),
                    .paragraphStyle: titleStyle,
                ]
            )

            let subtitle = "\(semesterName) · \(contentLabel)" as NSString
            subtitle.draw(
                in: CGRect(x: 112, y: 194, width: cardWidth - 224, height: 40),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 28, weight: .medium),
                    .foregroundColor: UIColor(red: 0.42, green: 0.46, blue: 0.52, alpha: 1),
                    .paragraphStyle: titleStyle,
                ]
            )

            let qrSide: CGFloat = 780
            let qrRect = CGRect(x: (cardWidth - qrSide) / 2, y: 278, width: qrSide, height: qrSide)
            cg.interpolationQuality = .none
            qrImage.draw(in: qrRect)

            let footer = "使用 XATune（iOS 1.1.10 / Android 1.1.14 及以上）扫码或从相册导入" as NSString
            footer.draw(
                in: CGRect(x: 92, y: 1120, width: cardWidth - 184, height: 48),
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: 24, weight: .regular),
                    .foregroundColor: UIColor(red: 0.45, green: 0.49, blue: 0.55, alpha: 1),
                    .paragraphStyle: titleStyle,
                ]
            )
        }
    }

    /// 使用 Vision 从图片数据中识别二维码（优先返回带 XATUNE1: 前缀的码）
    static func detectQRCodeStrings(in imageData: Data) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            guard let image = UIImage(data: imageData),
                  let cgImage = image.cgImage else { return [] }

            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            let orientation = cgImagePropertyOrientation(from: image.imageOrientation)
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
            do {
                try handler.perform([request])
            } catch {
                return []
            }
            let payloads = (request.results ?? [])
                .compactMap(\.payloadStringValue)
                .filter { !$0.isEmpty }
            return payloads
        }.value
    }

    private static func cgImagePropertyOrientation(from orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}
