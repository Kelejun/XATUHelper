import LinkPresentation
import SwiftUI
import UIKit

/// 展示并分享「我的课表二维码」页面：
/// 支持独立开关课程名称、教室地点、任课教师（全部关闭即为仅忙闲），支持系统分享二维码卡片图。
struct TimetableShareSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var nickname = ""
    @State private var includeCourseName = true
    @State private var includeRoom = true
    @State private var includeTeacher = true
    @State private var previousBrightness: CGFloat?
    @State private var activeShareCard: ShareCardPayload?

    private var contentOptions: TimetableShareCodec.ShareContentOptions {
        TimetableShareCodec.ShareContentOptions(
            includeCourseName: includeCourseName,
            includeRoom: includeRoom,
            includeTeacher: includeTeacher
        )
    }

    private var shareableOccurrences: [CourseOccurrence] {
        app.shareableSelfOccurrences
    }

    private var encodedOutcome: Result<TimetableShareCodec.EncodedResult, Error> {
        let effectiveName = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return Result {
            try TimetableShareCodec.encode(
                memberID: app.selfShareMemberID,
                nickname: effectiveName.isEmpty ? "同学" : effectiveName,
                semesterID: app.activeTimetableSemesterID,
                semesterName: app.semesterName,
                occurrences: shareableOccurrences,
                options: contentOptions,
                excludeHiddenCourses: true,
                weekOneMonday: PeerTimetable.formatWeekOneMonday(app.weekOneMonday),
                schoolName: app.shareSchoolName,
                periodSchedule: app.periodSchedule
            )
        }
    }

    private var qrImage: UIImage? {
        guard case .success(let encoded) = encodedOutcome else { return nil }
        return TimetableQRCodeService.generateQRImage(from: encoded.text, dimension: 840)
    }

    private var shareCardImage: UIImage? {
        guard let qrImage else { return nil }
        return TimetableQRCodeService.renderShareCard(
            qrImage: qrImage,
            nickname: nickname,
            semesterName: app.semesterName,
            contentLabel: contentOptions.summaryLabel
        )
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Color(.systemGroupedBackground)
                    .ignoresSafeArea()
                XAmbientTopGlow(height: 180)

                ScrollView {
                    VStack(spacing: 14) {
                        qrCardSection
                        nicknameSection
                        shareContentSection
                        privacyNoticeSection
                    }
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("分享我的课表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("关闭")
                }
            }
            .onAppear {
                nickname = app.selfShareNickname
                if let screen = activeScreen {
                    let current = screen.brightness
                    if current < 0.72 {
                        previousBrightness = current
                        screen.brightness = 0.82
                    }
                }
            }
            .onDisappear {
                app.saveSelfShareNickname(nickname)
                if let previousBrightness, let screen = activeScreen {
                    screen.brightness = previousBrightness
                }
            }
            .sheet(item: $activeShareCard) { payload in
                ShareCardActivitySheet(payload: payload)
                    .ignoresSafeArea()
            }
        }
    }

    private var activeScreen: UIScreen? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?.screen
            ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.screen
    }

    @ViewBuilder
    private var qrCardSection: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                let displayName = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
                Text(displayName.isEmpty ? "我的课表" : "\(displayName)的课表")
                    .font(.headline)
                Text("\(app.semesterName) · \(contentOptions.summaryLabel)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            switch encodedOutcome {
            case .success(let encoded):
                if let qrImage {
                    Image(uiImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 268, maxHeight: 268)
                        .padding(12)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 16))
                        .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
                }

                if encoded.isDenseForQR && !contentOptions.isBusyOnly {
                    Label("当前二维码较密集，可关闭部分共享项提高扫码速度", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                }

                if let card = shareCardImage {
                    let previewName = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
                    let title = previewName.isEmpty ? "我的课表二维码" : "\(previewName)的课表二维码"
                    Button {
                        activeShareCard = ShareCardPayload(image: card, title: title)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                            Text("分享或保存二维码图片")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 4)
                }

                Text("对方需更新至 App 1.2.0 或以上才能扫码导入此课表")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

            case .failure(let error):
                VStack(spacing: 10) {
                    Image(systemName: "qrcode")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text(error.localizedDescription)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .xCard(tint: .accentColor, tintStrength: 0.06, cornerRadius: XRadius.card)
    }

    private var nicknameSection: some View {
        HStack {
            Text("显示昵称")
            Spacer()
            TextField("对方看到的称呼", text: $nickname)
                .multilineTextAlignment(.trailing)
                .submitLabel(.done)
                .onChange(of: nickname) { _, newValue in
                    if newValue.count > 20 {
                        nickname = String(newValue.prefix(20))
                    }
                    app.saveSelfShareNickname(nickname)
                }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .xCard(cornerRadius: XRadius.card)
    }

    private var shareContentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 12) {
                XCardHeader(
                    systemName: "slider.horizontal.3",
                    tint: .accentColor,
                    title: "共享内容",
                    showsChevron: false
                )

                VStack(spacing: 0) {
                    Toggle("课程名称", isOn: $includeCourseName.animation(.easeInOut(duration: 0.18)))
                        .padding(.vertical, 8)

                    Divider()

                    Toggle("教室地点", isOn: $includeRoom.animation(.easeInOut(duration: 0.18)))
                        .padding(.vertical, 8)

                    Divider()

                    Toggle("任课教师", isOn: $includeTeacher.animation(.easeInOut(duration: 0.18)))
                        .padding(.vertical, 8)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 18)
            .xCard(cornerRadius: XRadius.card)

            Text(contentOptions.isBusyOnly ? "已关闭全部详情，对方仅可见有课与空闲时段。" : "关闭全部选项时仅共享有课与空闲时段。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
        }
    }

    private var privacyNoticeSection: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.shield")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text("隐私保护提示")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text("二维码在本机离线生成，不经过服务器，不包含学号、密码或教务凭据。请仅将课表二维码分享给信任的朋友，避免在公开场合发布含教室信息的完整课表。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .xCard(cornerRadius: XRadius.card)
    }
}

private struct ShareCardPayload: Identifiable {
    let id = UUID()
    let image: UIImage
    let title: String
}

private final class ShareCardItemSource: NSObject, UIActivityItemSource {
    private let image: UIImage
    private let title: String

    init(image: UIImage, title: String) {
        self.image = image
        self.title = title
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        image
    }

    func activityViewController(_ activityViewController: UIActivityViewController, itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
        image
    }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = title
        metadata.imageProvider = NSItemProvider(object: image)
        return metadata
    }
}

private struct ShareCardActivitySheet: UIViewControllerRepresentable {
    let payload: ShareCardPayload

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let source = ShareCardItemSource(image: payload.image, title: payload.title)
        return UIActivityViewController(activityItems: [source], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
