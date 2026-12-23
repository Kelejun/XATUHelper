import SwiftUI

struct LoginView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedIdentity: CampusIdentity = Preferences.campusIdentity
    @State private var username = ""
    @State private var password = ""
    @State private var captcha = ""
    @State private var graduateSession: GraduateService.LoginSession?
    @State private var captchaLoading = false
    @State private var captchaFailed = false
    @State private var showAbout = false
    @State private var appeared = false
    @FocusState private var focused: Field?

    private enum Field { case username, password, captcha }

    private var canSubmit: Bool {
        guard !app.isLoading,
              !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !password.isEmpty else {
            return false
        }
        if selectedIdentity == .graduate {
            return graduateSession != nil && !captcha.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return true
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        header
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared ? 0 : 18)

                        VStack(alignment: .leading, spacing: 14) {
                            identityPicker
                            credentialsCard
                            submitButton
                            securityNote
                        }
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 24)

                        VStack(spacing: 12) {
                            standaloneCard
                            demoCard
                        }
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 28)

                        Spacer(minLength: 20)

                        footerLinks
                            .opacity(appeared ? 1 : 0)
                    }
                    .padding(.horizontal, proxy.size.width >= 600 ? 28 : 20)
                    .padding(.top, proxy.size.height < 640 ? 20 : 56)
                    .padding(.bottom, 20)
                    .frame(maxWidth: 460, minHeight: proxy.size.height, alignment: .top)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .background {
                ZStack(alignment: .top) {
                    Color(.systemGroupedBackground)
                    loginBackground
                }
                .ignoresSafeArea()
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAbout = true } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("设置")
                    .disabled(app.isLoading)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    if focused == .username {
                        Button("下一步") { focused = .password }
                    } else if focused == .password, selectedIdentity == .graduate {
                        Button("下一步") { focused = .captcha }
                    }
                    Spacer()
                    Button("完成") { focused = nil }
                }
            }
            .sheet(isPresented: $showAbout) {
                AboutSheet()
            }
        }
        .onAppear {
            if username.isEmpty, !app.isStandaloneMode, app.studentID != AppState.standaloneAccountID {
                username = app.studentID
            }
            if selectedIdentity == .graduate && graduateSession == nil {
                Task { await reloadCaptcha() }
            }
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.smooth(duration: 0.6)) {
                    appeared = true
                }
            }
        }
        .onChange(of: selectedIdentity) { _, next in
            captcha = ""
            if next == .graduate {
                Task { await reloadCaptcha() }
            }
        }
    }

    // MARK: - 顶部品牌区

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            brandMark
            VStack(alignment: .leading, spacing: 6) {
                Text("XATune")
                    .font(.largeTitle.bold())
                Text(selectedIdentity == .graduate ? "使用研究生管理信息系统登录" : "使用校园统一身份认证登录")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var brandMark: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return ZStack {
            LinearGradient(
                colors: colorScheme == .dark
                    ? [Color(red: 0.14, green: 0.44, blue: 0.96), Color(red: 0.06, green: 0.30, blue: 0.78)]
                    : [Color(red: 0.08, green: 0.44, blue: 0.96), Color(red: 0.01, green: 0.33, blue: 0.84)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image("XATuneMark")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 32, height: 32)
                .foregroundStyle(.white)
        }
        .frame(width: 56, height: 56)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(.white.opacity(colorScheme == .dark ? 0.18 : 0.25), lineWidth: 0.5)
        }
        .shadow(color: Color(red: 0.01, green: 0.35, blue: 0.85).opacity(colorScheme == .dark ? 0.32 : 0.22), radius: 12, y: 6)
        .accessibilityHidden(true)
    }

    // MARK: - 账号密码卡片

    private var identityPicker: some View {
        Picker("登录身份", selection: $selectedIdentity) {
            ForEach(CampusIdentity.allCases) { identity in
                Text(identity.title).tag(identity)
            }
        }
        .pickerStyle(.segmented)
        .disabled(app.isLoading)
    }

    private var credentialsCard: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                fieldIcon("person.fill", active: focused == .username)
                TextField("学号", text: $username)
                    .textContentType(.username)
                    .keyboardType(selectedIdentity == .graduate ? .asciiCapable : .numberPad)
                    .textInputAutocapitalization(selectedIdentity == .graduate ? .characters : .never)
                    .autocorrectionDisabled()
                    .focused($focused, equals: .username)
                    .accessibilityLabel("学号")
                if !username.isEmpty && !app.isLoading {
                    Button {
                        username = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空学号")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider()
                .padding(.leading, 60)

            HStack(spacing: 12) {
                fieldIcon("lock.fill", active: focused == .password)
                SecureField(selectedIdentity == .graduate ? "研究生系统密码" : "统一身份认证密码", text: $password)
                    .textContentType(.password)
                    .focused($focused, equals: .password)
                    .submitLabel(selectedIdentity == .graduate ? .next : .go)
                    .onSubmit {
                        if selectedIdentity == .graduate {
                            focused = .captcha
                        } else {
                            submit()
                        }
                    }
                    .accessibilityLabel(selectedIdentity == .graduate ? "研究生系统密码" : "统一身份认证密码")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            if selectedIdentity == .graduate {
                Divider()
                    .padding(.leading, 60)

                HStack(spacing: 12) {
                    fieldIcon("checkmark.shield.fill", active: focused == .captcha)
                    TextField("验证码", text: $captcha)
                        .keyboardType(.asciiCapable)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused, equals: .captcha)
                        .submitLabel(.go)
                        .onSubmit(submit)
                        .accessibilityLabel("验证码")

                    captchaButton
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: shape)
        .disabled(app.isLoading)
    }

    private var captchaButton: some View {
        Button {
            Task { await reloadCaptcha() }
        } label: {
            Group {
                if let data = graduateSession?.captchaData, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.none)
                        .scaledToFit()
                } else if captchaLoading {
                    ProgressView()
                } else {
                    Text(captchaFailed ? "点击重试" : "加载中")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 88, height: 34)
            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(captchaLoading || app.isLoading)
        .accessibilityLabel("刷新验证码")
    }

    private func fieldIcon(_ systemName: String, active: Bool) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(active ? Color.accentColor : Color.secondary)
            .frame(width: 32, height: 32)
            .background(
                (active ? Color.accentColor : Color.secondary).opacity(active ? 0.14 : 0.10),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .animation(.easeInOut(duration: 0.18), value: active)
            .accessibilityHidden(true)
    }

    // MARK: - 登录按钮与提示

    private var submitButton: some View {
        Button(action: submit) {
            ZStack {
                Text("登录")
                    .font(.headline)
                    .opacity(app.isLoading ? 0 : 1)
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.white)
                    Text("登录中…")
                        .font(.headline)
                }
                .opacity(app.isLoading ? 1 : 0)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(app.isLoading ? "登录中…" : "登录")
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.roundedRectangle(radius: 16))
        .controlSize(.large)
        .disabled(!canSubmit)
    }

    private var securityNote: some View {
        Label("密码安全保存在本机钥匙串", systemImage: "lock.shield")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
    }

    // MARK: - 次要入口

    private var standaloneCard: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return Button {
            focused = nil
            app.enterStandaloneMode()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.blue)
                    .frame(width: 38, height: 38)
                    .background(Color.blue.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text("其他高校 · 免登录使用")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("免登录，支持多校课表导入、日程待办与考试管理")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: shape)
            .contentShape(.interaction, shape)
        }
        .buttonStyle(.plain)
        .disabled(app.isLoading)
    }

    private var demoCard: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return Button {
            focused = nil
            app.showsDemoAccount = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "sparkles")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.teal)
                    .frame(width: 38, height: 38)
                    .background(Color.teal.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text("体验示例")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("无需登录，可查看示例课表、考试、成绩和电费")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: shape)
            .contentShape(.interaction, shape)
        }
        .buttonStyle(.plain)
        .disabled(app.isLoading)
    }

    private var footerLinks: some View {
        HStack(spacing: 12) {
            Spacer()
            PrivacyPolicyLink()
                .font(.footnote)
                .foregroundStyle(.blue)
            Text("·")
                .font(.footnote)
                .foregroundStyle(.secondary)
            OpenSourceLicensesLink()
                .font(.footnote)
                .foregroundStyle(.blue)
            Spacer()
        }
    }

    // MARK: - 顶部渐变背景

    private var loginBackground: some View {
        LinearGradient(
            stops: [
                .init(color: Color(red: 0.16, green: 0.44, blue: 0.94).opacity(0.34), location: 0),
                .init(color: Color(red: 0.40, green: 0.66, blue: 0.98).opacity(0.16), location: 0.55),
                .init(color: Color(.systemGroupedBackground).opacity(0), location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 300)
        .frame(maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
    }

    private func submit() {
        guard canSubmit else { return }
        focused = nil
        let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if selectedIdentity == .graduate {
            guard let session = graduateSession else { return }
            let code = captcha
            Task {
                let ok = await app.loginGraduate(
                    student: cleanUser,
                    password: password,
                    captcha: code,
                    session: session
                )
                if !ok {
                    captcha = ""
                    await reloadCaptcha()
                }
            }
        } else {
            Task { await app.login(student: cleanUser, password: password) }
        }
    }

    private func reloadCaptcha() async {
        guard !captchaLoading else { return }
        captchaLoading = true
        captchaFailed = false
        do {
            graduateSession = try await app.prepareGraduateLoginSession()
        } catch {
            graduateSession = nil
            captchaFailed = true
        }
        captchaLoading = false
    }
}

#Preview {
    LoginView()
        .environmentObject(AppState())
}

struct AboutSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("showDiagnostics") private var showDiagnostics = false

    private var version: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    private var loginDiagnosticsText: String {
        let account = Preferences.studentID ?? ""
        let hasSavedPassword = !account.isEmpty && !(Keychain.loadPassword(account: account) ?? "").isEmpty
        return """
        ===== XATune 登录诊断数据 =====
        时间: \(Date())
        版本: \(version)
        提交: \(BuildInfo.commit) (\(BuildInfo.builtAt))
        身份: \(Preferences.campusIdentity.title)
        已保存密码: \(hasSavedPassword ? "是" : "否")
        教务最后一次错误: \(EamsService.lastError.isEmpty ? "无" : EamsService.lastError)
        研究生最后一次错误: \(GraduateService.lastError.isEmpty ? "无" : GraduateService.lastError)

        ===== 教务请求时间线 =====
        \(EamsService.recentEventsSummary)

        \(CASService.diagnosticDump)
        """
    }

    var body: some View {
        NavigationStack {
            List {
                Section("服务地址") {
                    LabeledContent("教务系统", value: "jwgl2018.xatu.edu.cn")
                    LabeledContent("统一认证", value: "authserver.xatu.edu.cn")
                    LabeledContent("研究生系统", value: "yjsy.xatu.edu.cn")
                }
                Section {
                    Toggle(isOn: $showDiagnostics) {
                        Label {
                            Text("显示诊断数据")
                        } icon: {
                            Image(systemName: "stethoscope")
                                .foregroundStyle(.orange)
                        }
                    }
                    if showDiagnostics {
                        DiagnosticExportButton(filenamePrefix: "XATune-login-diagnostics") {
                            loginDiagnosticsText
                        }
                    }
                } header: {
                    Text("诊断")
                } footer: {
                    Text("如果登录或自动续期异常，可导出诊断文件给开发者处理")
                }
                Section("关于") {
                    LabeledContent("版本", value: version)
                    PrivacyPolicyLink()
                    OpenSourceLicensesLink()
                    LabeledContent("备案号", value: "粤ICP备2026181989号-1A")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

struct DemoAccountView: View {
    @StateObject private var demo = AppState(isDemo: true)
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        MainTabView()
            .environmentObject(demo)
            .onChange(of: demo.isLoggedIn) { _, loggedIn in
                if !loggedIn { dismiss() }
            }
    }
}
