import SwiftUI

/// 研究生模式下按需绑定/管理独立统一身份认证（CAS）密码。
struct GraduateCASBindSheet: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var submitting = false
    @State private var errorMessage: String?
    @FocusState private var focused: Bool

    private var canSubmit: Bool {
        !submitting && !password.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("学号", value: app.studentID.isEmpty ? "—" : app.studentID)
                    SecureField(
                        app.isGraduateCASBound ? "输入新的统一身份认证密码" : "输入统一身份认证密码",
                        text: $password
                    )
                    .textContentType(.password)
                    .focused($focused)
                    .submitLabel(.go)
                    .onSubmit(submit)
                } header: {
                    Text(app.isGraduateCASBound ? "更新统一身份认证" : "绑定统一身份认证")
                } footer: {
                    Text("电费、图书馆、请销假、校园网充值与一网通办使用统一身份认证，密码与研究生系统独立。")
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.circle")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        submit()
                    } label: {
                        HStack {
                            Spacer()
                            if submitting {
                                ProgressView()
                            } else {
                                Text(app.isGraduateCASBound ? "验证并更新" : "验证并绑定")
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .disabled(!canSubmit)
                }

                if app.isGraduateCASBound {
                    Section {
                        Button("解除绑定", role: .destructive) {
                            app.unbindGraduateCAS()
                            dismiss()
                        }
                        .disabled(submitting)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background {
                ZStack {
                    Color(.systemGroupedBackground).ignoresSafeArea()
                    XAmbientTopGlow(color: .indigo, secondaryColor: .blue, height: 180)
                }
            }
            .navigationTitle(app.isGraduateCASBound ? "统一身份认证" : "绑定统一身份认证")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        app.cancelGraduateCASBind()
                        dismiss()
                    }
                    .disabled(submitting)
                }
            }
            .onAppear {
                focused = true
            }
        }
    }

    private func submit() {
        guard canSubmit else { return }
        let input = password
        submitting = true
        errorMessage = nil
        Task {
            do {
                try await app.bindGraduateCAS(password: input)
                dismiss()
            } catch AppError.needCaptcha {
                errorMessage = "当前统一身份认证需要验证码或动态码验证，请稍后再试或先在网页完成验证。"
            } catch {
                errorMessage = error.localizedDescription.isEmpty ? "统一身份认证验证失败，请检查密码" : error.localizedDescription
            }
            submitting = false
        }
    }
}
