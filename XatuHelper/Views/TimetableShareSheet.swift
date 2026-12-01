import SwiftUI
import UIKit

/// 展示并分享「我的课表二维码」页面：
/// 支持切换「仅共享忙闲状态」、高密度时可选精简教师名，支持系统分享二维码卡片图（免权限直接发微信/存图）。
struct TimetableShareSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var nickname = ""
    @State private var busyOnly = false
    @State private var omitTeachers = false
    @State private var previousBrightness: CGFloat?

    private var shareableOccurrences: [CourseOccurrence] {
        app.shareableSelfOccurrences
    }

    private var encodedOutcome: Result<TimetableShareCodec.EncodedResult, Error> {
        let mode: PeerShareMode = busyOnly ? .busyOnly : .full
        let effectiveName = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return Result {
            try TimetableShareCodec.encode(
                memberID: app.selfShareMemberID,
                nickname: effectiveName.isEmpty ? "同学" : effectiveName,
                semesterID: app.activeTimetableSemesterID,
                semesterName: app.semesterName,
                occurrences: shareableOccurrences,
                mode: mode,
                includeTeachers: !omitTeachers,
                excludeHiddenCourses: true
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
            mode: busyOnly ? .busyOnly : .full
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    qrCardSection
                    optionsSection
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("分享我的课表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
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
                Text("\(nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "我的" : nickname.trimmingCharacters(in: .whitespacesAndNewlines))的课表")
                    .font(.headline)
                Text("\(app.semesterName) · \(busyOnly ? "仅忙闲" : "完整课表")")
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

                if encoded.isDenseForQR && !busyOnly {
                    Label(
                        omitTeachers
                            ? "当前课程较多，可改用「仅共享忙闲」让二维码更易识别"
                            : "当前课程较多，可在下方开启「精简教师名」或「仅共享忙闲」提高扫码速度",
                        systemImage: "info.circle"
                    )
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                }

                if let card = shareCardImage {
                    let previewName = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
                    ShareLink(
                        item: Image(uiImage: card),
                        preview: SharePreview(
                            "\(previewName.isEmpty ? "我的" : previewName)的课表二维码",
                            image: Image(uiImage: card)
                        )
                    ) {
                        Label("分享或保存二维码图片", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.top, 4)
                }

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
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }

    private var optionsSection: some View {
        VStack(spacing: 0) {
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
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().padding(.leading, 16)

            Toggle(isOn: $busyOnly.animation(.easeInOut(duration: 0.2))) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("仅共享忙闲状态")
                    Text("隐藏课程名、教师与教室，只显示是否有课")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)

            if !busyOnly {
                let showCompactOption: Bool = {
                    if omitTeachers { return true }
                    switch encodedOutcome {
                    case .success(let encoded): return encoded.isDenseForQR
                    case .failure(let err as TimetableShareCodec.ShareError): return err == .payloadTooLarge
                    default: return false
                    }
                }()
                if showCompactOption {
                    Divider().padding(.leading, 16)
                    Toggle(isOn: $omitTeachers.animation(.easeInOut(duration: 0.2))) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("精简教师信息")
                            Text("减少二维码密度，扫码更快更稳")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                }
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
