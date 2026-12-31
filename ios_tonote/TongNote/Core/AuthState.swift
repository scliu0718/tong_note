import AuthenticationServices
import Combine
import Foundation
import UIKit

@MainActor
private final class AuthPresentationContext: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let window = scenes.flatMap(\.windows).first(where: { $0.isKeyWindow }) {
            return window
        }
        if let window = scenes.flatMap(\.windows).first {
            return window
        }
        return ASPresentationAnchor(frame: .zero)
    }
}

@MainActor
final class AuthState: ObservableObject {
    static let shared = AuthState()

    @Published private(set) var signedIn = false
    @Published private(set) var account: UserInfo?
    @Published private(set) var isDemoMode = false
    @Published var loginError: String?

    private var pendingState: String?
    private var webAuthSession: ASWebAuthenticationSession?
    private let presentationContext = AuthPresentationContext()
    private let storage = TongStorage.shared
    private let tokenStore = BaiduPanTokenStore.shared
    private let client = BaiduPanClient.shared

    private init() {}

    func restore() {
        if ProcessInfo.processInfo.arguments.contains("-demo") {
            isDemoMode = true
            signedIn = true
            account = UserInfo(baiduName: "本地体验账号")
            loginError = nil
            return
        }
        let token = tokenStore.load()
        signedIn = token != nil
        isDemoMode = false
        let name = storage.prefs.string(forKey: "baiduAccountName")
        let ukValue = storage.prefs.object(forKey: "baiduAccountUk") as? NSNumber
        if let name, !name.isEmpty {
            account = UserInfo(baiduName: name, uk: ukValue?.int64Value)
        } else {
            account = nil
        }
    }

    func beginLogin() {
        guard !isDemoMode else { return }
        BaiduPanConfig.shared.loadSecret()
        guard BaiduPanConfig.shared.isConfigured else {
            loginError = "尚未配置百度网盘凭证（TongNote/Resources/baidupan.secret.json）"
            return
        }
        loginError = nil
        let state = newUUID()
        pendingState = state
        guard let urlString = client.buildAuthorizeURL(state: state, display: "page"),
              let url = URL(string: urlString) else {
            loginError = "无法生成百度网盘授权地址"
            return
        }

        let session = ASWebAuthenticationSession(
            url: url,
            callbackURLScheme: "tongnote"
        ) { [weak self] callbackURL, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    if let authError = error as? ASWebAuthenticationSessionError,
                       authError.code == .canceledLogin {
                        return
                    }
                    self.loginError = error.localizedDescription
                    return
                }
                guard let callbackURL else {
                    self.loginError = "授权回调为空"
                    return
                }
                await self.handleCallback(callbackURL)
            }
        }
        session.presentationContextProvider = presentationContext
        session.prefersEphemeralWebBrowserSession = false
        webAuthSession = session
        if !session.start() {
            loginError = "无法启动百度网盘授权"
            webAuthSession = nil
        }
    }

    func handleCallback(_ url: URL) async {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            loginError = "登录回调格式错误"
            return
        }
        let items = components.queryItems ?? []
        guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            loginError = "授权被拒绝"
            return
        }
        let state = items.first(where: { $0.name == "state" })?.value
        let pending = pendingState
        pendingState = nil
        if let pending, let state, state != pending {
            loginError = "登录回调校验失败"
            return
        }
        do {
            let token = try await client.exchangeCode(code)
            tokenStore.save(token)
            signedIn = true
            isDemoMode = false
            loginError = nil
            await DeviceRegistry.shared.beginLogin(token: token.accessToken)
            await refreshAccount()
            await SyncEngine.shared.syncRound()
        } catch {
            loginError = error.localizedDescription
        }
    }

    func refreshAccount() async {
        guard !isDemoMode else { return }
        do {
            let token = try await client.validToken()
            let info = try await client.userInfo(token: token)
            guard (info.errno ?? 0) == 0, !info.displayName.isEmpty else { return }
            account = info
            storage.prefs.set(info.displayName, forKey: "baiduAccountName")
            storage.prefs.set(
                NSNumber(value: info.uk ?? 0),
                forKey: "baiduAccountUk"
            )
        } catch {
            // 账号信息刷新失败保留上次缓存，不阻断离线编辑与同步重试。
            print("[TongNote] 刷新账号信息失败：\(error.localizedDescription)")
        }
    }

    func signOut() {
        if isDemoMode {
            account = nil
            signedIn = false
            isDemoMode = false
            pendingState = nil
            loginError = nil
            return
        }
        tokenStore.clear()
        storage.prefs.removeObject(forKey: "baiduAccountName")
        storage.prefs.removeObject(forKey: "baiduAccountUk")
        account = nil
        signedIn = false
        isDemoMode = false
        pendingState = nil
        webAuthSession?.cancel()
        webAuthSession = nil
        loginError = nil
    }

    func signOutFromKick() {
        signOut()
        loginError = "本机已在其他设备被下线，请重新登录"
    }
}
