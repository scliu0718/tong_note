import Foundation

@MainActor
final class BaiduPanTokenStore {
    static let shared = BaiduPanTokenStore()

    private var cached: BaiduPanToken?

    private init() {}

    func load() -> BaiduPanToken? {
        let token = TongStorage.shared.readJSONOptional(
            BaiduPanToken.self,
            from: TongStorage.shared.tokenFile
        )
        cached = token
        return token
    }

    func save(_ token: BaiduPanToken) {
        cached = token
        do {
            try TongStorage.shared.writeJSON(token, to: TongStorage.shared.tokenFile)
        } catch {
            // TongStorage 已记录真实错误；内存态仍可用于本次会话。
        }
    }

    func clear() {
        cached = nil
        TongStorage.shared.removeIfExists(TongStorage.shared.tokenFile)
    }

    func current() -> BaiduPanToken? {
        cached
    }
}
