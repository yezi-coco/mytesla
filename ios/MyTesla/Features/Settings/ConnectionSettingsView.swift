import SwiftUI

struct ConnectionSettingsView: View {
    let isOnboarding: Bool

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var urlText: String = ""
    @State private var tokenText: String = ""
    @State private var revealToken = false
    @State private var isTesting = false
    @State private var testStatus: String?
    @State private var testError: String?

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.pageBackground.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if isOnboarding {
                        VStack(alignment: .leading, spacing: 8) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(AppTheme.blue.opacity(0.12))
                                    .frame(width: 56, height: 56)
                                Image(systemName: "car.side.fill")
                                    .font(.system(size: 26))
                                    .foregroundStyle(AppTheme.blue)
                            }
                            Text("欢迎使用 MyTesla")
                                .appFont(size: 28, weight: .bold)
                                .foregroundStyle(AppTheme.textPrimary)
                            Text("连接到家里 Windows 电脑上运行的 FastAPI + TeslaMate 后端（支持局域网直连或内网穿透远程访问），零订阅费、零额外唤醒。")
                                .appFont(size: 14)
                                .foregroundStyle(AppTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 16)
                    }

                    // Connection form card (NO default electricity price field per PRD v1.1!)
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("后端服务地址")
                                .appFont(size: 13, weight: .semibold)
                                .foregroundStyle(AppTheme.textSecondary)
                            TextField("http://100.x.y.z:8088", text: $urlText)
                                .appFont(size: 14.5)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .padding(12)
                                .background(AppTheme.metricBoxBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("访问令牌 (API Token)")
                                .appFont(size: 13, weight: .semibold)
                                .foregroundStyle(AppTheme.textSecondary)
                            HStack {
                                Group {
                                    if revealToken {
                                        TextField("输入 .env 中的 API_TOKEN", text: $tokenText)
                                    } else {
                                        SecureField("输入 .env 中的 API_TOKEN", text: $tokenText)
                                    }
                                }
                                .appFont(size: 14.5)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()

                                Button {
                                    revealToken.toggle()
                                } label: {
                                    Image(systemName: revealToken ? "eye.slash" : "eye")
                                        .foregroundStyle(AppTheme.textSecondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(12)
                            .background(AppTheme.metricBoxBackground)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        HStack(spacing: 6) {
                            Image(systemName: "bolt.slash.circle")
                                .font(.system(size: 12))
                            Text("不设默认电价；后续录入每次充电费用后自动计算加权平均电价。")
                                .appFont(size: 12)
                        }
                        .foregroundStyle(AppTheme.textSecondary)
                    }
                    .appCard()

                    if let testStatus {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(AppTheme.green)
                            Text(testStatus).appFont(size: 13.5, weight: .medium).foregroundStyle(AppTheme.textPrimary)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.green.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    if let testError {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(AppTheme.red)
                            Text(testError).appFont(size: 13).foregroundStyle(AppTheme.textPrimary)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.red.opacity(0.09))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    Button {
                        Task { await testAndSave() }
                    } label: {
                        HStack(spacing: 8) {
                            if isTesting { ProgressView().tint(.white) }
                            Text(isTesting ? "正在测试连通性..." : "测试连通性并保存")
                                .appFont(size: 15.5, weight: .semibold)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(AppTheme.blue)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(TactilePillButtonStyle())
                    .disabled(isTesting || urlText.trimmingCharacters(in: .whitespaces).isEmpty)

                    // Demo mode button so user can preview every screen before deploying backend
                    Button {
                        appState.enterDemoMode()
                        if !isOnboarding { dismiss() }
                    } label: {
                        Text(appState.isDemoMode ? "当前正在使用演示数据" : "使用演示数据体验")
                            .appFont(size: 14.5, weight: .semibold)
                            .foregroundStyle(AppTheme.blue)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(Color.white)
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(AppTheme.blue.opacity(0.28), lineWidth: 1))
                    }
                    .buttonStyle(TactilePillButtonStyle())
                }
                .padding(AppTheme.pagePadding)
                .padding(.bottom, isOnboarding ? 30 : AppTheme.scrollBottomInset)
            }
            .contentMargins(.top, isOnboarding ? 0 : 54, for: .scrollContent)
            .contentMargins(.top, isOnboarding ? 0 : 54, for: .scrollIndicators)

            if !isOnboarding {
                FloatingStickyHeader(fadeColor: AppTheme.pageBackground) {
                    HStack {
                        LiquidGlassCircleButton(systemName: "chevron.left") { dismiss() }
                        Spacer()
                        Text("连接服务")
                            .appFont(size: 17, weight: .semibold)
                            .foregroundStyle(AppTheme.textPrimary)
                        Spacer()
                        Color.clear.frame(width: 40, height: 40)
                    }
                }
            }
        }
        .toolbar(isOnboarding ? .visible : .hidden, for: .navigationBar)
        .navigationTitle(isOnboarding ? "连接服务" : "")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            urlText = appState.serverBaseURL
            tokenText = appState.apiToken
        }
    }

    private func testAndSave() async {
        isTesting = true
        testStatus = nil
        testError = nil
        let cleanURL = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanToken = tokenText.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let health = try await appState.apiClient.healthCheck(overrideBaseURL: cleanURL, overrideToken: cleanToken)
            let lastStr = health.latestPositionAt.map { Formatters.formatRelativeTime(from: $0) } ?? "暂无采样"
            testStatus = "连接成功 · 数据库正常 · 最新采样：\(lastStr)"
            appState.applyLiveConnection(baseURL: cleanURL, token: cleanToken, health: health)
            if !isOnboarding {
                try? await Task.sleep(nanoseconds: 700_000_000)
                dismiss()
            }
        } catch {
            testError = error.localizedDescription
        }
        isTesting = false
    }
}
