import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var auth: AuthState

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(hex: 0x17C26B),
                    Color(hex: 0x0F9D52),
                    Color(hex: 0x0C7A40)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        brandRow
                            .padding(.top, 56)
                        Text("你的每一份记录，\n都交给你自己保管。")
                            .font(.system(size: 27, weight: .bold))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white)
                            .lineSpacing(7)
                            .padding(.top, 38)
                        Text("不用订阅、不锁数据。笔记直接写入你自己的百度网盘，随时可导出、可迁移。")
                            .font(.system(size: 13))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white.opacity(0.92))
                            .lineSpacing(5)
                            .padding(.horizontal, 28)
                            .padding(.top, 12)
                        featureList
                            .padding(.top, 26)
                            .padding(.horizontal, 30)
                    }
                    .frame(maxWidth: 430)
                    .frame(maxWidth: .infinity)
                }

                loginSheet
            }
        }
    }

    private var brandRow: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(Color.white.opacity(0.16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .stroke(Color.white.opacity(0.22), lineWidth: 1)
                    )
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(width: 56, height: 56)

            VStack(alignment: .leading, spacing: 3) {
                Text("同笔记")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.white)
                Text("记录 · 同步 · 属于你")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.82))
            }
        }
    }

    private var featureList: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(
                [
                    "数据存储于百度网盘，跨 Mac / Windows / iOS / Android 同步",
                    "笔记、表格、任务和附件，格式开放可迁移",
                    "离线编辑，联网自动增量同步"
                ],
                id: \.self
            ) { item in
                HStack(alignment: .top, spacing: 10) {
                    ZStack {
                        Circle().fill(Color.white.opacity(0.18))
                        Text("✓")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .frame(width: 20, height: 20)

                    Text(item)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.94))
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: 320, alignment: .leading)
    }

    private var loginSheet: some View {
        VStack(spacing: 0) {
            Text("欢迎使用同笔记")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(TNColor.textPrimary)
            Text("使用百度网盘账号登录，笔记将存储于你的网盘")
                .font(.system(size: 12))
                .foregroundStyle(TNColor.textTertiary)
                .padding(.top, 6)

            Button {
                auth.beginLogin()
            } label: {
                Text("使用百度网盘账号登录")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(
                TNPillButtonStyle(
                    background: TNColor.baiduBlue,
                    foreground: .white,
                    radius: 12
                )
            )
            .frame(height: 50)
            .padding(.top, 18)

            Button {
                auth.beginLogin()
            } label: {
                Text("扫码授权登录")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(TNColor.baiduDeep)
            .frame(height: 50)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(TNColor.line, lineWidth: 1)
            )
            .padding(.top, 12)

            if let error = auth.loginError {
                Text(error)
                    .font(.system(size: 12))
                    .foregroundStyle(TNColor.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 12)
            }

            Text("登录即授权同笔记通过百度网盘开放平台读写 /apps/tong_log 目录。授权信息仅保存在本机。")
                .font(.system(size: 10))
                .foregroundStyle(TNColor.textQuaternary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.top, 14)
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .padding(.bottom, 22)
        .frame(maxWidth: 500)
        .background(Color.white)
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: 24,
                topTrailingRadius: 24
            )
        )
        .frame(maxWidth: .infinity)
    }
}
