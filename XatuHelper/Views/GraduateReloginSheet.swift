import SwiftUI

/// 研究生系统会话过期时弹出，用保存的学号和密码配合新验证码续期。
struct GraduateReloginSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var captcha = ""
    @State private var session: GraduateService.LoginSession?
    @State private var loadingCaptcha = false
    @State private var captchaFailed = false
    @FocusState private var focused: Bool

    private var canSubmit: Bool {
        !app.isLoading && session != nil && !captcha.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("学号", value: app.studentID)
                    HStack(spacing: 12) {
                        TextField("输入图形验证码", text: $captcha)
                            .keyboardType(.asciiCapable)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focused)
                            .submitLabel(.go)
                            .onSubmit(submit)

                        Button {
                            Task { await reloadCaptcha() }
                        } label: {
                            Group {
                                if let data = session?.captchaData, let image = UIImage(data: data) {
                                    Image(uiImage: image)
                                        .resizable()
                                        .interpolation(.none)
                                        .scaledToFit()
                                } else if loadingCaptcha {
                                    ProgressView()
                                } else {
                                    Text(captchaFailed ? "点击重试" : "加载中")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(width: 88, height: 34)
                            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: XRadius.badge, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(loadingCaptcha || app.isLoading)
                    }
                } header: {
                    Text("研究生系统登录已过期")
                } footer: {
                    Text("请输入图片验证码继续同步课表和成绩，点击图片可刷新。")
                }

                Section {
                    Button {
                        submit()
                    } label: {
                        HStack {
                            Spacer()
                            if app.isLoading {
                                ProgressView()
                            } else {
                                Text("验证并继续")
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .disabled(!canSubmit)
                }

                Section {
                    Button("退出并重新登录", role: .destructive) {
                        app.showsGraduateRelogin = false
                        app.logout()
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background {
                ZStack {
                    Color(.systemGroupedBackground).ignoresSafeArea()
                    XAmbientTopGlow(color: .blue, secondaryColor: .indigo, height: 180)
                }
            }
            .navigationTitle("会话续期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        app.showsGraduateRelogin = false
                        dismiss()
                    }
                }
            }
            .task {
                await reloadCaptcha()
                focused = true
            }
        }
    }

    private func reloadCaptcha() async {
        guard !loadingCaptcha else { return }
        loadingCaptcha = true
        captchaFailed = false
        do {
            session = try await app.prepareGraduateLoginSession()
        } catch {
            session = nil
            captchaFailed = true
        }
        loadingCaptcha = false
    }

    private func submit() {
        guard canSubmit, let session else { return }
        let code = captcha
        Task {
            let ok = await app.reloginGraduate(captcha: code, session: session)
            if ok {
                dismiss()
            } else {
                captcha = ""
                await reloadCaptcha()
            }
        }
    }
}
